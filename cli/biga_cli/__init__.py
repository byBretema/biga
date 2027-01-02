"""biga's command line: `biga init` and `biga upgrade` copy the template shipped
with it; the rest drive a project's CMake build. Those only trigger: the logic
lives in biga's CMake code and presets, so plain `cmake --preset` works without it."""

import argparse
import atexit
import contextlib
import difflib
import functools
import hashlib
import io
import json
import math
import os
import re
import shlex
import shutil
import signal
import subprocess
import sys
import tempfile
from collections import Counter
from pathlib import Path
from typing import NoReturn

UPSTREAM = "https://github.com/byBretema/biga.git"
# template/, docs/, framework/, CHANGELOG.md and README.md, copied into the package when
# it's built (pyproject.toml); an editable install uses the checkout's.
HERE = Path(__file__).parent
SHIPPED = HERE if (HERE / "template").is_dir() else HERE.parents[1]
TEMPLATE = SHIPPED / "template"
DOCS = SHIPPED / "docs"
README = SHIPPED / "README.md"
FRAMEWORK = SHIPPED / "framework"
# Not the package metadata's (the same): importlib.metadata is slow to import.
VERSION = re.search(r"^set\(BIGA_VERSION (.+)\)", (FRAMEWORK / "version.cmake").read_text(encoding="utf-8"), re.M)[1]
# Source files biga globs (framework/utils/sources.cmake): .mm/.m on macOS only.
SOURCE_SUFFIXES = (".cpp", ".cc", ".cxx", ".c") + ((".mm", ".m") if sys.platform == "darwin" else ())

# Flag -> cache option. Given ones reconfigure; the build dir's cache keeps
# them until given again. CMake rejects bad combinations.
CHECKS = {
    "strict": ("BIGA_WARNINGS_AS_ERRORS", "warnings as errors"),
    "asan": ("BIGA_ENABLE_ASAN", "AddressSanitizer"),
    "ubsan": ("BIGA_ENABLE_UBSAN", "UndefinedBehaviorSanitizer"),
    "tsan": ("BIGA_ENABLE_TSAN", "ThreadSanitizer"),
    "msan": ("BIGA_ENABLE_MSAN", "MemorySanitizer (Clang only)"),
    "lsan": ("BIGA_ENABLE_LSAN", "LeakSanitizer"),
    "hardening": ("BIGA_ENABLE_HARDENING", "hardening (on by default)"),
    "stl_assertions": ("BIGA_ENABLE_STL_ASSERTIONS", "STL assertions beyond Debug"),
    "tidy": ("BIGA_USE_CLANG_TIDY", "clang-tidy while building (.clang-tidy)"),
    "lto": ("BIGA_USE_LTO", "LTO in release and profile (on by default)"),
    "pch": ("BIGA_USE_PCH", "precompiled headers of targets with PCH (cold builds: CI)"),
    "deps_warnings": ("BIGA_DEPS_WARNINGS", "deps' own compiler warnings and configure messages"),
    "deps_cache": ("BIGA_DEPS_CACHE", "deps built once per machine, in ~/.biga/cache"),
    "locked": ("BIGA_DEPS_LOCKED", "stop if a dep isn't in cmake/biga/deps.lock, instead of adding it (CI)"),
    "offline": ("BIGA_DEPS_OFFLINE", "fetch nothing: stop if a dep's sources aren't here"),
}

# --<compiler>: C and C++ compiler. A versioned one (clang-19, g++-14) stands in
# where the plain name isn't on PATH.
COMPILERS = {
    "clang": ("clang-cl", "clang-cl") if sys.platform == "win32" else ("clang", "clang++"),
    "gcc": ("gcc", "g++"),
    "msvc": ("cl", "cl"),
}
COMPILER_NAMES = {"clang": "Clang (clang-cl on Windows)", "gcc": "GCC", "msvc": "MSVC"}


def die(msg) -> NoReturn:
    print(f"biga: {msg}", file=sys.stderr)
    sys.exit(1)


def banner(title):
    print(f"\n{'- ' * 16}[ {title} ]{' -' * 16}\n", flush=True)


def remove_tree(path):
    """shutil.rmtree, read-only files too (git's objects on Windows)."""
    def writable(func, failed, _exc):
        os.chmod(failed, 0o700)
        func(failed)
    if sys.version_info >= (3, 12):
        shutil.rmtree(path, onexc=writable)
    else:
        shutil.rmtree(path, onerror=writable)


def call(cmd, cwd=None, env=None):
    """Runs cmd on this terminal; exits with its code if it fails."""
    rc = subprocess.run([str(c) for c in cmd], cwd=cwd, env=env).returncode
    if rc:
        sys.exit(rc)


def foreground(cmd, cwd=None):
    """Its exit code. Ctrl+C is the program's, which may ignore it or take its
    time to end: subprocess.run would kill it."""
    # Not SIG_IGN: the program would inherit it.
    before = signal.signal(signal.SIGINT, lambda *_: None)
    try:
        return subprocess.Popen(cmd, cwd=cwd).wait()
    finally:
        signal.signal(signal.SIGINT, before)


def utf8_console(build_dir):
    """Windows: this console in UTF-8 until biga exits. cl prints the headers it
    read in the console's code page and Ninja takes them as UTF-8: in another
    one, a header under a non-ASCII path is never found, so every build
    rebuilds. Not if the build dir was generated in another one with a
    translated cl: its /showIncludes prefix would no longer match, and header
    edits would rebuild nothing."""
    try:
        (Path(build_dir) / "CMakeFiles/rules.ninja").read_text(encoding="utf-8")
    except UnicodeDecodeError:
        return
    except OSError:
        pass
    import ctypes
    kernel32 = ctypes.windll.kernel32  # type: ignore[attr-defined]
    before = kernel32.GetConsoleOutputCP()
    if before not in (0, 65001):
        # First the way back. Ctrl+Break would end biga without its exit
        # handlers: as Ctrl+C. Only a killed biga leaves the console in UTF-8.
        atexit.register(kernel32.SetConsoleOutputCP, before)
        signal.signal(signal.SIGBREAK, signal.default_int_handler)  # type: ignore[attr-defined]
        kernel32.SetConsoleOutputCP(65001)


def compat(version):
    """The part of a version a project needs the same: major, and minor in 0.x."""
    parts = [int(p) for p in re.findall(r"\d+", version)[:2]]
    return tuple(parts) if parts[0] == 0 else (parts[0],)


def numbers(version):
    return tuple(int(p) for p in version.split("."))


def pinned(loader):
    """The biga release a cmake/biga/internal/biga.cmake is for."""
    m = re.search(r"\nset\(__biga_version (\d+\.\d+\.\d+)\)", loader)
    return m.group(1) if m else None


def find_compiler(kind):
    """(CC, CXX) for --clang, --gcc or --msvc."""
    cc, cxx = COMPILERS[kind]
    if kind == "msvc":
        # Off PATH in a plain terminal: biga's CMake code finds VS's (configs/msvc_env.cmake).
        return (cc, cxx) if sys.platform == "win32" else die("--msvc: Windows only")
    # macOS's /usr/bin/gcc is Apple's clang.
    if shutil.which(cc) and shutil.which(cxx) and not (kind == "gcc" and sys.platform == "darwin"):
        return cc, cxx
    versions = set()
    for d in os.environ.get("PATH", "").split(os.pathsep):
        try:
            files = os.listdir(d) if d else []
        except OSError:  # missing, or not readable
            continue
        versions |= {int(m[1]) for f in files if (m := re.fullmatch(rf"{re.escape(cc)}-(\d+)", f))}
    for v in sorted(versions, reverse=True):
        if shutil.which(f"{cxx}-{v}"):
            return f"{cc}-{v}", f"{cxx}-{v}"
    if kind == "clang" and sys.platform == "win32":
        return cc, cxx  # VS's, as for msvc
    die(f"--{kind}: no {cxx} on PATH")


def git():
    return shutil.which("git") or die("git not found: biga needs it")


def origin():
    """PEP 610's record of where uv installed biga from: a git repo at a tag."""
    from importlib.metadata import distribution
    try:
        return json.loads(distribution("biga-cli").read_text("direct_url.json") or "{}")
    except ValueError:
        return {}


def repository(loader):
    """The git repo a project's cmake/biga/internal/biga.cmake fetches biga from."""
    repo = os.environ.get("BIGA_GIT_REPOSITORY")
    if not repo:
        m = re.search(r"\n  set\(BIGA_GIT_REPOSITORY ([^)\n]+)\)", loader)
        repo = m.group(1) if m else UPSTREAM
    return repo


def checked_out(path, version):
    """A full biga checkout of that release (cmake/biga/internal/biga.cmake fetches the
    repo; a copy `seed` made holds framework/ only)."""
    try:
        meta = (path / "pyproject.toml").read_text(encoding="utf-8")
    except OSError:
        return False
    return (path / "cli/biga_cli/__init__.py").is_file() and f'\nversion = "{version}"\n' in meta


def repo_key(url):
    return re.sub(r"(\.git)?/*$", "", url.removeprefix("git+"))


def seed(root, loader, setting=lambda name: os.environ.get(name, "")):
    """A project's first configure loads biga from <deps>/biga-v<version>, fetched
    there if missing (cmake/biga/internal/biga.cmake). Installed from that tag of that repo,
    this biga ships the same framework/: copied there, nothing is fetched, and
    plain `cmake --preset` finds it too."""
    if pinned(loader) != VERSION or not (FRAMEWORK / "bigaConfig.cmake").is_file():
        return
    installed = origin()
    if (installed.get("vcs_info", {}).get("requested_revision") != f"v{VERSION}"
            or repo_key(installed.get("url", "")) != repo_key(repository(loader)) or setting("BIGA_DIR")):
        return
    dest = Path(root, setting("BIGA_DEPS_DIR") or ".deps") / f"biga-v{VERSION}"
    if (dest / "framework/bigaConfig.cmake").is_file():
        return
    # Made here: ignored by git, as cmake/biga/internal/biga.cmake does.
    if not dest.parent.is_dir():
        dest.parent.mkdir(parents=True)
        (dest.parent / ".gitignore").write_text("*\n", encoding="utf-8")
    # Beside it first: a configure never finds half a copy.
    tmp = dest.with_name(dest.name + ".seed")
    shutil.rmtree(tmp, ignore_errors=True)
    shutil.copytree(FRAMEWORK, tmp / "framework")
    # What configure compares the project's with (__biga_check_internal).
    shutil.copytree(TEMPLATE / "cmake/biga/internal", tmp / "template/cmake/biga/internal")
    shutil.rmtree(dest, ignore_errors=True)
    tmp.rename(dest)


def generated(build_dir):
    """A configure of it got to the end once: a failed first one leaves its
    cache, but nothing `cmake --build` can run, or re-run CMake from."""
    # A failed --fresh leaves build.ninja without the files it includes.
    return all((build_dir / f).is_file() for f in ("CMakeCache.txt", "CMakeFiles/TargetDirectories.txt")) and any(
        any(build_dir.glob(name)) for name in ("build.ninja", "Makefile", "*.sln", "*.slnx", "*.xcodeproj"))


# CMake's and biga's own, not in biga_targets.txt.
BUILD_TARGETS = {"all", "clean", "install", "package", "package_source", "test", "coverage"}


class Project:
    def __init__(self, args):
        self.args = args
        here = Path.cwd().resolve()
        root = next((d for d in [here, *here.parents] if (d / "cmake/biga/internal/biga.cmake").is_file()), None)
        if not root:
            die("not in a biga project: `biga init` creates one")
        if not shutil.which("cmake"):
            die("CMake isn't installed, or isn't on the PATH: https://cmake.org/download")
        self.root = root
        self.loader = (root / "cmake/biga/internal/biga.cmake").read_text(encoding="utf-8")
        self._settings = {}

    def setting(self, name):
        """name as the configure of the chosen preset sees it: its
        cacheVariables, else its environment, else this process's environment
        (as cmake/biga/internal/biga.cmake reads BIGA_DIR and BIGA_DEPS_DIR). CMake resolves the
        preset (includes, inherits, macros): `cmake --preset <p> -N` prints it
        without configuring."""
        if self.preset not in self._settings:
            out = subprocess.run(["cmake", "--preset", self.preset, "-N"], cwd=self.root,
                                 capture_output=True, text=True).stdout
            cache, env, section = {}, {}, None
            for line in out.splitlines():
                if line.startswith("Preset CMake variables:"):
                    section = cache
                elif line.startswith("Preset environment variables:"):
                    section = env
                elif section is not None and (m := re.match(r'^  ([^:=\s]+)(?::\w+)?="(.*)"$', line)):
                    section[m.group(1)] = m.group(2)
            self._settings[self.preset] = (cache, env)
        cache, env = self._settings[self.preset]
        for source in (cache, env, os.environ):
            if source.get(name):
                return source[name]
        return ""

    def configured(self, name):
        """name in the build dir's cache, "" if it isn't there: what counts once
        configured, given with -D or by an environment that has changed since."""
        cache = Path(self.active[1] or self.root / ".build" / self.preset) / "CMakeCache.txt"
        text = cache.read_text(encoding="utf-8", errors="replace") if cache.is_file() else ""
        found = re.search(rf"^{name}:\w+=(.+)$", text, re.M)
        return found[1].strip() if found else ""

    def deps_dir(self):
        return Path(self.root, self.setting("BIGA_DEPS_DIR") or ".deps")

    # The biga release this project is on; another major (minor in 0.x) runs
    # that release's biga, as its commands may differ: from the checkout of it
    # the project's first configure fetched (offline; stdlib only, so the
    # same Python runs it), else through uvx (uv can't resolve a git tag
    # offline, even one it has cached).
    def delegate(self, argv):
        version = pinned(self.loader)
        if not version or os.environ.get("BIGA_CLI_DELEGATED"):
            return
        if compat(version) == compat(VERSION) or compat(version) < (0, 5) or self.setting("BIGA_DIR"):
            return
        checkout = self.deps_dir() / f"biga-v{version}"
        if checked_out(checkout, version):
            os.environ["BIGA_CLI_DELEGATED"] = "1"
            # biga reads its version from its package's metadata: a dist-info
            # of that version beside the checkout (which stays clean), first
            # on sys.path with its cli/.
            meta = checkout.with_name(checkout.name + ".cli") / f"biga_cli-{version}.dist-info"
            meta.mkdir(parents=True, exist_ok=True)
            (meta / "METADATA").write_text(f"Metadata-Version: 2.1\nName: biga-cli\nVersion: {version}\n")
            run = ("import sys; sys.path[:0] = [sys.argv.pop(1), sys.argv.pop(1)]; sys.argv[0] = 'biga';"
                   " import biga_cli; biga_cli.main()")
            cmd = [sys.executable, "-I", "-c", run, str(meta.parent), str(checkout / "cli"), *argv]
            sys.exit(subprocess.run(cmd).returncode)
        uvx = shutil.which("uvx")
        if not uvx:
            print(f"biga: this project is on biga {version}, this biga is {VERSION}; uvx (uv) runs the matching one",
                  file=sys.stderr)
            return
        os.environ["BIGA_CLI_DELEGATED"] = "1"
        cmd = [uvx, "--from", f"git+{repository(self.loader)}@v{version}", "biga", *argv]
        sys.exit(subprocess.run(cmd).returncode)

    @property
    def active(self):
        """.build/active_preset: preset, build dir, biga dir (written at configure)."""
        try:
            return (self.root / ".build/active_preset").read_text(encoding="utf-8").splitlines() + ["", "", ""]
        except OSError:
            return ["", "", ""]

    @property
    def preset(self):
        return getattr(self.args, "preset", None) or self.active[0] or "debug"

    def use_compiler(self, kind):
        """--clang, --gcc, --msvc: the preset <chosen one>-<compiler>, so a build
        dir of its own (CMake fixes the compiler at a dir's first configure) that
        plain cmake and IDEs see too. Written to this machine's
        CMakeUserPresets.json unless there's one of that name."""
        run = subprocess.run(["cmake", "--list-presets"], cwd=self.root, capture_output=True, text=True)
        if run.returncode:
            die(f"--{kind}: CMake can't read the presets:\n{run.stderr.strip()}")
        listed = re.findall(r'^\s+"([^"]+)"', run.stdout, re.M)
        base = self.preset
        # From one compiler's preset to another's: both on the same base.
        m = re.fullmatch(rf"(.+)-({'|'.join(COMPILERS)})", base)
        if m and m[1] in listed:
            base = m[1]
        name = f"{base}-{kind}"
        self.args.preset = name
        if name in listed:
            return
        # Inheriting a missing one would make every preset unreadable.
        if base not in listed:
            die(f"--{kind}: no configure preset '{base}' (there are: {', '.join(listed)})")
        cc, cxx = find_compiler(kind)
        stub, data = self.user_presets(f'add a "{name}" preset')
        data.setdefault("configurePresets", []).append(
            {"name": name, "inherits": base, "displayName": name,
             # Its own even where the base fixes one, whose cached compiler would win.
             "binaryDir": "${sourceDir}/.build/${presetName}", "environment": {"CC": cc, "CXX": cxx}})
        data.setdefault("buildPresets", []).append({"name": name, "configurePreset": name})
        data.setdefault("testPresets", []).append({"name": name, "configurePreset": name, "inherits": ["test-base"]})
        stub.write_text(json.dumps(data, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")
        print(f"biga: preset {name} ({cxx}) added to CMakeUserPresets.json (this machine's, ignored by git)", flush=True)

    def user_presets(self, by_hand):
        """This machine's CMakeUserPresets.json: its path, and its data to edit."""
        stub = self.root / "CMakeUserPresets.json"
        if not stub.is_file():
            return stub, {"version": 8}
        try:
            data = json.loads(stub.read_text(encoding="utf-8"))
        except ValueError as e:
            die(f"{stub} isn't JSON ({e}): {by_hand} by hand")
        if not isinstance(data, dict):
            die(f"{stub} isn't a presets file: {by_hand} by hand")
        return stub, data

    def checks(self):
        out = []
        for name, (option, _) in CHECKS.items():
            value = getattr(self.args, name, None)
            if value is not None:
                out += ["-D", f"{option}={'ON' if value else 'OFF'}"]
        if getattr(self.args, "warnings", None):
            out += ["-D", f"BIGA_WARNINGS={self.args.warnings}"]
        return out

    def fresh(self):
        return ["--fresh"] if getattr(self.args, "fresh", False) else []

    def jobs(self):
        spec = getattr(self.args, "jobs", None) or os.environ.get("BIGA_JOBS") or "80%"
        if not re.fullmatch(r"[1-9]\d*%?", spec):
            die(f"-j: a count or a percent of the cores (4, 80%), got '{spec}'")
        if spec.endswith("%"):
            return str(max(1, math.ceil((os.cpu_count() or 4) * int(spec[:-1]) / 100)))
        return spec

    def configure(self, always=False):
        """Only on first use, a preset switch, --fresh or checks unless always:
        otherwise `cmake --build` re-runs CMake by itself when CMake files change."""
        self.own_build_dir()
        preset, build_dir = self.active[:2]
        if (not always and self.preset == preset and build_dir and generated(Path(build_dir))
                and not self.checks() and not self.fresh()):
            return
        seed(self.root, self.loader, self.setting)
        banner("CONFIG")
        self.limit_jobs()
        call(["cmake", "-S", self.root, "--preset", self.preset, *self.checks(), *self.fresh()], cwd=self.root)

    def own_build_dir(self):
        """A copied project's build dirs, and .build/active_preset, are the
        original's: that one would be built and run."""
        for build_dir in {Path(self.active[1] or self.root / ".build" / self.preset), self.root / ".build" / self.preset}:
            cache = build_dir / "CMakeCache.txt"
            if not cache.is_file():
                continue
            m = re.search(r"^CMAKE_HOME_DIRECTORY:INTERNAL=(.+)$", cache.read_text(encoding="utf-8", errors="replace"), re.M)
            if m and not (os.path.exists(m[1]) and os.path.samefile(m[1], self.root)):
                die(f"what is built here is of {m[1]}, which this project was copied or moved from: "
                    "`biga clean` removes it (from here only), then try again")

    def limit_jobs(self):
        """-j for the dependencies that a configure builds, one that
        `cmake --build` runs too."""
        if getattr(self.args, "jobs", None) or os.environ.get("BIGA_JOBS") or not os.environ.get("CMAKE_BUILD_PARALLEL_LEVEL"):
            os.environ["CMAKE_BUILD_PARALLEL_LEVEL"] = self.jobs()

    def biga_dir(self):
        """biga's framework dir: BIGA_DIR (the preset's or the environment's), else the one the last configure loaded
        (configuring first if needed: biga may still have to be fetched)."""
        if self.setting("BIGA_DIR"):
            return Path(self.setting("BIGA_DIR"))
        self.configure()
        if not Path(self.active[2]).is_dir():
            self.configure(always=True)  # it was in .deps/, before a biga clean --deps
        return Path(self.active[2])

    def recorded(self):
        """The preset's build dir. One not inheriting biga's base doesn't write
        .build/active_preset: what is there is another's."""
        preset, build_dir = self.active[:2]
        if preset != self.preset or not build_dir:
            die(f"the configure of '{self.preset}' recorded no build dir in .build/active_preset: "
                "inherit biga's (debug, profile, release)")
        return Path(build_dir)

    def script(self, name, *defs):
        call(["cmake", *[a for d in defs for a in ("-D", d)], "-P", self.biga_dir() / "utils" / name], cwd=self.root)

    def target(self, kind):
        """`--preset <name>` for a build or test preset of the configure
        preset's name, else its build dir: a user preset (CMakeUserPresets.json,
        one per Qt or compiler) needs only a configure entry."""
        out = subprocess.run(["cmake", f"--list-presets={kind}"], cwd=self.root, capture_output=True, text=True).stdout
        if self.preset in re.findall(r'^\s+"([^"]+)"', out, re.M):
            return ["--preset", self.preset]
        build_dir = str(self.recorded())
        return [build_dir] if kind == "build" else ["--test-dir", build_dir]

    def build(self, targets=(), native=()):
        """native: args for the build tool (Ninja, make), after cmake's `--`."""
        self.configure()
        self.limit_jobs()
        if getattr(self.args, "timings", False):
            log, before = (Path(self.active[1]) / name for name in (".ninja_log", "biga_timings.before"))
            before.write_bytes(log.read_bytes() if log.is_file() else b"")
        banner("BUILD")
        cmd = ["cmake", "--build", *self.target("build"), "-j", self.jobs()]
        if getattr(self.args, "clean_first", False):
            cmd.append("--clean-first")
        if targets:
            cmd += ["--target", *self.resolve(targets)]
        native = [*self.keep_going(), *native]
        if native:
            cmd += ["--", *native]
        call(cmd, cwd=self.root)

    def keep_going(self):
        if not getattr(self.args, "keep_going", False):
            return []
        # A preset not inheriting biga's base writes no active_preset.
        cache = Path(self.active[1]) / "CMakeCache.txt" if self.active[1] else None
        if not cache or not cache.is_file():
            die("-k: no build dir recorded in .build/active_preset: pass the build tool's own flag after `--`")
        m = re.search(r"^CMAKE_GENERATOR:INTERNAL=(.*)$", cache.read_text(errors="replace"), re.M)
        generator = m.group(1) if m else ""
        if "Ninja" in generator:
            return ["-k", "0"]
        if "Makefiles" in generator:
            return ["-k"]
        die(f"-k: not known for the {generator or 'unknown'} generator: pass its own flag after `--`")

    def target_rows(self):
        """<build>/biga_targets.txt of the active preset's build dir, split, or None."""
        listed = Path(self.active[1]) / "biga_targets.txt" if self.active[1] else None
        if not listed or not listed.is_file():
            return None
        return [line.split(maxsplit=3) for line in listed.read_text(encoding="utf-8").splitlines() if line.strip()]

    def resolve(self, names):
        """Names as biga list shows them, as CMake targets: a lib's (util is
        myproj_util), a one-file test's without its test_ prefix (geo is
        test_geo). Others (install, a CMake target) pass as given."""
        rows = self.target_rows() or []
        known = {r[1]: r[1] for r in rows if r[0] in ("exe", "test", "manual", *PROGRAMS, "legacy")}
        known.update({r[1]: r[3] if len(r) > 3 else r[1] for r in rows if r[0] == "lib"})
        tests = {r[1] for r in rows if r[0] == "test"}
        return [known.get(n) or (f"test_{n}" if f"test_{n}" in tests else n) for n in names]

    def listed(self, names):
        """Configures again when one isn't a target's name: made since the last one."""
        rows = {r[1] for r in self.target_rows() or []}
        if any(n not in rows and f"test_{n}" not in rows and n not in BUILD_TARGETS for n in names):
            self.configure(always=True)

    def legacy(self):
        """biga_add_legacy targets, in the order to convert them in: '<name> (<kind>, <dir>)'."""
        return [f"{r[1]} ({r[2].lower().replace('_', '-')}, {r[3]})"
                for r in self.target_rows() or [] if r[0] == "legacy" and len(r) >= 4]

    def tests(self):
        """tests/<name>/ dirs, and with biga_make_tests each source file in tests/."""
        tests = self.root / "tests"
        manual = self.manual_tests()
        names = [d.parent.name for d in tests.glob("*/CMakeLists.txt") if d.parent.name not in manual]
        cml = tests / "CMakeLists.txt"
        if cml.is_file() and "biga_make_tests(" in cml.read_text(encoding="utf-8", errors="replace"):
            for f in tests.iterdir():
                if f.suffix in SOURCE_SUFFIXES:
                    names.append(f.stem if f.stem.startswith("test_") else f"test_{f.stem}")
        return sorted(names)

    def manual_tests(self):
        """tests/<name>/ dirs with a biga_make_manual_test()."""
        return sorted(f.parent.name for f in (self.root / "tests").glob("*/CMakeLists.txt")
                      if "biga_make_manual_test(" in f.read_text(encoding="utf-8", errors="replace"))

    def programs(self, kind):
        """Each source file in <kind>s/."""
        top = self.root / f"{kind}s"
        found = top.glob("*") if (top / "CMakeLists.txt").is_file() else ()
        return sorted(f.stem for f in found if f.suffix in SOURCE_SUFFIXES)

    def names(self, pattern):
        """Dirs under targets/ whose CMakeLists.txt holds pattern."""
        out = []
        for cml in sorted((self.root / "targets").glob("*/CMakeLists.txt")):
            if pattern in cml.read_text(encoding="utf-8", errors="replace"):
                out.append(cml.parent.name)
        return out


# --- Commands ---

# A project's dirs with code of its own (framework/utils/sources.cmake).
CODE_DIRS = ("targets", "tests", "examples", "benchmarks")
# Kinds of program with a dir of their own (<kind>s/), a file each and never installed
# (biga_make_<kind>s): biga new --<kind>.
PROGRAMS = ("example", "benchmark")


def print_json(data):
    print(json.dumps(data, indent=2))


def cmd_list(p, args, rest):
    def section(title, items):
        if items:
            print(f"{title}:\n" + "".join(f"    {i}\n" for i in items))

    rows = p.target_rows()
    out = subprocess.run(["cmake", "--list-presets"], cwd=p.root, capture_output=True, text=True).stdout
    presets = re.findall(r'^\s+"([^"]+)"', out, re.M)
    if args.json:
        def kind(row):
            return row[2].lower().replace("_", "-")

        # Without a configure, a library's kind isn't known.
        made = rows if rows is not None else [
            *(["exe", n] for n in p.names("biga_make_exe(")), *(["lib", n, None] for n in p.names("biga_make_lib(")),
            *(["test", n] for n in p.tests()), *(["manual", n] for n in p.manual_tests()), *([k, n] for k in PROGRAMS for n in p.programs(k))]
        names = {k: sorted(r[1] for r in made if r[0] == k) for k in ("exe", "test", "manual", *PROGRAMS)}
        print_json({
            "configured": rows is not None,
            "executables": names["exe"],
            "libraries": [{"name": r[1], "kind": r[2] and kind(r)} for r in sorted((r for r in made if r[0] == "lib"), key=lambda r: r[1])],
            "tests": names["test"],
            "manual_tests": names["manual"],
            **{f"{k}s": names[k] for k in PROGRAMS},
            "legacy": [{"name": r[1], "kind": kind(r), "dir": r[3]} for r in made if r[0] == "legacy" and len(r) >= 4],
            "presets": presets,
            "active_preset": p.preset,
        })
        return
    if rows is not None:
        section("Executables (biga run <name>)", sorted(r[1] for r in rows if r[0] == "exe"))
        section("Libraries", sorted(f"{r[1]} ({r[2].lower().replace('_', '-')})" for r in rows if r[0] == "lib"))
        section("Tests (biga test <name>)", sorted(r[1] for r in rows if r[0] == "test"))
        section("Manual tests, not in ctest (biga run <name>)", sorted(r[1] for r in rows if r[0] == "manual"))
        for k in PROGRAMS:
            section(f"{k.capitalize()}s (biga run <name>)", sorted(r[1] for r in rows if r[0] == k))
        section("Legacy, plain CMake (biga_add_legacy): convert in this order",
                [f"{i}. {line}" for i, line in enumerate(p.legacy(), 1)])
    else:
        section("Executables (biga run <name>)", p.names("biga_make_exe("))
        section("Libraries", p.names("biga_make_lib("))
        section("Tests (biga test <name>)", p.tests())
        section("Manual tests, not in ctest (biga run <name>)", p.manual_tests())
        for k in PROGRAMS:
            section(f"{k.capitalize()}s (biga run <name>)", p.programs(k))
        print("No target list from a configure yet: read from the CMakeLists.txt files (`biga config` writes the real one)\n")
    section("Presets (* active; --preset <name>)", [("* " if n == p.preset else "  ") + n for n in presets])
    section("Checks (e.g. biga build --asan --ubsan; --no-<check> turns one off)",
            [" ".join("--" + c.replace("_", "-") for c in CHECKS), "--warnings strict|baseline"])


class Tree:
    """<build>/biga_tree.txt (framework/utils/deps_graph.cmake): who links what."""

    def __init__(self, text):
        self.nodes, self.uses, self.users, self.asks, self.deps = {}, {}, {}, {}, {}
        for line in text.splitlines():
            kind, *f = line.split("|")
            if kind == "own":
                self.nodes[f[0]] = (f[1], f[1] if f[2] == "exe" else f"{f[1]} ({f[2]})", f[2])
            elif kind == "dep":
                name, version, source, note, own = f
                self.deps[name] = f[1:]
                label = " ".join(filter(None, [name.lstrip("+"), version]))
                if source == "fetched":
                    label += f"  fetched by {note.lstrip('+')}, not in deps.lock"
                elif source != "git" or note:
                    label += f"  {note or source}"
                self.nodes[name] = (name.lstrip("+"), label, "fetched" if source == "fetched" else "dep" if own == "1" else "theirs")
            elif kind == "link":
                self.uses.setdefault(f[0], []).append((f[1], f[2]))
                self.users.setdefault(f[1], []).append((f[0], f[2]))
            elif kind == "asks":
                self.asks[f[0], f[1]] = (f[2], "maybe: " if f[3] else "")

    def own(self, node):
        return self.nodes[node][2] not in ("dep", "theirs", "fetched")

    def find(self, name):
        """The nodes of that name, as given on the command line: util, fmt::fmt, fmt."""
        exact = [n for n, (short, _, _) in self.nodes.items() if name in (n, short)]
        # project::util, as in DEPS.
        exact = exact or [n for n, (short, _, _) in self.nodes.items() if self.own(n) and name.endswith(f"::{short}")]
        return exact or [n for n, (short, _, _) in self.nodes.items() if name.lower() in short.lower().split("::")]

    def draw(self, node, users=False, seen=None, line="", bars=""):
        """The node and what it uses, or who uses it. What was drawn above isn't again."""
        seen = set() if seen is None else seen
        links = sorted((self.users if users else self.uses).get(node, []), key=lambda x: self.nodes[x[0]][0].lower())
        above = node in seen and links
        print(line + self.nodes[node][1] + self.wanted + ("  (above)" if above else ""))
        if above:
            return
        seen.add(node)
        tee, end, bar = ("├─ ", "└─ ", "│  ") if self.unicode() else ("|- ", "`- ", "|  ")
        for i, (other, scope) in enumerate(links, 1):
            user, used = (other, node) if users else (node, other)
            asked = self.asks.get((user, used))
            self.wanted = "" if not asked else "  " + asked[1] + (f"asks for {asked[0]}" if users else f"{asked[0]} is asked for")
            if self.own(user) and self.nodes[user][2] not in ("exe", "test", *PROGRAMS, "module") and (users or scope == "private"):
                self.wanted = f"  {'PRIVATE_DEPS' if scope == 'private' else 'DEPS'}" + self.wanted
            last = i == len(links)
            self.draw(other, users, seen, bars + (end if last else tee), bars + ("   " if last else bar))
            self.wanted = ""

    wanted = ""

    def json(self, roots, users=False):
        """The nodes of roots and all they use, or all who use them; everything without roots."""
        kept, queue = set(), list(roots or self.nodes)
        while queue:
            node = queue.pop()
            if node not in kept:
                kept.add(node)
                queue += [other for other, _ in (self.users if users else self.uses).get(node, [])]

        def uses(node):
            out = []
            for other, scope in self.uses.get(node, []):
                if other not in kept:
                    continue
                use = {"id": other, "private": scope == "private"}
                asked = self.asks.get((node, other))
                if asked:
                    use |= {"asks_for": asked[0], "sure": not asked[1]}
                out.append(use)
            return sorted(out, key=lambda u: u["id"].lower())

        targets, deps = [], []
        for node in sorted(kept, key=str.lower):
            name, _, kind = self.nodes[node]
            if node not in self.deps:
                targets.append({"id": node, "name": name, "kind": kind, "uses": uses(node)})
                continue
            version, source, note, own = self.deps[node]
            fetched = source == "fetched"
            deps.append({"id": node, "name": name, "version": version or None, "source": source,
                         "fetched_by": note.lstrip("+") if fetched else None, "note": None if fetched else note or None,
                         "declared": own == "1", "uses": uses(node)})
        return {"targets": targets, "dependencies": deps}

    @staticmethod
    def unicode():
        try:
            "├─└│".encode(sys.stdout.encoding or "ascii")
        except (UnicodeEncodeError, LookupError):
            return False
        return True


def read_tree(p):
    """The tree of the last configure, or of a new one if the project's CMake changed."""
    preset, build_dir = p.active[:2]
    file = Path(build_dir) / "biga_tree.txt"
    current = preset == p.preset and build_dir and generated(Path(build_dir)) and file.is_file()
    sources = [p.root / "CMakeLists.txt", *(p.root / "cmake").glob("*.cmake"), *(p.root / "cmake/biga").glob("*.cmake"),
               *(f for top in CODE_DIRS for f in (p.root / top).glob("**/CMakeLists.txt"))]
    if not current or max((f.stat().st_mtime for f in sources if f.is_file()), default=0) > file.stat().st_mtime:
        seed(p.root, p.loader, p.setting)
        run = quiet_configure(p, relock=False)
        if run.returncode:
            die_configure(p, run, "the project doesn't configure (above)")
        file = Path(p.active[1]) / "biga_tree.txt"
    if not file.is_file():
        die("this project's biga is older and writes no tree: biga upgrade")
    return Tree(file.read_text(encoding="utf-8"))


def cmd_tree(p, args, rest):
    tree = read_tree(p)
    name = args.who or args.target
    if name:
        found = tree.find(name)
        if not found:
            names = sorted({short for short, _, _ in tree.nodes.values()}, key=str.lower)
            die(f"no target or dependency {name}. There are: {', '.join(names) or 'none'}")
        if args.json:
            print_json(tree.json(found, users=bool(args.who)))
            return
        for node in found:
            tree.draw(node, users=bool(args.who))
            if args.who and not tree.users.get(node):
                print("   no target uses it" + (f": biga remove {node}" if tree.nodes[node][2] == "dep" else ""))
        return
    if args.json:
        print_json(tree.json([]))
        return
    own = [n for n in tree.nodes if tree.own(n)]
    if not own and not tree.nodes:
        print("No targets or dependencies yet: biga new, biga add")
        return
    # Tests are left out, they use what's drawn; a library that only tests use isn't.
    kept = [n for n in own if tree.nodes[n][2] != "test"]
    roots = [n for n in kept if not any(u in kept for u, _ in tree.users.get(n, []))]
    seen = set()
    for node in sorted(roots, key=lambda n: (tree.nodes[n][2] != "exe", tree.nodes[n][0].lower())):
        tree.draw(node, seen=seen)
    # Static libraries that link each other have no top.
    for node in kept:
        if node not in seen:
            tree.draw(node, seen=seen)
    only_tests = {t for n in own if n not in kept for t, _ in tree.uses.get(n, [])} - seen
    left = [n for n in tree.nodes if not tree.own(n) and n not in seen]
    for title, nodes in (("Used by tests only", [n for n in left if n in only_tests]),
                         ("Used by no target (biga remove <dependency>)",
                          [n for n in left if tree.nodes[n][2] == "dep" and not tree.users.get(n)]),
                         ("Fetched by a dependency, used by no target",
                          [n for n in left if tree.nodes[n][2] == "fetched" and not tree.users.get(n)])):
        if nodes:
            print(f"\n{title}:\n" + "\n".join(f"  {tree.nodes[n][1]}" for n in sorted(nodes, key=str.lower)))


def cmd_config(p, args, rest):
    p.configure(always=True)


def cmd_vendor(p, args, rest):
    seed(p.root, p.loader, p.setting)
    call(["cmake", "-S", p.root, "--preset", p.preset, "-D", "BIGA_VENDOR=ON"], cwd=p.root)


def cmd_build(p, args, rest):
    p.configure()
    p.listed(args.targets)
    if args.timings:
        p.recorded()
    try:
        p.build(args.targets, rest)
    except SystemExit as e:
        if e.code and "verify_headers" in args.targets:
            print("biga: a header that only another system can compile goes in its target's ONLY_WINDOWS, ONLY_LINUX... "
                  "(`biga self docs targets`, \"Files of one system\")", file=sys.stderr)
        raise
    if args.timings:
        banner("TIMINGS")
        p.script("timings.cmake", f"BUILD_DIR={p.active[1]}", f"BEFORE={p.active[1]}/biga_timings.before")


def build_only_exe(p):
    """`biga run` without a name: builds the project's only executable. The list
    is the last configure's, stale after a `biga new` or a removed target: the
    build reconfigures then, so it's read again after it."""
    def exes():
        return sorted(r[1] for r in p.target_rows() or [] if r[0] == "exe")

    p.configure()
    p.recorded()
    found = exes()
    if len(found) != 1:
        p.configure(always=True)
        found = exes()
    if len(found) == 1:
        p.build(found)
        found = exes()
    if not found:
        die("no executable to run: `biga new <name>` makes one")
    if len(found) > 1:
        die(f"several executables, biga run <name>: {', '.join(found)}")
    return found[0]


def cmd_run(p, args, rest):
    if args.target:
        p.configure()
        if not (p.recorded() / "exe" / args.target).is_file():
            p.configure(always=True)  # one made since the last configure
        exes = Path(p.active[1]) / "exe"
        if not (exes / args.target).is_file():
            there = sorted(f.name for f in exes.glob("*"))
            die(f"there's no program '{args.target}'" + (f", only: {', '.join(there)}" if there else ", nor any other"))
        p.build([args.target])
    else:
        args.target = build_only_exe(p)
    # Path written by CMake (biga_make_exe/biga_make_test).
    exe_file = Path(p.active[1]) / "exe" / args.target
    if not exe_file.is_file():
        die(f"no executable found for target '{args.target}'")
    if ["benchmark", args.target] in (p.target_rows() or []) and p.configured("CMAKE_BUILD_TYPE") == "Debug":
        print(f"biga: {args.target} is a benchmark in a debug build, without optimizations: its times say little. "
              f"biga run --preset release {args.target}", file=sys.stderr)
    banner("RUN")
    rc = foreground([exe_file.read_text(encoding="utf-8").strip(), *rest])
    # Killed by a signal (POSIX: -<signal>): the shell's 128 + <signal>.
    sys.exit(128 - rc if rc < 0 else rc)


def select_tests(p, names):
    """ctest's arguments for those tests. One with NO_CTEST has other names there
    (catch_discover_tests: its cases'): the tests that run its program, by number."""
    own = {r[1] for r in p.target_rows() or [] if r[0] == "test" and r[2:] == ["no_ctest"]}.intersection(names)
    if not own:
        return ["-R", f"^({'|'.join(names)})$"]
    out = subprocess.run(["ctest", *p.target("test"), "--show-only=json-v1"], cwd=p.root, capture_output=True, text=True,
                         errors="replace").stdout
    exes = {Path((Path(p.active[1]) / "exe" / n).read_text(encoding="utf-8").strip()).name for n in own}
    tests = json.loads(out)["tests"] if out.strip() else []
    # Not only the first: an emulator, or a launcher, may be there.
    found = [i for i, t in enumerate(tests, 1)
             if t["name"] in names or exes.intersection(re.split(r"[/\\\\]", a)[-1] for a in t.get("command", []))]
    if not found:
        die(f"ctest has no tests of {', '.join(sorted(own))}: NO_CTEST needs catch_discover_tests(), "
            "gtest_discover_tests() or add_test() in its CMakeLists.txt")
    return ["-I", f"0,0,0,{','.join(map(str, found))}"]


def cmd_test(p, args, rest):
    p.configure()
    p.listed(args.tests)
    # A test's name first: `biga test util` is test_util, not the lib util.
    tests = {r[1] for r in p.target_rows() or [] if r[0] == "test"}
    manual = [r[1] for r in p.target_rows() or [] if r[0] == "manual" and r[1] in args.tests]
    if manual:
        die(f"{manual[0]} is a manual test, not in ctest: biga run {manual[0]}")
    args.tests = [n if n in tests else f"test_{n}" if f"test_{n}" in tests else p.resolve([n])[0] for n in args.tests]
    p.build(args.tests)
    print()
    cmd = ["ctest", *p.target("test"), *rest]
    # As biga's test presets (test-base).
    if cmd[1] == "--test-dir":
        cmd[3:3] = ["--output-on-failure", "-j", p.jobs()]
    elif getattr(args, "jobs", None):
        cmd[3:3] = ["-j", p.jobs()]
    if args.tests:
        # Asked for by name: none of it is a failure.
        cmd += ["--no-tests=error", *select_tests(p, args.tests)]
    proc = subprocess.Popen(cmd, cwd=p.root, stdout=subprocess.PIPE, text=True, errors="replace")
    assert proc.stdout
    for line in proc.stdout:
        if not line.startswith("    Start"):
            print(line, end="", flush=True)
    sys.exit(proc.wait())


def cmd_coverage(p, args, rest):
    # Its own Debug build dir (checks apply), the active preset's left as it
    # is, the root compile_commands.json too; report in
    # .build/coverage/coverage/html/. With --clang..., in a dir of that compiler's.
    build_dir, env = p.root / ".build/coverage", None
    if args.compiler:
        build_dir = p.root / f".build/coverage-{args.compiler}"
        cc, cxx = find_compiler(args.compiler)
        env = {**os.environ, "CC": cc, "CXX": cxx}
    call(["cmake", "-S", p.root, "--preset", "debug", "-B", build_dir, "-D", "BIGA_ACTIVE_PRESET=",
          "-D", "BIGA_USE_COMPILE_COMMANDS=OFF", "-D", "BIGA_ENABLE_COVERAGE=ON", *p.checks(), *p.fresh()], cwd=p.root, env=env)
    call(["cmake", "--build", build_dir, "-j", p.jobs(), "--target", "coverage"], cwd=p.root)


def by_file(text):
    """Lines `<file>:<line>: [warning: ]<text>`, each file once. One may have no
    file or line, or go on in the next ones."""
    files = {}
    last = None
    for line in text.splitlines():
        found = re.match(r"(\S.*?):(\d+): (?:(?:warning|error): )?(.*)|(?:(\S.*?): )?(?:warning|error): (.*)", line)
        if found:
            last = files.setdefault(found[1] or found[4] or "Doxygen", [])
            last.append((found[2] or "", found[3] if found[1] else found[5]))
        elif last is not None and line.strip():
            last.append(("", line.strip()))
    return "\n".join(f"\n{file}\n" + "\n".join(f"  {number:>4}  {said}" for number, said in found)
                     for file, found in files.items())


def cmd_doc(p, args, rest):
    # framework/utils/doc.cmake: the target and its first page.
    p.configure(always=True)  # a library made or removed since the last one
    record = Path(p.active[1]) / "biga_doc.txt"
    found = record.read_text(encoding="utf-8").splitlines() if record.is_file() else []
    if not found:
        die("no libraries to document: `biga doc` documents what the headers of the project's libraries have")
    lists = {title: record.parent / "doc" / name for title, name in
             (("Without documentation", "missing.txt"), ("Warnings", "warnings.txt"))}
    try:
        for file in lists.values():
            file.unlink(missing_ok=True)  # the last run's
        p.build([found[0]])
    finally:  # DOXYGEN_WARN_AS_ERROR: what failed is there
        if args.show:
            for title, file in lists.items():
                if file.is_file():
                    print(f"\n{title}:\n{by_file(file.read_text(encoding='utf-8', errors='replace'))}", flush=True)
            print(flush=True)
    page = Path(found[1])
    if not page.is_file():
        print(f"biga: no web in {page.parent}: DOXYGEN_GENERATE_HTML is off")
        return
    print(f"biga: documentation in {page}")
    if not args.open:
        return
    import webbrowser
    if not webbrowser.open(page.as_uri()):
        die("there's no browser to open it with")


def cmd_install(p, args, rest):
    p.build(["install"])


def cmd_package(p, args, rest):
    p.build(["package"])


def clean_deps_cache(args):
    """framework/utils/clean_deps_cache.cmake; in a project, of the directory its
    preset names. Asks which, all marked, unless --yes."""
    store = os.environ.get("BIGA_DEPS_CACHE_DIR", "")
    here = Path.cwd().resolve()
    if any((d / "cmake/biga/internal/biga.cmake").is_file() for d in (here, *here.parents)):
        p = Project(args)
        store = p.configured("BIGA_DEPS_CACHE_DIR") or p.setting("BIGA_DEPS_CACHE_DIR")
    clean = ["cmake", "-D", f"BIGA_DEPS_CACHE_DIR={store}", "-D", f"DAYS={args.days}"]
    script = ["-P", FRAMEWORK / "utils/clean_deps_cache.cmake"]
    if not args.yes:
        with tempfile.TemporaryDirectory() as tmp:
            listed = Path(tmp) / "list.txt"
            call([*clean, "-D", f"LIST={listed.as_posix()}", *script])
            found = [line.split("|") for line in listed.read_text(encoding="utf-8").splitlines()]
        sources = sum(int(f[1]) for f in found if f[0] == "with")
        found = [(f[0].removeprefix("pkg/"), *f) for f in found if f[0] != "with"]
        if not found:
            print(f"biga: every dependency there was used in the last {args.days} days: nothing to delete" if args.days
                  else "biga: no dependencies there: nothing to delete")
            return
        width = max(len(f[0]) for f in found)
        rows = [f"{name:{width}}  {date}  {-(-int(size) // 2**20):4} MB  {what}" for name, _, what, date, size in found]
        total = -(-(sources + sum(int(f[4]) for f in found)) // 2**20)
        said = f"{total} MB in all" + (f", {-(-sources // 2**20)} MB of them their sources" if sources else "")
        if not terminal():
            show_choices(f"unused for {args.days} days, {said}:", rows, f"biga clean --deps-cache --days {args.days} --yes   (all of them)")
        chosen = select(f"Last used on these dates, {said}. Unmark those to keep", rows, range(len(rows)))
        if not chosen:
            print("biga: nothing deleted")
            return
        clean += ["-D", "ONLY=" + ";".join(found[i][1] for i in sorted(chosen))]
    call([*clean, *script])


def edited_deps(deps):
    """The checkouts in .deps/ with changes of the user's: files changed or added,
    commits. Not what a dependency's own configure changes in its sources, which biga
    notes in <id>.own (importer.cmake, __biga_changes_hash)."""
    checkouts = [d for d in sorted(deps.glob("*-src")) if (d / ".git/HEAD").is_file()]  # else half fetched
    exe = shutil.which("git")
    if not exe:
        return checkouts  # who knows

    def ask(checkout, *args):
        # Its own repo: never the project's, above it, when it isn't a whole one.
        env = {**os.environ, "GIT_CEILING_DIRECTORIES": str(checkout.resolve().parent)}
        run = subprocess.run([exe, "-c", "core.quotePath=off", *args], cwd=checkout, env=env, capture_output=True)
        return None if run.returncode and args[0] == "status" else run.stdout

    out = []
    for checkout in checkouts:
        changes = ask(checkout, "status", "--porcelain", "--untracked-files=all", "--no-renames", "--ignore-submodules=none")
        # git may refuse it (another user's): who knows. A stash is changes too.
        if changes is None or ask(checkout, "stash", "list"):
            out.append(checkout)
            continue
        commits = ask(checkout, "log", "--format=%ae", "biga-base..HEAD").split()
        own = checkout.with_name(checkout.name[:-4] + ".own")
        if changes and own.is_file():
            text = changes
            for line in changes.split(b"\n"):
                file = checkout / os.fsdecode(line[3:])
                if line and file.is_dir():
                    text += ask(file, "diff", "HEAD") + b"\n"
                elif line and file.is_file():
                    text += hashlib.sha1(file.read_bytes()).hexdigest().encode() + b"\n"
            if hashlib.sha1(text).hexdigest() == own.read_text(encoding="utf-8").strip():
                changes = b""
        if changes or any(email != b"biga@localhost" for email in commits):
            out.append(checkout)
    return out


def cmd_clean(p, args, rest):
    paths = []
    if not args.deps or args.all:
        paths += [".build", ".install", ".cache", "compile_commands.json"]
    if args.deps or args.all:
        paths.append(".deps")
    for rel in paths:
        path = p.root / rel
        edited = edited_deps(path) if rel == ".deps" and path.is_dir() and not path.is_symlink() else []
        if edited:
            for each in path.iterdir():
                if each not in edited and not any(each == d.with_name(d.name[:-4] + end) for d in edited
                                                  for end in (".stamp", ".own")):
                    remove_tree(each) if each.is_dir() and not each.is_symlink() else each.unlink()
            print("biga: left there, as they have changes that would be lost, or git can't tell. Save them as a patch "
                  "(cmake/biga/patches/README.md), or delete them by hand:\n"
                  + "\n".join(f"  {rel}/{d.name}" for d in edited), file=sys.stderr)
        elif path.is_dir() and not path.is_symlink():
            remove_tree(path)
        elif path.exists() or path.is_symlink():
            path.unlink()


def cmd_upgrade(p, args, rest):
    current = pinned(p.loader) or die("cmake/biga/internal/biga.cmake has no 'set(__biga_version x.y.z)' line")
    root = p.root
    ours = TEMPLATE / "cmake/biga/internal"
    if numbers(current) == numbers(VERSION) and all(
            (root / "cmake/biga/internal" / f.name).is_file()
            and (root / "cmake/biga/internal" / f.name).read_text(encoding="utf-8") == f.read_text(encoding="utf-8")
            for f in ours.iterdir()):
        print(f"biga: cmake/biga/internal/ is already biga {VERSION}")
        return
    if numbers(current) > numbers(VERSION):
        die(f"cmake/biga/internal/ is biga {current}, newer than this biga ({VERSION}): `biga self update` first")
    # Kept as it was, local edits included (never meant, but nothing stops
    # them): cmake/biga/internal_<old>.bak/, git-ignored by the template's *.bak.
    backup = root / f"cmake/biga/internal_{current}.bak"
    if backup.exists():
        remove_tree(backup)
    shutil.move(root / "cmake/biga/internal", backup)
    shutil.copytree(ours, root / "cmake/biga/internal")
    if numbers(current) == numbers(VERSION):
        print(f"biga: cmake/biga/internal/ was biga {VERSION} with changes; its own files are back, and the changed ones "
              f"are in cmake/biga/{backup.name}/")
        return

    # The release notes after the current version, up to this one.
    log = SHIPPED / "CHANGELOG.md"
    for section in re.split(r"(?m)^(?=## )", log.read_text(encoding="utf-8") if log.is_file() else ""):
        m = re.match(r"## (\d+\.\d+\.\d+)", section)
        if m and numbers(current) < numbers(m.group(1)) <= numbers(VERSION):
            print(section.rstrip() + "\n")

    print(f"biga: cmake/biga/internal/ upgraded from biga {current} to {VERSION}; the old one is in "
          f"cmake/biga/{backup.name}/ (delete it once nothing there is missed).")
    if compat(current) != compat(VERSION):
        print("biga: a release that may break the project: the notes above say what to change.")
    # The project's own copies of template files: left as they are.
    differ = [f for f in (".clang-format", ".clang-tidy", ".gitignore", ".github/workflows/ci.yml", "CMakePresets.json")
              if (root / f).is_file() and (TEMPLATE / f).is_file()
              and (root / f).read_bytes() != (TEMPLATE / f).read_bytes()]
    if differ:
        print(f"biga: yours, unchanged, differ from biga {VERSION}'s template (compare if you like):"
              + "".join(f"\n    {f}" for f in differ))
    major_minor = ".".join(VERSION.split(".")[:2])
    print(f"biga: once the project builds with it, set biga_pre_project(BIGA_VERSION {major_minor}) in CMakeLists.txt.")


USER_PRESET = """{{
  "version": 8,
  "include": ["../../../CMakePresets.json"],
  "configurePresets": [
    {{
      "name": "{name}",
      "inherits": "debug",
      "displayName": "{name} (Debug)",
      "description": "{name}'s settings: cacheVariables (BIGA_DIR, CMAKE_PREFIX_PATH...), environment (CC, CXX...)",
      "cacheVariables": {{}},
      "environment": {{}}
    }}
  ],
  "buildPresets": [
    {{"name": "{name}", "configurePreset": "{name}"}}
  ],
  "testPresets": [
    {{"name": "{name}", "configurePreset": "{name}", "inherits": ["test-base"]}}
  ]
}}
"""


def cmd_user_preset(p, args, rest):
    """A personal preset file, committed (cmake/biga/user_presets/<name>.json),
    and this machine's CMakeUserPresets.json (ignored by git) including it:
    one's settings follow them to every clone."""
    name = args.name
    if not re.fullmatch(r"[A-Za-z0-9][A-Za-z0-9_.-]*", name):
        die(f"a user name: letters, digits, '_', '-' or '.', got '{name}'")
    if name in ("base", "debug", "profile", "release", "test-base"):
        die(f"'{name}' is one of biga's presets: name the file after you")
    rel = f"cmake/biga/user_presets/{name}.json"
    file = p.root / rel
    stub, data = p.user_presets(f'add "{rel}" to its include list')
    if rel not in data.get("include", []):
        run = subprocess.run(["cmake", "--list-presets"], cwd=p.root, capture_output=True, text=True)
        if name in re.findall(r'^\s+"([^"]+)"', run.stdout, re.M):
            die(f"there's a preset '{name}' already, in CMakePresets.json or CMakeUserPresets.json: "
                "another name, or move that one to " + rel)
    if file.is_file():
        print(f"biga: {rel} is there: kept")
    else:
        file.parent.mkdir(parents=True, exist_ok=True)
        file.write_text(USER_PRESET.format(name=name), encoding="utf-8")
        print(f"biga: wrote {rel}: your presets (inherit biga's debug, profile, release); commit it")
    include = data.setdefault("include", [])
    if rel in include:
        print("biga: CMakeUserPresets.json already includes it")
    else:
        include.append(rel)
        data["version"] = max(int(data.get("version", 0)), 4)  # include's
        stub.write_text(json.dumps(data, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")
        print(f"biga: CMakeUserPresets.json (this machine's, ignored by git) includes {rel}")
    print(f"  biga build --preset {name}   (or cmake --preset {name})")


def cmd_set_remote(p, args, rest):
    git_exe = git()
    # Only the project's own repo, not a monorepo's around it.
    top = subprocess.run([git_exe, "-C", p.root, "rev-parse", "--show-toplevel"], capture_output=True, text=True)
    if top.returncode:
        die(f"{p.root} isn't a git repo: `git init` first")
    if Path(top.stdout.strip()).resolve() != p.root:
        die(f"the project is part of the repo at {top.stdout.strip()}: set that repo's remote with git")
    has_origin = subprocess.run([git_exe, "-C", p.root, "remote", "get-url", "origin"], capture_output=True)
    call([git_exe, "-C", p.root, "remote", "set-url" if has_origin.returncode == 0 else "add", "origin", args.url])
    print(f"biga: origin is {args.url}")


def cmd_fmt(p, args, rest):
    p.script("format.cmake", *(["CHECK=ON"] if args.check else []))


def cmd_crash(p, args, rest):
    defs = [f"NAME={args.target}"]
    if args.debug:
        defs.append("MODE=debug")
    elif args.dumps:
        defs += ["MODE=dumps", f"STATE={args.dumps}"]
    p.script("crash.cmake", *defs)


def cmd_new(p, args, rest):
    kind = ("SHARED" if args.lib else "STATIC" if args.static else "HEADER_ONLY" if args.header
            else "MODULE" if args.module else "TEST" if args.test else next((k.upper() for k in PROGRAMS if getattr(args, k)), "EXE"))
    p.script("new_target.cmake", f"NAME={args.name}", f"TYPE={kind}")


# biga add: <prefix>:<org>/<repo>, the host, biga_import_dependency's keyword.
HOSTS = {
    "gh": ("github.com", "GITHUB"),
    "gl": ("gitlab.com", "GITLAB"),
    "bb": ("bitbucket.org", "BITBUCKET"),
    "cb": ("codeberg.org", "CODEBERG"),
}


def dep_source(spec):
    """biga add's <repo>[@<version>]: (keyword, its value, git URL, version or None)."""
    usage = ("biga add <org>/<repo>[@<version>] (GitHub; gh: gl: bb: cb: before it for GitHub, GitLab, Bitbucket, "
             f"Codeberg), or a git URL; got '{spec}'")
    if spec.startswith(tuple(f"{host}/" for host, _ in HOSTS.values())):
        spec = f"https://{spec}"
    m = re.fullmatch(r"(?:(gh|gl|bb|cb):)?([\w-][\w.-]*(?:/[\w.-]+)+?)/?(?:@(.+))?", spec)
    if m:
        host, keyword = HOSTS[m[1] or "gh"]
        path, version = m[2].removesuffix(".git"), m[3]
        # GitLab has groups in groups; the others, <org>/<repo> only.
        if path.count("/") > 1 and keyword != "GITLAB":
            die(usage)
        return keyword, path, f"https://{host}/{path}.git", version
    # <scheme>://[<user>@]<host>/<path>, or git's <user>@<host>:<path>: a
    # version is what follows an @ in the path.
    m = re.fullmatch(r"(\w+://[^/]*/|[\w.-]+@[\w.-]+:)([^@]+?)/?(?:@(.+))?", spec)
    if not m:
        die(usage)
    for host, keyword in HOSTS.values():
        if m[1] == f"https://{host}/":
            return dep_source(next(p for p, h in HOSTS.items() if h[1] == keyword) + ":" + spec[len(m[1]):])
    return "REPOSITORY", m[1] + m[2], m[1] + m[2], m[3]


def tag_version(tag, repo):
    """The release a tag names, as numbers: v1.2.3, 1.2, release-1.2.3,
    <repo>-1_2_3, 2025-08-12. None for others: a pre-release (-rc1, beta), a
    variant (-docking), nightly, one number alone (v3: some repos move it)."""
    prefix = "|".join(["v", "release", "version", "ver", "rel", "r"])
    # foo2-1.2 isn't foo's 2.1.2.
    m = re.fullmatch(rf"(?:(?:{prefix})[-_./]?|{re.escape(repo.lower())}(?:[-_./]|(?!\d+-)))??v?(\d+(?:[._-]\d+)+)", tag.lower())
    if not m:
        return None
    return tuple(int(n) for n in re.findall(r"\d+", m[1]))


class Unreadable(Exception):
    """A git repo that can't be listed."""


def remote_refs(url, mirrors):
    """({tag: object}, {branch: commit}) of a git repo. mirrors: BIGA_DEPS_MIRROR."""
    fetch = url
    for pair in filter(None, mirrors.split(";")):
        prefix, _, mirror = pair.partition("=")
        if url.startswith(prefix):
            fetch = mirror + url[len(prefix):]
            break
    # GIT_TERMINAL_PROMPT=0: GitHub asks for a login where there's no such repo.
    run = subprocess.run([git(), "ls-remote", "--tags", "--heads", "--refs", fetch], capture_output=True, text=True,
                         env={**os.environ, "GIT_TERMINAL_PROMPT": "0"})
    if run.returncode:
        raise Unreadable(f"can't read {url} (no such repo, private, or no network):\n{run.stderr.strip()}")
    refs = [line.split("\t") for line in run.stdout.splitlines() if "\t" in line]
    return tuple({r.removeprefix(kind): commit for commit, r in refs if r.startswith(kind)}
                 for kind in ("refs/tags/", "refs/heads/"))


def dep_tag(url, repo, version, mirrors):
    """The TAG for the version asked for (11.0.2 is v11.0.2 too; a branch or
    a commit as given), or the latest release."""
    if version and re.fullmatch(r"[0-9a-f]{40}", version):
        return version
    try:
        tags, heads = map(list, remote_refs(url, mirrors))
    except Unreadable as e:
        die(str(e))
    releases = sorted((v, t) for t in tags if (v := tag_version(t, repo)))
    if not version:
        if releases:
            return releases[-1][1]
        some = f"tags: {', '.join(tags[-8:])}" if tags else f"no tags; branches: {', '.join(heads[:8])}"
        die(f"no release tag in {url}: give one, biga add <repo>@<tag, branch or commit> ({some})")
    if version in tags or version in heads:
        return version
    asked = tag_version(version, repo)
    same = [t for v, t in releases if v == asked]
    if same:
        return same[-1]
    # v11: the latest 11.x first.
    start = tuple(map(int, re.findall(r"\d+", version))) if re.fullmatch(r"v?\d+(\.\d+)*", version) else None
    near = [t for v, t in reversed(releases) if start and v[:len(start)] == start][:3]
    near = near or difflib.get_close_matches(version, [t for _, t in reversed(releases)] + heads, n=5)
    die(f"no tag or branch '{version}' in {url}" + (f": did you mean {', '.join(near)}?" if near else
        f" (latest release: {releases[-1][1]})" if releases else "") +
        (" A commit goes in full, 40 digits." if re.fullmatch(r"[0-9a-f]{7,39}", version) else ""))


def cmake_calls(text):
    """The commands of a CMake file: (name, args, open, close, nested). args:
    (text, start, end) each, quotes and comments seen as CMake sees them; open
    and close: just after its "(" and at its ")"; nested: in an if(),
    foreach(), function()..."""
    calls, blocks, depth, args, name, start, last = [], 0, 0, [], "", 0, ("", 0)
    for m in CMAKE_TOKEN.finditer(text):
        token = m[0]
        if token.startswith("#"):
            continue
        if token == "(":
            depth += 1
            if depth == 1:
                name, args, start = last[0].lower(), [], m.end()
                continue
        elif token == ")":
            depth -= 1
            if depth == 0:
                if name.startswith("end"):
                    blocks -= 1
                calls.append((name, args, start, m.start(), blocks > 0))
                if name in ("if", "foreach", "while", "function", "macro", "block"):
                    blocks += 1
                continue
        if depth:
            args.append((token, m.start(), m.end()))
        else:
            last = (token, m.start())
    return calls


# A comment (#[[ ]] too), [[ ]], a quoted string, a parenthesis, or a word.
CMAKE_TOKEN = re.compile(r'#\[(=*)\[.*?\]\1\]|#[^\n]*|\[(=*)\[.*?\]\2\]|[()]|(?:[^\s()#"\\]|\\.|"(?:[^"\\]|\\.)*")+', re.S)
# What ends a DEPS list in a biga_make_* call (framework/utils/scaffolding.cmake).
BIGA_KEYWORDS = {"DEPS", "PRIVATE_DEPS", "EXCLUDE", "LTO", "PCH", "NO_INSTALL", "INSTALL", "GUI", "LEGACY_INCLUDES",
               "VERSION", "DUPLICATE_OK", "INTERNALS_OF", "ARGS", "NO_CTEST", "EXPORTS", "PRIVATE_HEADERS", "INCLUDE_PREFIX",
               "ONLY_WINDOWS", "ONLY_LINUX", "ONLY_BSD", "ONLY_MACOS", "ONLY_UNIX", "LAUNCHER", "UNDEFINED_OK"}


def dep_lists(args):
    """{"DEPS": [...], "PRIVATE_DEPS": [...]} of a biga_make_* call: the
    keyword's own arg first, then its values'; only the ones given."""
    out, into = {}, None
    for arg in args:
        if arg[0] in BIGA_KEYWORDS:
            into = out.setdefault(arg[0], []) if arg[0] in ("DEPS", "PRIVATE_DEPS") else None
        if into is not None:
            into.append(arg)
    return out


def unquoted(arg):
    return arg[0].strip('"')


def drop_arg(text, start, end):
    """text without the arg there: its whole line if alone in it."""
    line = text.rfind("\n", 0, start) + 1
    rest = re.compile(r"[ \t]*(?:#(?!\[=*\[)[^\n]*)?(\n|\Z)").match(text, end)
    if not text[line:start].strip():
        if rest:
            return text[:line] + text[rest.end():]
        # `)` or more args after it: up to the last line with something, unless a
        # comment ends that one and would take them in.
        if "#" in text[:line].rstrip().rpartition("\n")[2]:
            return text[:start] + text[end:].lstrip(" \t")
    return text[:start].rstrip() + text[end:] if text[:start].rstrip()[-1:] != "(" else (
        text[:start] + text[end:].lstrip(" \t"))


def put_arg(text, after, value):
    """text with value after the arg that ends there, on a line of its own if
    that one is on its own."""
    line = text.rfind("\n", 0, after) + 1
    indent = re.match(r"[ \t]*", text[line:])[0]
    rest = re.compile(r"[ \t]*(?:#[^\n]*)?(?=\n)").match(text, after)
    if len(text[line:after].split()) == 1 and "(" not in text[line:after]:
        at = rest.end() if rest else after
        return text[:at] + "\n" + indent + value + text[at:]
    return text[:after] + " " + value + text[after:]


class Target:
    """A biga_make_* call that links deps: `name` as biga list shows it, `kind`
    (EXE, SHARED, STATIC, HEADER_ONLY, MODULE, TEST, TESTS, EXAMPLES) and `why` biga can't
    edit it, if so."""
    def __init__(self, root, file, name, kind, line):
        self.root, self.file, self.name, self.kind, self.line = root, file, name, kind, line
        self.why = ""

    @property
    def where(self):
        return f"{self.file.relative_to(self.root).as_posix()}:{self.line}"

    @property
    def label(self):
        if self.kind in ("TESTS", *(f"{k}s".upper() for k in PROGRAMS)):
            return f"each one-file {self.kind[:-1].lower()}"
        return {"EXE": "executable", "TEST": "test"}.get(self.kind, self.kind.lower().replace("_", "-") + " library")

    def call(self, text):
        for name, args, start, end, _ in cmake_calls(text):
            if target_of(name, args) == (self.name, self.kind):
                return args, start, end
        raise LookupError(self.name)

    def linked(self, dep):
        """The keyword dep is listed under, or ""."""
        lists = dep_lists(self.call(read_text(self.file))[0])
        return next((k for k, args in lists.items() if dep in [unquoted(a) for a in args[1:]]), "")

    @property
    def variable(self):
        """Its DEPS hold a variable: what's in it, biga can't tell."""
        lists = dep_lists(self.call(read_text(self.file))[0])
        return any("${" in a[0] for args in lists.values() for a in args)

    def keyword(self, private):
        # The others' callers link nothing through them: DEPS only.
        return "PRIVATE_DEPS" if private and self.kind in ("SHARED", "STATIC") else "DEPS"

    def edited(self, text, dep, keyword):
        """text with dep under keyword, or under none ("")."""
        while True:
            args, start, end = self.call(text)
            lists = dep_lists(args)
            old = next((a for k, values in lists.items() if k != keyword for a in values[1:] if unquoted(a) == dep), None)
            if not old:
                break
            values = next(v for v in lists.values() if old in v)
            # The last one takes its keyword along.
            text = drop_arg(text, *old[1:])
            if len(values) == 2:
                text = drop_arg(text, *values[0][1:])
        if not keyword or dep in [unquoted(a) for a in lists.get(keyword, [])]:
            return text
        if keyword in lists:
            return put_arg(text, lists[keyword][-1][2], dep)
        for word, at, _ in args:
            # A keyword per line: one more.
            indent = text[text.rfind("\n", 0, at) + 1:at]
            if word in BIGA_KEYWORDS and not indent.strip():
                rest = re.compile(r"[ \t]*(?:#[^\n]*)?(?=\n)").match(text, args[-1][2])
                at = rest.end() if rest else args[-1][2]
                return text[:at] + f"\n{indent}{keyword} {dep}" + text[at:]
        if args:
            return put_arg(text, args[-1][2], f"{keyword} {dep}")
        return text[:start] + f"{keyword} {dep}" + text[start:]


def target_of(command, args):
    """(name, kind) of the target a call makes, or None."""
    words = [a[0].strip('"') for a in args]
    each = command.removeprefix("biga_make_")
    if each != command and each in ("tests", *(f"{k}s" for k in PROGRAMS)):
        return each, each.upper()
    if command in ("biga_make_exe", "biga_make_test", "biga_make_manual_test") and words:
        return words[0], "EXE" if command == "biga_make_exe" else "TEST"
    if command == "biga_make_lib" and len(words) > 1:
        return words[0], words[1]
    return None


def read_text(file):
    # A comment may be in another encoding: its bytes go back as they were.
    return file.read_bytes().decode("utf-8-sig", "surrogateescape").replace("\r\n", "\n")


def write_text(file, text):
    was = file.read_bytes()
    lines = was.decode("utf-8-sig", "surrogateescape").splitlines(keepends=True) if b"\r\n" in was else []
    if any(not line.endswith("\r\n") for line in lines[:-1]):
        # Both line endings: each line keeps its own.
        old = [line.rstrip("\r\n") for line in lines]
        new = text.split("\n")
        ends = ["\r\n"] * len(new)
        for block in difflib.SequenceMatcher(None, old, new, autojunk=False).get_matching_blocks():
            for i in range(block.size):
                ends[block.b + i] = lines[block.a + i][len(old[block.a + i]):] or "\r\n"
        ends[-1] = ""
        text = "".join(line + end for line, end in zip(new, ends))
    elif lines:
        text = text.replace("\n", "\r\n")
    file.write_bytes((b"\xef\xbb\xbf" if was.startswith(b"\xef\xbb\xbf") else b"") + text.encode("utf-8", "surrogateescape"))


def put_back(before, written):
    """Files as they were before biga wrote them: {file: bytes}, None for one that
    wasn't there. Not one changed since by someone else (written: what biga left)."""
    for f, was in before.items():
        now = f.read_bytes() if f.is_file() else None
        if now == was:
            continue
        if f in written and now != written[f]:
            print(f"biga: {f.name} was changed meanwhile: left as it is, with what biga wrote in it", file=sys.stderr)
        elif was is None:
            f.unlink(missing_ok=True)
        else:
            f.write_bytes(was)


def link_targets(root):
    """The targets under targets/ and tests/, as their CMakeLists.txt say."""
    out = {}
    for top in CODE_DIRS:
        for file in sorted((root / top).rglob("CMakeLists.txt")):
            text = read_text(file)
            for command, args, start, _, nested in cmake_calls(text):
                made = target_of(command, args)
                if not made or "$" in "".join(made):
                    continue
                target = Target(root, file, *made, text.count("\n", 0, start) + 1)
                if nested:
                    target.why = "it's in an if(), a loop or a function"
                elif made[0] in out:
                    target.why = f"it's also made in {out[made[0]].where}"
                elif not dep_lists(args) and any(a[0].startswith("${") for a in args):
                    target.why = "its args come from a variable"
                out[made[0]] = target
    return out


def link_deps(root, targets):
    """What a target can list in DEPS: cmake/biga/deps.cmake's names, then the
    project's own libs."""
    deps = root / "cmake/biga/deps.cmake"
    names = [n for call in cmake_calls(read_text(deps) if deps.is_file() else "") for n in declares(call)]
    project = next((args[0][0] for command, args, *_ in cmake_calls(read_text(root / "CMakeLists.txt"))
                    if command == "project" and args), "").strip('"')
    own = [f"{project}::{t.name}" for t in targets.values() if t.kind in ("SHARED", "STATIC", "HEADER_ONLY")]
    return list(dict.fromkeys(n for n in names if "$" not in n)), own


def named(asked, names, what):
    """The one of names asked for: exact, its part after ::, either in another
    case or with -/_ swapped, or its part before :: (CURL for CURL::libcurl).
    A close one is asked about."""
    def key(name):
        return name.lower().replace("-", "_")

    for same in (lambda n: asked == n, lambda n: asked == n.split("::")[-1],
                 lambda n: key(asked) in (key(n), key(n.split("::")[-1])),
                 lambda n: key(asked) == key(n.split("::")[0])):
        matches = [n for n in names if same(n)]
        if len(matches) > 1:
            if not terminal():
                die(f"several match '{asked}': {', '.join(matches)}")
            return matches[select(f"Several match '{asked}'. Which one?", matches)]
        if matches:
            return matches[0]
    by_key = {k: n for n in reversed(names) for k in (key(n.split("::")[-1]), key(n))}
    near = difflib.get_close_matches(key(asked), by_key, n=1, cutoff=0.75)
    if near and terminal() and yes(f"No {what} '{asked}'. Did you mean {by_key[near[0]]}?"):
        return by_key[near[0]]
    hint = f"did you mean {by_key[near[0]]}?" if near else f"there are: {', '.join(names)}" if names else "there are none"
    die(f"no {what} '{asked}': {hint}")


def terminal():
    return sys.stdin.isatty() and sys.stdout.isatty()


def yes(question, default=True):
    answer = input(f"biga: {question} {'[Y/n]' if default else '[y/N]'} ").strip().lower()
    return answer in ("y", "yes") if answer else default


def keys():
    """Keys as they're pressed: up, down, space, enter, escape, or the
    character. Ctrl+C raises KeyboardInterrupt."""
    if sys.platform == "win32":
        import msvcrt
        while True:
            c = msvcrt.getwch()
            if c == "\x03":
                raise KeyboardInterrupt
            if c in ("\x00", "\xe0"):
                yield {"H": "up", "P": "down"}.get(msvcrt.getwch(), "")
            else:
                yield {"\r": "enter", " ": "space", "\x1b": "escape"}.get(c, c)
    else:
        while True:
            data = os.read(sys.stdin.fileno(), 64).decode("utf-8", "replace")
            if not data:
                raise EOFError
            for c in re.findall(r"\x1b[\[O][0-9;]*[A-Za-z~]|.", data, re.S):
                yield {"\x1b[A": "up", "\x1bOA": "up", "\x1b[B": "down", "\x1bOB": "down", "\r": "enter", "\n": "enter",
                       " ": "space", "\x1b": "escape"}.get(c, c)


def select(question, rows, marked=None):
    """The index of the row chosen with the arrows and Enter; given `marked`
    (indexes), the set left marked, Space changing one."""
    many = marked is not None
    chosen = set(marked or ())
    if os.environ.get("TERM") == "dumb":  # no cursor to move
        print(f"biga: {question}")
        while True:
            for i, row in enumerate(rows):
                print(f"  {i + 1}. {('[x] ' if i in chosen else '[ ] ') if many else ''}{row}")
            answer = input("Numbers to mark or unmark, Enter to accept> " if many else "Number> ").split()
            if many and not answer:
                return chosen
            if not all(a.isdigit() and 1 <= int(a) <= len(rows) for a in answer) or not (many or len(answer) == 1):
                print(f"biga: 1 to {len(rows)}" + (", several with spaces between" if many else ""))
            elif many:
                chosen ^= {int(a) - 1 for a in answer}
            else:
                return int(answer[0]) - 1

    if sys.platform == "win32":
        os.system("")  # turns on the console's escape sequences
        saved = None
    else:
        import termios
        import tty
        saved = termios.tcgetattr(sys.stdin)
        tty.setcbreak(sys.stdin)
    at = top = 0
    drawn = 0
    size = shutil.get_terminal_size()
    height = max(3, min(len(rows), size.lines - 3))
    try:
        print(f"biga: {question} ({'Space marks, ' if many else ''}Enter)\x1b[?25l", flush=True)
        pressed = keys()
        while True:
            top = min(max(top, at - height + 1), at)
            lines = []
            for i in range(top, min(top + height, len(rows))):
                line = f"{'>' if i == at else ' '} {('[x] ' if i in chosen else '[ ] ') if many else ''}{rows[i]}"
                line = line[:size.columns - 1]
                lines.append(f"\x1b[1m{line}\x1b[0m" if i == at else line)
            print((f"\x1b[{drawn}A" if drawn else "") + "".join(f"\x1b[2K{line}\n" for line in lines), end="", flush=True)
            drawn = len(lines)
            key = next(pressed)
            if key in ("up", "k"):
                at = (at - 1) % len(rows)
            elif key in ("down", "j"):
                at = (at + 1) % len(rows)
            elif key == "space" and many:
                chosen ^= {at}
            elif key == "enter":
                return chosen if many else at
            elif key == "escape":
                raise KeyboardInterrupt
    finally:
        print("\x1b[?25h", end="", flush=True)
        if saved:
            termios.tcsetattr(sys.stdin, termios.TCSADRAIN, saved)


def quiet_configure(p, relock=True, defs=(), **env):
    """Not the project's configure log: the user asked for something else. With
    relock, an edit of deps.cmake: cmake/biga/deps.lock follows it, --locked or not."""
    if relock:
        env["__BIGA_RELOCK"] = "1"
    return subprocess.run(["cmake", "-S", str(p.root), "--preset", p.preset, *(a for d in defs for a in ("-D", d))],
                          cwd=p.root, env={**os.environ, **env}, stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                          text=True, encoding="utf-8", errors="replace")


def configure_error(run):
    """The error, not the configure log before it."""
    return run.stdout[max(run.stdout.find("CMake Error"), 0):].strip()


def export_hint(p, run, tried=None):
    """What to do about the usual failure of a lib that's installed: a dep
    whose install rules are off inside another project. tried: the options
    that didn't turn them on, if already looked for."""
    text = " ".join(run.stdout.split())
    clash = re.search(r'cannot create (?:ALIAS|imported) target "([^"]+)" because another target with the same name', text)
    if clash:
        deps = p.root / "cmake/biga/deps.cmake"
        source = read_text(deps) if deps.is_file() else ""
        line = next((source.count("\n", 0, c[2]) + 1 for c in cmake_calls(source)
                     if any(n.split("::")[0] == clash[1].split("::")[0] for n in declares(c))), None)
        # biga's own warning, before the error, says it better.
        fetched = re.search(r"\S+, imported before, already fetched its own.*?both use it", text)
        return (f"\nbiga: two dependencies bring {clash[1]}" + (f", one declared in cmake/biga/deps.cmake:{line}" if line else "")
                + (f": {fetched[0]}" if fetched else ". Keep one: biga remove <dependency>"))
    missing = missing_packages(run)
    if missing:
        return f"\nbiga: packages it needs aren't installed: {', '.join(missing)}. Install them, with their development files"
    if "not in any export set" not in text:
        return ""
    # The one named as the dep: fmt's FMT_INSTALL, zlib's ZLIB_INSTALL.
    dep = re.search(r'includes target "([^"]*)" which requires target "([^"]*)"', text)
    options = install_options(p, "_".join(dep.groups()) if dep else "")
    option = next(iter([*told_option(run), *(o for o, near in options if near)]), options[0][0] if len(options) == 1 else "<name>_INSTALL=ON")
    failed = f", and no option of it turned them on (tried {', '.join(tried)})" if tried else ""
    turn_on = "" if tried else f"  turn them on in cmake/biga/deps.cmake, with its own option: OPTIONS {option}\n"
    return (f"\nbiga: an installed library needs the install rules of what it uses, off in this dependency{failed}. Any of:\n"
            f"{turn_on}"
            "  in a SHARED library, PRIVATE_DEPS: biga link <dependency> <library> --private\n"
            "  in an app that shares no library: biga_setup_export(NO_PACKAGE)\n"
            "(biga self docs install)")


def wanted_standard(p, run):
    """The OPTIONS for a dependency that stopped at its C++ standard, "" if it
    didn't: they get the compiler's default (C++14 in Visual Studio), not the project's."""
    error = " ".join(configure_error(run).split())
    if not re.search(r"\bc\+\+ ?(?:>=?|<=?|(?:standard )?version|standard)? ?\d[\dxyz]\b|cxx_std(?:_\d\d|andard)", error, re.I):
        return ""
    # The log: a biga before 0.18.1, which doesn't keep it.
    m = re.search(r"C\+\+ standard +-> (\d+)", run.stdout)
    standard = m[1] if m else p.configured("__biga_cxx_standard")
    return f"CMAKE_CXX_STANDARD={standard}" if standard else ""


def missing_packages(run):
    """The packages find_package(REQUIRED) stopped at."""
    names = []
    for block in re.findall(r"CMake Error at .*?(?=Call Stack|\nCMake |\Z)", run.stdout, re.S):
        block = " ".join(block.split())
        if "unsuitable version" not in block:
            names += re.findall(r'Could NOT find ([\w.+-]+)|Could not find a package configuration file provided by "([^"]+)"', block)
    return list(dict.fromkeys(a or b for a, b in names))


def told_option(run):
    """The option that framework's __biga_warn_rules_off names, [] if none or several."""
    told = re.search(r"Turn them on in its import, OPTIONS (\w+=\w+)[ ,](?!\w+=)", " ".join(run.stdout.split()))
    return [told[1]] if told else []


def install_options(p, dep):
    """[(<NAME>=<value>, whether it's named as dep)]: what may turn a
    dependency's install rules on, by the cache: its INSTALL options that are
    off, or on with a name that says no (DISABLE_...). Those named as it first."""
    cache = Path(p.active[1] or p.root / ".build" / p.preset) / "CMakeCache.txt"
    text = cache.read_text(encoding="utf-8", errors="replace") if cache.is_file() else ""
    out = []
    # STRING: one its OPTIONS set.
    for name, value in re.findall(r"^(\w*INSTALL\w*):(?:BOOL|STRING)=(ON|OFF|TRUE|FALSE|YES|NO|Y|N|1|0)$", text, re.M | re.I):
        words = set(name.upper().split("_"))
        negative = bool(words & {"DISABLE", "NO", "NOT", "SKIP", "WITHOUT"})
        if words & {"CMAKE", "BIGA", "CPACK"} or (value.upper() in ("ON", "TRUE", "YES", "1", "Y")) != negative:
            continue
        key = "_".join(w for w in name.lower().split("_") if w not in ("enable", "build", "install"))
        near = bool(key) and key in dep.lower().replace("-", "_")
        out.append((f"{name}={'OFF' if negative else 'ON'}", near))
    return sorted(out, key=lambda o: not o[1])


def die_configure(p, run, what):
    print(configure_error(run) + export_hint(p, run), flush=True)  # before die's, on stderr
    die(what)


@contextlib.contextmanager
def undone_if_killed():
    """A closed terminal or a kill ends biga as Ctrl+C does, through the
    finally that puts the files back."""
    def end(number, _frame):
        sys.exit(128 + number)
    # Not one ignored already: nohup's.
    names = [n for n in ("SIGTERM", "SIGHUP", "SIGBREAK")
             if hasattr(signal, n) and signal.getsignal(getattr(signal, n)) != signal.SIG_IGN]
    before = {n: signal.signal(getattr(signal, n), end) for n in names}
    try:
        yield
    finally:
        for n, handler in before.items():
            signal.signal(getattr(signal, n), handler)


def choose_links(dep, targets, private=False):
    """Asks which targets use dep: {target: keyword, "" to remove it}."""
    editable = editable_of(targets)
    if not editable:
        return {}
    linked = [t.linked(dep) for t in editable]
    chosen = select(f"Who uses {dep}?", target_rows(editable), [i for i, k in enumerate(linked) if k])
    changes = {}
    for i, t in enumerate(editable):
        if linked[i] and i not in chosen:
            changes[t] = ""
        elif i in chosen and not linked[i]:
            keyword = t.keyword(True)
            if keyword == "PRIVATE_DEPS" and not private:
                keyword = ("DEPS", "PRIVATE_DEPS")[select(f"Where does {t.name} use it?", [
                    "In its public headers too (DEPS)", "Only in its .cpp files (PRIVATE_DEPS)"])]
            changes[t] = keyword
    return changes


def editable_of(targets):
    """The ones biga can edit; the others said."""
    for t in targets:
        if t.why:
            print(f"biga: {t.name} isn't listed, {t.why}: edit {t.where} by hand")
    return [t for t in targets if not t.why]


def target_rows(targets):
    width = max((len(t.name) for t in targets), default=0)
    return [f"{t.name:{width}}  {t.label}" for t in targets]


def dep_rows(names, own, targets):
    width = max(map(len, names))
    rows = []
    for name in names:
        users = [t.name for t in targets.values() if t.linked(name)]
        rows.append(f"{name:{width}}  {'used by ' + ', '.join(users) if users else 'not used'}"
                    + ("  (this project's)" if name in own else ""))
    return rows


def show_choices(title, rows, *commands):
    """What a menu would ask, where nobody can answer (CI, a pipe): the
    choices, and the commands to give them in. Not a success: nothing's done."""
    print("\n".join([title, *(f"  {row}" for row in rows), "", *commands]), flush=True)
    sys.exit(1)


def sync_vendor(p):
    """`biga vendor`, after an edit of cmake/biga/deps.cmake: only in projects that use it."""
    if not (p.root / "cmake/biga/vendor").is_dir():
        return
    run = quiet_configure(p, defs=["BIGA_VENDOR=ON"])
    if run.returncode:
        print(configure_error(run) + "\nbiga: cmake/biga/vendor/ isn't up to date (above): `biga vendor`", file=sys.stderr)
        return
    for warning in re.findall(r"^\s*(biga\s+vendor:\s.*?)(?=\n\s*\n|\nCall Stack)", run.stdout, re.S | re.M):
        print(" ".join(warning.split()), file=sys.stderr)
    written = re.findall(r"Written -> (cmake/biga/vendor/\S+)", run.stdout)
    if written:
        print(f"Written: {', '.join(written)}")


def drop_vendored(p, gone):
    """Deletes from cmake/biga/vendor/ the sources of the repo of `gone`, an Imported,
    unless cmake/biga/deps.cmake still imports it."""
    if any(same_repo(d.url, gone.url) for d in imported_deps(read_text(p.root / "cmake/biga/deps.cmake"))):
        return
    for record in (p.root / "cmake/biga/vendor").glob("*.txt"):
        # <url>@<tag> [submodules:...]
        url = (read_text(record).split() or [""])[0].rpartition("@")[0]
        copy = record.with_suffix("")
        if same_repo(url, gone.url) and copy.is_dir() and not copy.is_symlink():
            remove_tree(copy)
            record.unlink()
            print(f"Deleted: cmake/biga/vendor/{copy.name}")
            # Back, if a biga project in this one imports it.
            sync_vendor(p)


def try_edits(p, edits):
    """Writes {file: text} and configures: the run. If that fails, the files
    are put back."""
    before = {f: f.read_bytes() for f in edits}
    lock = p.root / "cmake/biga/deps.lock"
    if lock.is_file():  # configure rewrites it
        before[lock] = lock.read_bytes()
    done, written = False, {}
    with undone_if_killed():
        try:
            for f, text in edits.items():
                write_text(f, text)
                written[f] = f.read_bytes()
            run = quiet_configure(p, relock=any(f.name in ("deps.cmake", "deps.lock") for f in edits))
            done = run.returncode == 0
            return run
        finally:
            if not done:
                put_back(before, written)


def apply_edits(p, edits):
    """try_edits, ending biga if the project no longer configures. False if
    there was nothing to change."""
    edits = {f: text for f, text in edits.items() if text != read_text(f)}
    if not edits:
        print("biga: nothing to change")
        return False
    seed(p.root, p.loader, p.setting)
    print("biga: checking that the project configures", flush=True)
    run = try_edits(p, edits)
    tried = []
    if run.returncode and with_install_rules(p, edits, run, tried):
        return True
    if run.returncode:
        error = configure_error(run) + export_hint(p, run, tried or None)
        was = quiet_configure(p)
        if was.returncode:
            die_configure(p, was, "the project doesn't configure as it is (above): nothing changed")
        print(error, flush=True)  # before die's, on stderr
        die("the project doesn't configure like that (above); its files are as they were")
    write_install_options(p, run)
    return True


def write_install_options(p, run):
    """In deps.cmake, the options that turn on the install rules an installed
    library needs, when only the deps cache did (utils/export.cmake warns): the
    project is then the same without it."""
    deps = p.root / "cmake/biga/deps.cmake"
    found = re.findall(r"biga_import_dependency\((\S+)\): an installed library needs its install rules, which only "
                       r"BIGA_DEPS_CACHE turned on:.*?OPTIONS ((?:\w+=\w+ ?)+)", " ".join(run.stdout.split()))
    text = was = read_text(deps) if found else ""
    added = []
    for dep, options in dict(found).items():
        if any(dep in declares(c) and c[0] == "biga_import_dependency" and not c[4] for c in cmake_calls(text)):
            for option in options.split():
                text = with_option(text, dep, option)
            added.append(f"OPTIONS {options.strip()} to {dep}")
    if text != was and try_edits(p, {deps: text}).returncode == 0:
        print(f"Added {', '.join(added)} in cmake/biga/deps.cmake: an installed library needs its install rules")


# What ends an OPTIONS list in biga_import_dependency (framework/utils/importer.cmake).
IMPORT_KEYWORDS = {"DUPLICATE_OK", "REPOSITORY", "GITHUB", "GITLAB", "BITBUCKET", "CODEBERG", "TAG", "SOURCE_SUBDIR",
                   "INCLUDE_DIR",
                   "BUILD_TYPE", "PACKAGE", "COMPONENTS", "OPTIONS", "DEFINES", "COMPILERS", "PATCH", "SUBMODULES", "INSTALL_HEADERS",
                   "CACHE", "DEV"}


def with_option(text, name, option):
    """deps.cmake with an option (<NAME>=<value>) in the OPTIONS of the import
    that configures name's repo, its first one."""
    calls = [c for c in cmake_calls(text) if c[0] == "biga_import_dependency" and c[1]]
    url = next(import_args(c)[1] for c in calls if name in declares(c))
    call = next(c for c in calls if name in declares(c) or (url and same_repo(import_args(c)[1], url)))
    args = call[1]
    words = [a[0] for a in args]
    if "OPTIONS" in words:
        last = words.index("OPTIONS")
        while last + 1 < len(words) and words[last + 1] not in IMPORT_KEYWORDS:
            last += 1
            if words[last].strip('"').split("=")[0] == option.split("=")[0]:
                return text[:args[last][1]] + option + text[args[last][2]:]
        return text[:args[last][2]] + " " + option + text[args[last][2]:]
    row = re.search(r"(\r?\n[ \t]*)TAG([ \t]+)", text[call[2]:call[3]])
    line = f"{row[1]}OPTIONS{' ' * max(1, len(row[2]) - 4)}" if row else " OPTIONS "
    # After a comment on the last line, #[[ ]] too.
    at = args[-1][2]
    at = re.compile(r"(?:[ \t]*#\[(=*)\[.*?\]\1\])*(?:[ \t]*#(?!\[=*\[)[^\r\n]*)?", re.S).match(text, at).end() if row else at
    return text[:at] + line + option + text[at:]


def with_install_rules(p, edits, run, tried):
    """When edits fail because an installed library uses a dependency whose
    install rules are off: finds the option of it that turns them on, by
    configuring with it, and adds it to deps.cmake once told to (without a
    terminal, says so). True if the edits are in place; else what it tried is in
    tried."""
    deps = p.root / "cmake/biga/deps.cmake"
    text = edits.get(deps) or (read_text(deps) if deps.is_file() else "")

    def off(run):
        """The dependency CMake stops at, as deps.cmake declares it."""
        found = re.search(r'includes target "([^"]+)" which requires target "[^"]+" that is not in any export set',
                          " ".join(run.stdout.split()))
        return next((n for c in cmake_calls(text) if found and c[0] == "biga_import_dependency"
                     for n in declares(c) if found[1] == "__biga_dep_" + n.replace("::", "_")), None)

    before = {f: f.read_bytes() for f in {*edits, deps, p.root / "cmake/biga/deps.lock"} if f.is_file()}
    written = {}
    added = {}
    accepted = False
    with undone_if_killed():
        try:
            while run.returncode:
                dep = off(run)
                if not dep or dep in added:
                    return False
                print(f"biga: an installed library needs {dep}'s install rules, which are off: looking for its option", flush=True)
                tried.clear()
                for option in dict.fromkeys([*told_option(run), *(o for o, _ in install_options(p, dep)[:6])]):
                    tried.append(option)
                    new = with_option(text, dep, option)
                    trial = try_edits(p, {**edits, deps: new})
                    if not trial.returncode:
                        written = {f: f.read_bytes() for f in {*edits, deps}}
                    if not trial.returncode or off(trial) not in (None, dep):
                        added[dep], text, run = option, new, trial
                        break
                else:
                    return False
            what = ", ".join(f"OPTIONS {option} to {dep}" for dep, option in added.items())
            try:
                accepted = not terminal() or yes(f"It configures with {what}. Add it in cmake/biga/deps.cmake?")
            except EOFError:
                pass
            if not accepted:
                die("nothing changed. In a SHARED library whose headers don't include it, it isn't needed with "
                    "PRIVATE_DEPS: biga link <dependency> <library> --private")
            print(f"Added {what} in cmake/biga/deps.cmake")
            return True
        finally:
            if not accepted:
                put_back(before, written)


def link_edits(dep, changes):
    """{file: text} with each target's dep under its keyword, or removed ("")."""
    edits = {}
    for t, keyword in changes.items():
        edits[t.file] = t.edited(edits.get(t.file) or read_text(t.file), dep, keyword)
    return edits


def apply_links(p, dep, changes):
    if apply_edits(p, link_edits(dep, changes)):
        for t, keyword in changes.items():
            print(f"{t.name}: {keyword + ' ' + dep if keyword else dep + ' removed'}  ({t.where})")


def mentions(root, dep, edits=None):
    """Where the project's CMake files name dep (<file>:<line>), but its
    declaration: a target_link_libraries() by hand, a call biga doesn't edit.
    edits: {file: text}, in place of what's on disk."""
    # After one `:`, a generator expression's: $<$<CONFIG:Debug>:fmt::fmt>.
    word = re.compile(rf"(?<![\w.+-])(?<!::){re.escape(dep)}(?![\w:.+-])")
    files = [root / "CMakeLists.txt", *sorted((root / "cmake").glob("*.cmake")), *sorted((root / "cmake/biga").glob("*.cmake")),
             *(f for top in CODE_DIRS for f in sorted((root / top).rglob("CMakeLists.txt")))]
    out = []
    for file in files:
        if file == root / "cmake/biga/deps.cmake" or not file.is_file():
            continue
        text = (edits or {}).get(file) or read_text(file)
        out += [f"{file.relative_to(root).as_posix()}:" + str(text.count("\n", 0, at) + 1)
                for _, args, *_ in cmake_calls(text) for value, at, _ in args if word.search(value)]
    return out


def undeclared(root, dep):
    """cmake/biga/deps.cmake without dep: its name in a call for several, or its call and
    the comment right above."""
    file = root / "cmake/biga/deps.cmake"
    text = read_text(file)
    while True:
        call = next((c for c in cmake_calls(text) if dep in declares(c)), None)
        if not call:
            return text
        _, args, start, end, nested = call
        start = re.search(r"\w+\s*\(\Z", text[:start]).start()
        if nested:
            die(f"{dep} is declared in an if(), a loop or a function: remove it by hand, "
                f"cmake/biga/deps.cmake:{text.count(chr(10), 0, start) + 1}")
        names = declares(call)
        if len(names) > 1:
            text = drop_arg(text, *args[names.index(dep)][1:])
            continue
        start = text.rfind("\n", 0, start) + 1
        end = re.compile(r"\)[^\n]*\n?").match(text, end).end()
        above = re.search(r"(?:^[ \t]*#[^\n]*\n)+\Z", text[:start], re.M)
        # The file's own header stays, a call commented out, and what is said of
        # this one and the next.
        if (above and above.start() > 0 and not re.search(r"#[ \t]*\w+[ \t]*\(", above[0])
                and not text[end:].partition("\n")[0].strip()):
            start = above.start()
        head, tail = text[:start], text[end:]
        # The blank line that set it apart.
        if head.endswith("\n\n") and (not tail or tail.startswith("\n")):
            head = head[:-1]
        text = head + tail


def declares(call):
    """The dependencies a cmake/biga/deps.cmake call declares: its first argument, and
    those after it with a :: (framework/utils/importer.cmake, __biga_split_names)."""
    command, args, *_ = call
    if command not in ("biga_import_dependency", "biga_find_dependency", "biga_import_prebuilt") or not args:
        return []
    names = [args[0][0].strip('"')]
    for word, *_ in args[1:] if command != "biga_import_prebuilt" else []:
        if not re.fullmatch(r'"?[\w.+-]+::[\w.:+-]+"?', word):
            break
        names.append(word.strip('"'))
    return names


def unused(p, dep, menu):
    """After a target stopped using dep: with no user left, offers to remove
    its declaration, or says how when the targets were given, not chosen."""
    if mentions(p.root, dep):
        return
    if menu and yes(f"Nobody uses {dep} now. Remove it from cmake/biga/deps.cmake too?", False):
        if apply_edits(p, {p.root / "cmake/biga/deps.cmake": undeclared(p.root, dep)}):
            print(f"Removed {dep} from cmake/biga/deps.cmake")
    else:
        print(f"Nobody uses {dep} now: `biga remove {dep}` removes it from cmake/biga/deps.cmake")


def cmd_link(p, args, rest):
    """biga link and biga unlink: dep in or out of targets' DEPS, both asked for
    when not given."""
    add = args.command == "link"
    targets = link_targets(p.root)
    deps, own = link_deps(p.root, targets)
    names = [*deps, *own]
    usage = "biga link <dependency> <target>...", "biga unlink <dependency> <target>..."
    if not names:
        die("no dependency to link: `biga add <org>/<repo>` declares one, `biga new <name> --lib` makes a library")
    if not targets:
        die("no target to link it to: `biga new <name>` makes one")

    if args.dep:
        dep = named(args.dep, names, "dependency")
    else:
        if not add:
            names = [n for n in names if any(t.linked(n) for t in targets.values())]
            if not names:
                die("no target uses a dependency")
        rows = dep_rows(names, own, targets)
        if not terminal():
            show_choices("Dependencies:", rows, *usage)
        dep = names[select("Which dependency?", rows)]
    itself = dep.split("::")[-1] if dep in own else None
    others = [t for t in targets.values() if t.name != itself]
    users = [t for t in others if t.linked(dep)]
    if not others:
        die(f"no other target to link {dep} to")

    if args.targets:
        changes = {}
        for asked in args.targets:
            t = targets[named(asked, [t.name for t in others], "target")]
            keyword = t.keyword(args.private) if add else ""
            if t.why:
                die(f"{t.name}: {t.why}, edit {t.where} by hand: {keyword or 'remove'} {dep}")
            if not add and not t.linked(dep):
                if t.variable:
                    die(f"{t.name}: its DEPS hold a variable, edit {t.where} by hand: remove {dep}")
                print(f"{t.name} doesn't use {dep}")
                continue
            changes[t] = keyword
        if not changes:
            return
    elif not terminal():
        rows = [row + ("  (uses it)" if t in users else "") for t, row in zip(others, target_rows(others))]
        show_choices(f"{dep} can be used by:", rows, *(u.replace("<dependency>", dep) for u in usage))
    elif add:
        changes = choose_links(dep, others, args.private)
    else:
        users = editable_of(users)
        if not users:
            die(f"no target to remove {dep} from")
        chosen = select(f"Who stops using {dep}?", target_rows(users), [])
        changes = {t: "" for i, t in enumerate(users) if i in chosen}
    removed = any(not keyword and t in users for t, keyword in changes.items())
    apply_links(p, dep, changes)
    if removed and dep in deps:
        unused(p, dep, menu=not args.targets)


def cmd_remove(p, args, rest):
    targets = link_targets(p.root)
    deps, own = link_deps(p.root, targets)
    if not deps:
        die("no dependency in cmake/biga/deps.cmake")
    if args.dep:
        mine = next((n for n in own if args.dep in (n, n.split("::")[-1])), None)
        if mine and args.dep not in [n for d in deps for n in (d, d.split("::")[-1])]:
            die(f"{mine} is a library of this project, not a dependency: `biga unlink {mine}` takes it out of a target")
        dep = named(args.dep, deps, "dependency")
    else:
        rows = dep_rows(deps, own, targets)
        if not terminal():
            show_choices("Dependencies:", rows, "biga remove <dependency>")
        dep = deps[select("Which dependency?", rows)]
    users = [t for t in targets.values() if t.linked(dep)]
    edits = link_edits(dep, {t: "" for t in users if not t.why})
    left = mentions(p.root, dep, edits)
    if left:
        die(f"{dep} is also used where biga doesn't edit, remove it there first: {', '.join(left)}")
    edits[p.root / "cmake/biga/deps.cmake"] = undeclared(p.root, dep)
    gone = next((d for d in imported_deps(read_text(p.root / "cmake/biga/deps.cmake")) if dep in d.names), None)
    names = ", ".join(t.name for t in users)
    question = (f"{dep} is used by {names}. Remove it from them and from cmake/biga/deps.cmake?" if users
                else f"Remove {dep} from cmake/biga/deps.cmake?")
    if terminal() and not yes(question, False):
        print("biga: nothing changed")
        return
    if apply_edits(p, edits):
        print(f"Removed {dep} from cmake/biga/deps.cmake" + (f" and from {names}: their code may still include it" if users else ""))
        if gone:
            drop_vendored(p, gone)


def choose_target(found, aliases, repo, asked, how="--target with one of", by_name=True):
    """The dep's target to import: the one asked for (--target), the one named
    as the repo, the only one, else a question. A misspelt --target: what
    differs only in case or -/_ is taken, a close one is asked about, as a
    wrong library would build and fail later. aliases: other names of the same
    targets, taken when asked for, left out of the question. by_name: whether
    one named as the repo needs no question."""
    def key(name):
        return name.lower().replace("-", "_")

    if asked:
        for same in (lambda t: asked == t, lambda t: asked == t.split("::")[-1], lambda t: key(asked) == key(t),
                     lambda t: key(asked) == key(t.split("::")[-1])):
            matches = [t for t in found if same(t)] or [t for t in aliases if same(t)]
            if len(matches) == 1:
                return matches[0]
            if matches:
                if not terminal():
                    die(f"{repo} has several libraries named {asked}: name one, with its ::\n" + "\n".join(f"  {t}" for t in matches))
                return matches[select(f"{repo} has several libraries named {asked}. Which one?", matches)]
        names = {n: t for t in reversed([*found, *aliases]) for n in (key(t.split("::")[-1]), key(t))}
        near = difflib.get_close_matches(key(asked), names, n=1, cutoff=0.75)
        if near and terminal() and yes(f"{repo} has no {asked}. Did you mean {names[near[0]]}?"):
            return names[near[0]]
        question = f"{repo} has no {asked}"
        if near and not terminal():
            question += f" (did you mean {names[near[0]]}?)"
    else:
        plain = key(repo)
        if by_name and f"{plain}::{plain}" in map(key, found):
            return next(t for t in found if key(t) == f"{plain}::{plain}")
        if len(found) == 1:
            return found[0]
        question = f"{repo} has several libraries"
    if not found:
        die(f"{question}: biga add --system {repo} --all lists what it has")
    if not terminal():
        die(f"{question}: {how}\n" + "\n".join(f"  {t}" for t in found))
    more = " (--all lists the rest)" if "--all" in how else ""
    return found[select(f"{question}. Which one?{more}", found)]


def probe_packages(p, specs, every, target=None):
    """What find_package gets for each spec, in the project's preset
    (importer.cmake, __biga_probe_system): [{key: [values]}], and the names of
    the packages it knows."""
    out = p.root / ".build/biga_add.txt"
    out.parent.mkdir(exist_ok=True)
    out.unlink(missing_ok=True)
    seed(p.root, p.loader, p.setting)
    try:
        run = quiet_configure(p, __BIGA_PROBE_SYSTEM=";".join(specs), __BIGA_PROBE_ALL="1" if every else "",
                              __BIGA_PROBE_TARGET=target or "",
                              __BIGA_PROBE_OUT=out.as_posix())
        if not out.is_file():
            die_configure(p, run, "the project doesn't configure as it is (above): nothing changed")
        rows = [line.partition(" ")[::2] for line in out.read_text(encoding="utf-8").splitlines()]
    finally:
        out.unlink(missing_ok=True)
    packages, known, any_case = [], [], set()
    for key, value in rows:
        if key == "package":
            packages.append({})
        elif key in ("known", "any_case"):
            known.append(value)
            if key == "any_case":
                any_case.add(value.lower())
            continue
        packages[-1].setdefault(key, []).append(value)
    # Windows and macOS find it in another case, which Linux wouldn't.
    for spec, info in zip(specs, packages):
        name = re.split("::|@", spec)[0]
        if name not in known and name.lower() not in any_case and any(name.lower() == k.lower() for k in known):
            info.pop("found", None)
            info.pop("other", None)
            info.pop("refused", None)
    return packages, sorted(set(known))


# Conan's, behind each library: CONAN_LIB::fmt_fmt_RELEASE, fmt_DEPS_TARGET.
GENERATED = re.compile(r"CONAN_LIB::|.*_DEPS_TARGET$")


def system_block(spec, info, known, asked, every):
    """(name, its component if named otherwise, the biga_find_dependency call, the
    package's other libraries if none was asked for)
    for a package asked for. every: choose among all it defines."""
    package, _, version = spec.partition("@")
    package, _, target = package.partition("::")
    if "found" not in info:
        if "other" in info:
            die(f"{package} {version} or newer isn't installed: there is {info['other'][0]}")
        if "refused" in info:
            where, _, why = info["refused"][0].partition(": ")
            die(f"{package} is installed ({where}), but can't be used so" + (f": {why}" if why else
                f". If it needs a component, name it: biga add --system {package}::<component>"))
        same = [k for k in known if k.lower() == package.lower() and k != package]
        near = same or difflib.get_close_matches(package.lower(), [k.lower() for k in known], n=1, cutoff=0.75)
        near = next((k for k in known if near and k.lower() == near[0].lower() and k != package), "")
        part = f" with {target}" if target and package in known else ""
        die(f"CMake finds no package {package}{part}" + (f": did you mean {near}?" if near else
            ": is it installed, with its development files? From vcpkg or Conan, the preset needs their toolchain file "
            '(biga self docs dependencies, "vcpkg and Conan"). If it comes without a CMake package, biga finds it by its '
            f"file and its header, in cmake/biga/deps.cmake: {library_block(package, target)}"))
    # What to ask about: every library of its own, those named as it first. Only with
    # --all, or by name: a package generator's own pieces and, if it has others, what
    # the packages it uses define. Shown last, and no reason to ask: those with nothing
    # in them here, and ssh beside ssh::ssh, mostly another name of it.
    targets = info.get("target", [])
    pieces = {t for t in targets if GENERATED.match(t)}
    aside = pieces | set(info.get("empty", []))
    # Boost's Boost::thread, of its package boost_thread, is its own.
    used = {t for t in info.get("used", []) if t.split("::")[0] != package}
    mine = [t for t in targets if t not in used | pieces]
    likely = [t for t in mine if t not in aside] or mine or [t for t in targets if t not in aside] or targets
    own = [t for t in likely if package.lower() in t.lower().split("::")]
    named_ = own + [t for t in likely if t not in own]
    same = {t.lower().split("::")[-1] for t in named_ if "::" in t}
    last = [t for t in named_ if "::" not in t and t.lower() in same]
    named_ = [t for t in named_ if t not in last]
    last += [t for t in targets if t not in named_ + last and t not in pieces | used]
    # openssl::openssl beside OpenSSL::SSL, in the package OpenSSL: Conan's name
    # for all of it, which others' don't have. Its own first, and asked.
    exact = [t for t in named_ if t.split("::")[0] == package]
    by_name = not exact or any(t.lower() == f"{package}::{package}".lower() for t in exact)
    named_ = exact + [t for t in named_ if t not in exact]
    # Components it has (Qt6::Widgets), not what the bare package defines, unless
    # that is a library named as it (Boost::boost). Not if it gives them all without
    # being asked for: another package beside it, named alike.
    if "part" in info and all(t in info.get("plain", []) for t in info["part"]):
        del info["part"]
    if "part" in info and (target or not any(t.lower() == f"{package}::{package}".lower() for t in named_)):
        named_ = info["part"] + [t for t in named_ if target and t not in info["part"]]
    if not named_:
        if target and targets:
            die(f"{package} is there, without {package}::{target}. If a component of another name brings it, by hand: "
                f"biga_find_dependency({package}::{target} COMPONENTS <component>) in cmake/biga/deps.cmake")
        die(f"{package} is there, but CMake lists no library of it without its name: biga add --system {package}::<library>, "
            "as Qt6::Widgets. If it only sets variables, by its file and its header, in cmake/biga/deps.cmake: "
            + library_block(package, ""))
    # The rest it defines, and the component each is in: Qt6::GuiPrivate, in Gui.
    within = dict(line.split(" ") for line in info.get("in", []))
    if "part" in info:
        last = []
    rest = [t for t in dict.fromkeys([*within, *targets]) if t not in named_ + last]
    offered = named_ + last + (rest if every else [])
    how = "name one, biga add --system " + ("<library>" if all(t.split("::")[0] == package for t in offered) else
                                          f"{package} --target <library>") + (", or see them all with --all" if rest and not every else "")
    if every:
        named_, last, rest = named_ + last + sorted(rest, key=lambda t: (t in used, t in aside, t)), [], []
    if target:
        name = f"{package}::{target}"
        if name not in named_ + last + rest:
            # Not one of a package it uses, of that name: asked for as this one's.
            # Nor a flat one, if others with :: have it.
            mine_ = [t for t in named_ + last if t not in used], [t for t in rest if t not in used]
            spelt = [t for t in mine_[0] + mine_[1] if "::" in t and t.split("::")[-1].lower() == target.lower()]
            name = choose_target(spelt, [], package, target, how) if spelt else choose_target(*mine_, package, target, how)
    elif every and not asked:
        if not terminal():
            die(f"{package} defines these: {how}\n" + "\n".join(f"  {t}" for t in named_))
        name = named_[select(f"All that {package} defines. Which one?", named_)]
    elif not mine and not asked and "part" not in info:
        why = f"{package} has no library of its own" + (", these are of the packages it uses" if used else "")
        named_ += last
        if not terminal():
            die(f"{why}: {how}\n" + "\n".join(f"  {t}" for t in named_))
        name = named_[select(f"{why}. Which one?", named_)]
    else:
        name = choose_target(named_ + last if asked or len(named_) > 1 else named_, rest, package, asked, how, by_name)
    words = [name]
    if name.split("::")[0] != package:
        words += ["PACKAGE", package]
    if version:
        words += ["VERSION", version]
    component = ""
    if name not in info.get("plain", []) and "::" in name and name.split("::")[0] == package:
        component = name.split("::")[1] if name in info.get("part", []) else within.get(name, name.split("::")[1])
        words += ["COMPONENTS", component]
    # Taken without a question: what else there was.
    others = []
    if mine and not (target or asked or every or "part" in info) and (
            len(named_) == 1 or by_name and name.lower().replace("-", "_") == f"{package}::{package}".lower().replace("-", "_")):
        others = [t for t in mine if t != name]
        if not others:
            others = [f"{t} (of a package it uses)" for t in targets if t in used]
            others = others[:6] + (["..."] if len(others) > 6 else [])
    return name, component, f"biga_find_dependency({' '.join(words)})\n", others


def bare(name):
    """botan-2, lua5.4, libusb-1.0, Botan: the library's name, to compare."""
    name = re.sub(r"([-_.]\d[\d.]*|\d+(\.\d+)+)$", "", name.lower())
    return (name.removeprefix("lib") or name).replace("_", "-")


def library_block(package, target, library="<its file's name, without lib and extension>",
                  header="<what your #include says>", include_dir=""):
    """biga_find_dependency's call for a library without a CMake package."""
    ns = re.sub(r"([-_.]\d[\d.]*|\d+(\.\d+)+)$", "", package) or package
    return (f"biga_find_dependency({ns}::{target or ns} LIBRARY {library} HEADER {header}"
            + (f" INCLUDE_DIR {include_dir}" if include_dir else "") + ")")


def project_includes(root):
    """What the project's code includes: {path: times}."""
    found = Counter()
    for top in CODE_DIRS:
        for file in (root / top).rglob("*"):
            if file.suffix.lower() in (".h", ".hh", ".hpp", ".hxx", ".inl", ".c", ".cc", ".cpp", ".cxx", ".cppm", ".ixx", ".m", ".mm") and file.is_file():
                found.update(re.findall(r'^\s*#\s*include\s*[<"]([^>"]+)[>"]', read_text(file), re.M))
    return found


def pkg_config_library(p, package):
    """(file's name, header, INCLUDE_DIR, version) of a library this machine's
    pkg-config knows, or None: here only, to write a line that doesn't use it."""
    tool = shutil.which("pkg-config") or shutil.which("pkgconf")
    if not tool:
        return None

    def ask(*args):
        run = subprocess.run([tool, *args], capture_output=True, text=True,
                             env={**os.environ, "PKG_CONFIG_ALLOW_SYSTEM_CFLAGS": "1"})
        return run.stdout.strip() if run.returncode == 0 else ""

    names = [line.split()[0] for line in ask("--list-all").splitlines() if line.strip()]
    same = [n for n in names if n.lower() == package.lower()] or [n for n in names if bare(n) == bare(package)]
    # lua5.4 and lua-5.4: one library.
    flags = {}
    for name in sorted(same, reverse=True):
        flags.setdefault((ask("--libs", name), ask("--cflags", name)), name)
    if len(flags) > 1:
        same = sorted(flags.values())
        if not terminal():
            die(f"{package} is several here: name one, biga add --system <library>\n" + "\n".join(f"  {n}" for n in same))
        chosen = same[select(f"{package} is several here. Which one?", same)]
        flags = {k: n for k, n in flags.items() if n == chosen}
    if not flags:
        return None
    (libs, cflags), name = next(iter(flags.items()))
    files = [w[2:] for w in shlex.split(libs) if w.startswith("-l")]
    # One file and one dir of headers is all that LIBRARY and HEADER say.
    if len(files) != 1 or any(w.startswith("-D") for w in shlex.split(cflags)):
        return None
    dirs = [Path(w[2:]) for w in shlex.split(cflags) if w.startswith("-I")] or [Path(ask("--variable=includedir", name) or "/usr/include")]
    used = project_includes(p.root)
    known = {bare(name), bare(files[0]), bare(package)}

    def named(header):
        return any(k in header.lower() for k in known)

    for folder in dirs:
        # Relative to include/, or to its dir for one processor (x86_64-linux-gnu).
        parts = folder.parts[len(folder.parts) - folder.parts[::-1].index("include"):] if "include" in folder.parts else None
        if parts is None:
            continue
        inside = "/".join(parts[1:] if parts and re.fullmatch(r"[\w.]+-linux-\w+", parts[0]) else parts)
        # Another library's header may be in include/ itself.
        headers = [h for h in used if not h.startswith((".", "/")) and (folder / h).is_file() and (inside or named(h))]
        headers = sorted(headers, key=lambda h: (not named(h), -used[h], h))
        if not headers and folder.is_dir():
            there = sorted(f.name for f in folder.iterdir() if f.suffix in (".h", ".hpp", ".hh"))
            headers = [h for h in there if bare(Path(h).stem) in known] or (there if inside else [])
        if headers:
            return files[0], headers[0], inside, ask("--modversion", name)
    return None


def system_library(p, spec, info, known):
    """For a library without a CMake package, or whose find module makes no target:
    (its target, the call, its version), or None to say what system_block does."""
    package, _, version = spec.partition("@")
    package, _, target = package.partition("::")
    if version or "other" in info or "refused" in info or "found" in info and any(k in info for k in ("target", "part")):
        return None
    if "found" not in info and any(k.lower() == package.lower() and k != package for k in known):
        return None
    found = pkg_config_library(p, package)
    if not found:
        near = "found" not in info and difflib.get_close_matches(package.lower(), [k.lower() for k in known if k != package], n=1, cutoff=0.75)
        if near or not terminal():
            return None
        print(f"{package} has no CMake package here, nor does pkg-config know it. If it is installed, biga finds it by its "
              "header and its file.")
        header = input("  its header, as in your #include (empty: stop): ").strip().strip('<>"')
        library = header and input("  its file's name, without lib and extension (usb-1.0, for libusb-1.0.so): ").strip()
        if not library:
            return None
        found = library, header, "", ""
    library, header, include_dir, version = found
    block = library_block(package, target, library, header, include_dir)
    print(f"biga: {package} has no CMake target: found by its file, {library}, and its header, "
          + "/".join(x for x in (include_dir, header) if x))
    return block[len("biga_find_dependency("):].split(" ")[0], block + "\n", version


def add_system(p, args):
    if args.include_dir or args.keep:
        die(f"{'--keep' if args.keep else '--include-dir'} is for a repository, not for --system")
    if args.target and len(args.repo) > 1:
        die("--target takes one package")
    for spec in args.repo:
        if not re.fullmatch(r"[\w.+-]+(::[\w.+-]+)*(@\d+(\.\d+){0,3})?", spec):
            die(f"--system takes a CMake package, <package>[::<library>][@<minimum version>]: OpenSSL::SSL, Qt6::Widgets@6.5; got '{spec}'")
    deps = p.root / "cmake/biga/deps.cmake"
    text = read_text(deps) if deps.is_file() else ""
    declared, used = {}, {}  # targets, and packages, to their line
    for call in cmake_calls(text):
        if declares(call):
            line = text.count("\n", 0, call[2]) + 1
            for name in declares(call):
                declared.setdefault(name.lower(), line)
            words = [unquoted(a) for a in call[1]]
            if call[0] == "biga_find_dependency":
                used[words[words.index("PACKAGE") + 1] if "PACKAGE" in words[:-1] else words[0].split("::")[0]] = line

    def new(name):
        if name.lower() in declared:
            die(f"{name} is already in cmake/biga/deps.cmake:{declared[name.lower()]}")

    for spec in args.repo:
        new(spec.partition("@")[0])
    print(f"biga: looking for {', '.join(args.repo)}", flush=True)
    packages, known = probe_packages(p, args.repo, args.all, args.target)
    added, more = {}, {}
    out = text + ("" if not text or text.endswith("\n") else "\n") + ("\n" if text else "")
    for spec, info in zip(args.repo, packages):
        package = spec.partition("@")[0]
        if package in used and "found" in info and not args.target and not args.all:
            left = [t for t in info.get("part", info.get("target", [])) if t.startswith(f"{package}::") and t.lower() not in declared]
            die(f"{package} is already in cmake/biga/deps.cmake:{used[package]}"
                + (f"; another of its libraries, by name: {', '.join(left)}" if left else ""))
        plain = None if args.target or args.all else system_library(p, spec, info, known)
        if plain:
            name, block, version = plain
            component, others, info = "", [], {"found": [version]}
        else:
            name, component, block, others = system_block(spec, info, known, args.target, args.all)
        new(name)
        if name not in added:
            inside = f", in component {component}" if component not in ("", name.split("::")[-1]) else ""
            added[name] = (info["found"][0], inside)
            out += block[:-2] + " DEV)\n" if args.dev else block
        if "part" in info and "::" not in package and not args.target and name not in info["part"]:
            more[name] = info["part"]
        elif others:
            more[name] = others
    names = list(added)
    there = deps.is_file()
    if not there:
        deps.parent.mkdir(exist_ok=True)
        deps.touch()
    try:
        run = try_edits(p, {deps: out})
        done = run.returncode == 0
    except BaseException:
        done = False
        raise
    finally:
        if not there and not done:
            deps.unlink()
    if not done:
        error = configure_error(run)
        was = quiet_configure(p)
        if was.returncode:
            die_configure(p, was, "the project doesn't configure as it is (above): nothing changed")
        print(error, flush=True)  # before die's, on stderr
        die(f"can't use {', '.join(names)} (above); cmake/biga/deps.cmake is as it was")
    for name, (version, inside) in added.items():
        version = (f" {version}" if version else "") + inside
        print(f"Added {name} to cmake/biga/deps.cmake (found{version})")
        others = [t for t in more.get(name, []) if t != name]
        if others:
            print(f"  its other libraries: {', '.join(others)}")
    # The build won't configure again, so they'd go unseen.
    for line in run.stdout.splitlines():
        if "biga: maybe: " in line and any(f"biga: maybe: {name} " in line for name in names):
            print(line)
    print("Not fetched: everyone who builds the project needs it installed, your CI too")
    offer_links(p, names, args.dev)


def offer_links(p, names, dev=False):
    for name in names:
        targets = {n: t for n, t in link_targets(p.root).items()
                   if not dev or not t.file.is_relative_to(p.root / "targets")}
        changes = choose_links(name, list(targets.values())) if targets and terminal() else {}
        if changes:
            apply_links(p, name, changes)
        else:
            print(f"To use it: biga link {name} <target>, or DEPS {name} in the target's CMakeLists.txt")


@undone_if_killed()
def cmd_add(p, args, rest):
    if args.system:
        try:
            add_system(p, args)
        except EOFError:
            die("no answer; cmake/biga/deps.cmake is as it was")
        return
    if args.all:
        die("--all is for --system")
    guessed, options, subdir = False, "", ""
    if len(args.repo) > 1:
        die("biga add takes one repository at a time")
    keyword, value, url, version = dep_source(args.repo[0])
    repo = re.split(r"[/:]", value.removesuffix(".git"))[-1]
    deps = p.root / "cmake/biga/deps.cmake"
    lock = p.root / "cmake/biga/deps.lock"
    before = {f: f.read_bytes() if f.is_file() else None for f in (deps, lock)}
    text = (before[deps] or b"").decode("utf-8", "surrogateescape")
    declared = re.sub(r"#\[(=*)\[.*?\]\1\]|#[^\n]*", "", text, flags=re.S)
    m = re.search(rf"\b(?:{keyword}\s+\"?{re.escape(value.removesuffix('.git'))}|REPOSITORY\s+\"?{re.escape(url.removesuffix('.git'))})"
                  r"(?:\.git)?\"?[\s)]", declared, re.I)
    if m:
        die(f"{value} is already in cmake/biga/deps.cmake: `biga update` changes its version; or import another "
            'of its targets by hand (biga self docs dependencies, "Naming a dependency")')
    tag = dep_tag(url, repo, version, p.setting("BIGA_DEPS_MIRROR"))
    print(f"biga: {value} {tag}: fetching and configuring", flush=True)

    def write(name, include_dir=None, unfinished=False):
        rows = [(keyword, value), ("TAG", tag)] + ([("SOURCE_SUBDIR", subdir)] if subdir else []) \
            + ([("INCLUDE_DIR", include_dir)] if include_dir else []) \
            + ([("OPTIONS", options)] if options else [])
        width = max(len(k) for k, _ in rows)
        block = (f"biga_import_dependency({name}\n" + "".join(f"  {k:{width}}  {v}\n" for k, v in rows)
                 + ("  DEV\n" if args.dev else "") + ")\n")
        if unfinished:
            more = f"  # {'OPTIONS':{width}}  <NAME>=<value>\n)\n" if not options else ")\n"
            block = ("# TODO: it doesn't configure yet, `biga config` says why"
                     + (f". {name} is a guess: the name of its CMake target" if guessed else "") + ".\n"
                     + block[:-2] + more)
        # As it is now: it may have been edited, or added to, since biga began.
        now = deps.read_bytes() if deps.is_file() else None
        if before[deps] != now:
            before[deps] = now
        text = (now or b"").decode("utf-8", "surrogateescape")
        added = ("" if not text or text.endswith("\n") else "\n") + ("\n" if text else "") + block
        if "\r\n" in text:
            added = added.replace("\n", "\r\n")
        written[deps] = (text + added).encode("utf-8", "surrogateescape")
        block_of[deps] = added.encode("utf-8")
        deps.write_bytes(written[deps])

    written, block_of = {}, {}

    def restore():
        """Without what biga wrote; what others did meanwhile stays."""
        now = deps.read_bytes() if deps.is_file() else None
        if deps not in written:
            if now == before[deps]:
                put_back({lock: before[lock]}, {})
            return
        if now is not None and now != written[deps]:
            deps.write_bytes(now.replace(block_of[deps], b"", 1))
            written.clear()
            return
        put_back(before, written)
        written.clear()

    def keep(name, include_dir, run, what):
        """After run failed: its block left there to finish by hand, if told so."""
        print(configure_error(run) + export_hint(p, run), flush=True)  # before die's, on stderr
        if not (args.keep or (terminal() and yes(f"{what} (above). Leave it in cmake/biga/deps.cmake for you to finish?", False))):
            die(f"{what} (above); cmake/biga/deps.cmake is as it was"
                + ("" if terminal() else "; --keep leaves it there, for you to finish"))
        write(name, include_dir, True)
        text = read_text(deps)
        line = next(text.count("\n", 0, c[2]) + 1 for c in cmake_calls(text) if name in declares(c))
        print(f"Left {name} {tag} in cmake/biga/deps.cmake:{line}. The project doesn't configure until it does: "
              f"edit it, then `biga config`; or `biga remove {name}`")

    seed(p.root, p.loader, p.setting)
    fetched_before = {*(p.root / ".deps").glob("*")}
    probe = p.root / ".build/biga_add.txt"
    probe.parent.mkdir(exist_ok=True)
    probe.unlink(missing_ok=True)
    done = False
    try:
        # First, what the dep defines (importer.cmake, __biga_probe_dep), with
        # deps.cmake untouched: an import takes a name that is only near one
        # of the dep's targets, so a misspelt one would pass.
        def look(options, subdir=""):
            probe.unlink(missing_ok=True)
            run = quiet_configure(p, __BIGA_PROBE_DEP=f"{keyword};{value};{tag}", __BIGA_PROBE_OPTIONS=options,
                                  __BIGA_PROBE_SUBDIR=subdir, __BIGA_PROBE_OUT=probe.as_posix())
            return run, probe.is_file() and probe.read_text(encoding="utf-8").splitlines()

        run, lines = look("")
        subdirs = [line.partition(" ")[2] for line in lines or [] if line.startswith("subdir ")]
        if len(subdirs) == 1:
            print(f"biga: its CMakeLists.txt is in {subdirs[0]}/", flush=True)
            again = look("", subdirs[0])
            if again[1]:
                (run, lines), subdir = again, subdirs[0]
        elif subdirs:
            print(f"biga: it has a CMakeLists.txt in each of {', '.join(subdirs)}: to use one, SOURCE_SUBDIR <dir> in its import")
        options = wanted_standard(p, run) if lines and "fetched" in lines else ""
        if options:
            print(f"biga: it stops at its C++ standard, the compiler's default: trying OPTIONS {options}", flush=True)
            again = look(options, subdir)
            # Or past that, at something else.
            if again[1] and ("fetched" not in again[1] or not wanted_standard(p, again[0])):
                run, lines = again
            else:
                options = ""
        if lines is False:
            die_configure(p, run, f"can't fetch {value}, or the project doesn't configure as it is (above); "
                          "cmake/biga/deps.cmake is as it was")
        rows = [line.partition(" ")[::2] for line in lines]
        if ("fetched", "") in rows:
            guesses = [v for k, v in rows if k == "guess"]
            named_ = args.target if args.target and "::" in args.target else ""
            guessed = not named_
            plain = args.target or repo
            name = named_ or next((g for n in (plain, f"lib{plain}") for g in guesses
                                    if g.split("::")[1].lower() == n.lower()), "") \
                or next(iter(guesses), f"{repo}::{plain}")
            keep(name, args.include_dir, run, f"{value} is fetched, but doesn't configure"
                 + ("" if missing_packages(run) else "; it may need CMake options, its OPTIONS"))
            done = True
            return
        found = [v for k, v in rows if k == "target"]
        include_dir = args.include_dir
        if found:
            name = choose_target(found, [v for k, v in rows if k == "alias"], repo, args.target)
        else:
            # No CMake, or no library in it: its headers.
            name = args.target if args.target and "::" in args.target else f"{repo}::{repo}"
            include_dir = include_dir or next((v for k, v in rows if k == "headers"), None)
        write(name, include_dir)
        run = quiet_configure(p)
        if run.returncode:
            hint = "; INCLUDE_DIR is --include-dir <dir>" if "infer INCLUDE_DIR" in " ".join(run.stdout.split()) else ""
            # Not the dep's fault if the project didn't configure before it either.
            restore()
            was = quiet_configure(p)
            if was.returncode:
                die_configure(p, was, "the project doesn't configure as it is (above): nothing changed")
            keep(name, include_dir, run, f"can't import {name}{hint}")
            done = True
            return
        done = True
    except EOFError:
        die("no answer; cmake/biga/deps.cmake is as it was")
    finally:
        probe.unlink(missing_ok=True)
        if not done:
            restore()
    # Fetched there to look at it; its build has its own sources (BIGA_DEPS_CACHE).
    # Not in a dir shared with other projects: what's new there may be theirs.
    own = p.root / ".deps"
    if (Path(p.configured("BIGA_DEPS_DIR") or "/") == own and not own.is_symlink()
            and f"Cached -> {name} " in " ".join(run.stdout.split())):
        new = {*own.glob("*")} - fetched_before
        for stamp in [f for f in new if f.suffix == ".stamp"]:
            # Its own only: a fresh clone's CACHE OFF imports were fetched now too.
            if read_text(stamp).lower().startswith(url.removesuffix(".git").lower()):
                for path in new & {own / f"{stamp.stem}{end}" for end in ("-src", "-build", "-subbuild")}:
                    remove_tree(path)
                stamp.unlink()
                stamp.with_suffix(".own").unlink(missing_ok=True)
    others = [t for t in found if t != name]
    if others and not args.target and name.lower().replace("-", "_") == f"{repo}::{repo}".lower().replace("-", "_"):
        print(f"biga: the repo has others too, --target takes one: {', '.join(others)}")
    headers = "" if found else f" (headers only, from {include_dir or 'the repo'})"
    broken = re.search(r"^[^\n]*doesn't\s+build\s+apart\s+from\s+the\s+project.*", run.stdout, re.S | re.M)
    if broken:
        print("\n".join(broken[0].splitlines()[:30]), flush=True)
        print(f"biga: {name} doesn't build (above); it may need CMake options, its OPTIONS")
    print(f"Added {name} {tag} to cmake/biga/deps.cmake{headers}" + (f", with OPTIONS {options}" if options else ""))
    sync_vendor(p)
    offer_links(p, [name], args.dev)


class Imported:
    """A git repo cmake/biga/deps.cmake imports: the names imported from it (one per
    library), its URL and TAG; `why` biga can't change that TAG, if so."""
    def __init__(self, names, url, tag, line):
        self.names, self.url, self.tag, self.line, self.why = names, url, tag, line, ""
        self.new = ""  # the TAG to move to; the same one for a branch with new commits
        self.commit = ""  # that branch's
        self.note = ""

    @property
    def name(self):
        return ", ".join(self.names)

    @property
    def repo(self):
        return re.split(r"[/:]", self.url.removesuffix(".git"))[-1]


def import_args(call):
    """(names, url, TAG's arg) of a biga_import_dependency call; TAG's: the
    token and where it is, or None."""
    words = [a[0].strip('"') for a in call[1]]
    after = dict(zip(words, words[1:]))
    url = after.get("REPOSITORY", "")
    for host, keyword in HOSTS.values():
        if keyword in after:
            url = f"https://{host}/{after[keyword]}.git"
    at = words.index("TAG") + 1 if "TAG" in words else len(words)
    return declares(call), url, call[1][at] if at < len(words) else None


def same_repo(a, b):
    return a.removesuffix(".git").lower() == b.removesuffix(".git").lower()


def imported_deps(text):
    out = {}
    for call in cmake_calls(text):
        if call[0] != "biga_import_dependency" or not call[1]:
            continue
        names, url, tag = import_args(call)
        # The same repo again, for another of its libraries: one checkout, and the
        # TAG may be left out.
        key = url.removesuffix(".git").lower()
        dep = out.get(key)
        if not url or not (tag or dep):
            continue
        if dep:
            dep.names += names
        else:
            dep = out[key] = Imported(names, url, tag[0].strip('"'), text.count("\n", 0, call[2]) + 1)
        if "$" in "".join(names) + url + (tag[0] if tag else ""):
            dep.why = "its TAG or URL comes from a variable"
        elif call[4]:
            dep.why = "it's in an if(), a loop or a function"
    return list(out.values())


def may_break(old, new, repo):
    """Another major, or minor in 0.x, or unknown."""
    a, b = tag_version(old, repo), tag_version(new, repo)
    return not a or not b or a[0] != b[0] or (a[0] == 0 and a[:2] != b[:2])


def lock_line(lock, dep):
    """dep's line in cmake/biga/deps.lock, split (name, URL@TAG, commit), or None."""
    for line in lock.splitlines():
        # The URL may have a space.
        words = [line.partition(" ")[0], *line.partition(" ")[2].rpartition(" ")[::2]]
        if all(words) and not line.startswith("#") and words[1].endswith(f"@{dep.tag}") and same_repo(words[1][:-len(dep.tag) - 1], dep.url):
            return words
    return None


def find_update(dep, refs, lock):
    """Sets dep.new to the latest release, or to its own branch if that has
    new commits; else dep.note says why not."""
    tags, heads = refs
    if dep.tag in heads and dep.tag not in tags:
        line = lock_line(lock, dep)
        if not line:
            dep.why = f"the commit of its branch, {dep.tag}, isn't in cmake/biga/deps.lock (`biga config` writes it)"
        elif line[2] != heads[dep.tag]:
            dep.new, dep.commit = dep.tag, heads[dep.tag]
            dep.note = f"{line[2][:9]} -> {dep.commit[:9]}, may break"
        return
    current = tag_version(dep.tag, dep.repo)
    if re.fullmatch(r"[0-9a-f]{7,40}", dep.tag) and dep.tag not in tags:
        dep.why = "its TAG is a commit"
    elif not current:
        dep.why = f"its TAG, {dep.tag}, isn't a release"
    else:
        latest = max(((v, t) for t in tags if (v := tag_version(t, dep.repo))), default=(current, dep.tag))
        if latest[0] > current:
            dep.new = latest[1]
            dep.note = "may break" if may_break(dep.tag, dep.new, dep.repo) else ""


def update_rows(deps):
    old = max(len(d.tag) for d in deps)
    new = max(len(d.new) for d in deps)
    width = max(len(d.name) for d in deps)
    return [f"{d.name:{width}}  {d.tag:{old}} -> {d.new:{new}}  {d.note}".rstrip() for d in deps]


def retagged(text, dep):
    """deps.cmake with dep.new as the TAG of each import of that repo."""
    calls = [c for c in cmake_calls(text) if c[0] == "biga_import_dependency" and c[1] and same_repo(import_args(c)[1], dep.url)]
    for call in reversed(calls):
        tag = import_args(call)[2]
        if tag:
            word = f'"{dep.new}"' if tag[0].startswith('"') else dep.new
            text = text[:tag[1]] + word + text[tag[2]:]
    return text


def cmd_update(p, args, rest):
    file, lock_file = p.root / "cmake/biga/deps.cmake", p.root / "cmake/biga/deps.lock"
    text = read_text(file) if file.is_file() else ""
    deps = imported_deps(text)
    lock = read_text(lock_file) if lock_file.is_file() else ""
    if not deps:
        die("no fetched dependency in cmake/biga/deps.cmake: `biga add <org>/<repo>` declares one")
    mirrors = p.setting("BIGA_DEPS_MIRROR")

    if args.deps:
        chosen = []
        for asked in args.deps:
            asked, _, version = asked.partition("@")
            fetched = [n for d in deps for n in d.names]
            for other in (n for call in cmake_calls(text) for n in declares(call)):
                if other not in fetched and asked.lower() in (other.lower(), other.split("::")[-1].lower()):
                    die(f"{other} isn't fetched by biga (the system's, or prebuilt): update it where it comes from")
            name = named(asked, fetched, "dependency")
            dep = next(d for d in deps if name in d.names)
            if dep.why:
                die(f"{name}: {dep.why}, change it by hand: cmake/biga/deps.cmake:{dep.line}")
            if version and version != dep.tag:
                dep.new = dep_tag(dep.url, dep.repo, version, mirrors)
                dep.new = "" if dep.new == dep.tag else dep.new
            else:
                try:
                    find_update(dep, remote_refs(dep.url, mirrors), lock)
                except Unreadable as e:
                    die(str(e))
                if dep.why and not version:
                    die(f"{name}: {dep.why}. Give the version: biga update {asked}@<version>")
            if not dep.new:
                print(f"{name}: already at {dep.tag}")
            elif dep not in chosen:
                chosen.append(dep)
    else:
        from concurrent.futures import ThreadPoolExecutor
        unread = []

        def look(dep):
            try:
                if not dep.why:
                    find_update(dep, remote_refs(dep.url, mirrors), lock)
            except Unreadable as e:
                dep.why = str(e).splitlines()[0]
                unread.append(dep)
        with ThreadPoolExecutor(8) as pool:
            list(pool.map(look, deps))
        for dep in deps:
            if dep.why:
                print(f"biga: {dep.name} isn't listed, {dep.why} (cmake/biga/deps.cmake:{dep.line})")
        newer = [d for d in deps if d.new]
        current = sum(not d.new and not d.why for d in deps)
        if current:
            print(f"biga: {current} up to date")
        if not newer:
            if unread and not terminal():  # a CI that looks for updates: it didn't
                sys.exit(1)
            return
        if not terminal():
            show_choices("There are updates:", update_rows(newer), "biga update <dependency>[@<version>]...")
        safe = [i for i, d in enumerate(newer) if not d.note]
        picked = select("Which ones to update?", update_rows(newer), safe)
        chosen = [d for i, d in enumerate(newer) if i in picked]
    if not chosen:
        return

    # One at a time: one that fails goes back, the others stay.
    seed(p.root, p.loader, p.setting)
    print("biga: fetching, and checking that the project configures", flush=True)
    failed = []
    for dep in chosen:
        what = f"{dep.name}: {dep.tag} -> {dep.new}" if dep.new != dep.tag else f"{dep.name}: {dep.tag} {dep.note}"
        edits = {file: retagged(read_text(file), dep)}
        if dep.commit:
            # Not just its line dropped: biga takes the sources in .deps/ then.
            text = read_text(lock_file)
            line = lock_line(text, dep)
            edits[lock_file] = text.replace(" ".join(line), " ".join([*line[:2], dep.commit]))
        run = try_edits(p, edits)
        if not run.returncode:
            print(what, flush=True)
            continue
        error = configure_error(run) + export_hint(p, run)
        if not failed:
            # Not the update's fault if it didn't configure before it either.
            was = quiet_configure(p)
            if was.returncode:
                die_configure(p, was, "the project doesn't configure as it is (above): nothing more is updated")
        failed.append(dep)
        print(error + f"\n{what}: doesn't configure (above), left at {dep.tag}", flush=True)
    if len(failed) < len(chosen):
        sync_vendor(p)
        print("The project configures; `biga build` and `biga test` tell if the code needs changes")
    if failed:
        sys.exit(1)


def build_root(directory, roots):
    """The CMake build dir holding `directory` (nearest CMakeCache.txt up), if it isn't
    also a source dir (in-source builds); None otherwise. Memoized in roots."""
    if directory not in roots:
        found = next((d for d in (directory, *directory.parents) if (d / "CMakeCache.txt").is_file()), None)
        roots[directory] = found if found and not (found / "CMakeLists.txt").is_file() else None
    return roots[directory]


def unity(path):
    """The sources a unity build's file includes (CMake's own, or a project's that does the
    same); none if it's any other file."""
    try:
        text = path.read_text(encoding="utf-8", errors="replace")
    except OSError:
        return []
    lines = re.sub(r"/\*.*?\*/|//[^\n]*", "", text, flags=re.S).split("\n")
    included = [re.match(r'\s*#\s*include\s*"([^"]+\.(?:c|cc|cpp|cxx|m|mm))"\s*$', line) for line in lines]
    if not any(included) or any(line.strip() and not line.lstrip().startswith("#") for line in lines):
        return []
    return [(path.parent / found[1]).resolve() for found in included if found]


def sources(db, skip, standards=False):
    """A compile_commands.json's own sources, each with the definitions it's compiled with:
    flags (flags_of); generated ones (moc, CMakeFiles) and skip's tree left out; skip None: everything in its
    build dir (Qt's qrc_*.cpp, .rcc/). standards: one with no -std has its compiler's."""
    try:
        entries = json.loads(Path(db).read_text(encoding="utf-8"))
    except (OSError, ValueError) as e:
        die(f"can't read {db}: {e}")
    found = {}
    roots = {}
    for entry in entries:
        directory = Path(entry["directory"]).resolve()
        path = (directory / entry["file"]).resolve()
        built = build_root(directory, roots)
        united = unity(path) if built and path.is_relative_to(built) else []
        flags = flags_of(entry)
        if standards and not any(re.match("[-/]std[=:]", flag) for flag in flags):
            flags |= {default_standard(compiler_of(entry), path.suffix == ".c")} - {""}
        if united:
            for source in united:
                if not source.is_relative_to(skip or built):
                    found.setdefault(source, set()).update(flags)
            continue
        if any(part == "CMakeFiles" or part.endswith("_autogen") for part in path.parts):
            continue
        if skip and path.is_relative_to(skip):
            continue
        root = None if skip else build_root(directory, roots)
        if root and path.is_relative_to(root):
            continue
        found.setdefault(path, set()).update(flags)
    return found


# What biga gives its targets itself: checks of the standard library, its libs' export macros.
BIGA_DEFINITIONS = re.compile(r"_FORTIFY_SOURCE|_GLIBCXX_(ASSERTIONS|DEBUG)|_LIBCPP_HARDENING_MODE|_MSVC_STL_HARDENING"
                              r"|_ANNOTATE_(STRING|VECTOR|OPTIONAL)|\w+_(EXPORTS|STATIC_DEFINE)")


# Flags that change what the code means, or what it runs on: -std=, and -m<option>, the
# processor's. Not biga's own (hardening.cmake), nor the oldest macOS or the linker's.
CODE_FLAG = re.compile(r"-std=.+|-m(?!branch-protection|llvm|linker|macos|iphoneos|ios|tvos|watchos)\S+")
CL_FLAG = re.compile(r"[-/](std|arch):\S+", re.I)


def words_of(entry):
    """A compile_commands.json entry's command."""
    if "arguments" in entry:
        return entry["arguments"]
    # Windows: a backslash is a path's, but before a quote.
    command = re.sub(r'\\(?!")', r"\\\\", entry["command"]) if os.name == "nt" else entry["command"]
    try:
        return shlex.split(command)
    except ValueError:
        return command.split()


def compiler_of(entry):
    """The words before its first option: the compiler, and a launcher (ccache)."""
    words = words_of(entry)
    return tuple(words[:next((i for i, word in enumerate(words) if word.startswith("-")), 0)])


# What __STDC_VERSION__ and __cplusplus say of each standard.
STANDARDS = {"199901": "99", "201112": "11", "201710": "17", "202000": "23", "202311": "23",
             "199711": "98", "201103": "11", "201402": "14", "201703": "17", "202002": "20", "202100": "23", "202302": "23"}


@functools.cache
def default_standard(compiler, c):
    """The -std= a GCC or Clang takes when none is given: CMake leaves it out if it is the one
    asked for. "" when it can't be known."""
    if not compiler:
        return ""
    try:
        done = subprocess.run([*compiler, "-dM", "-E", "-x", "c" if c else "c++", os.devnull],
                              stdin=subprocess.DEVNULL, capture_output=True, text=True, errors="replace", timeout=20)
    except (OSError, subprocess.SubprocessError):
        return ""
    macro = re.search(rf"#define {'__STDC_VERSION__' if c else '__cplusplus'} (\d+)L", done.stdout)
    if done.returncode or not macro or macro[1] not in STANDARDS:
        return ""
    dialect = "c" if "#define __STRICT_ANSI__" in done.stdout else "gnu"
    return f"-std={dialect}{'' if c else '++'}{STANDARDS[macro[1]]}"


def flags_of(entry):
    """How a compile_commands.json entry is compiled: its -D, as <NAME> or <NAME>=<value>,
    without biga's own, and its CODE_FLAG ones (the last -std, as the compiler)."""
    words = words_of(entry)
    cl = bool(re.search(r"(^|[/\\])(clang-)?cl(\.exe)?$", words[0] if words else "", re.I))
    flags, standard = ("-D", "/D") if cl else ("-D",), ""
    found = set()
    for word, after in zip(words, [*words[1:], ""]):
        if (CL_FLAG if cl else CODE_FLAG).fullmatch(word):
            if word[1:4] == "std":
                standard = word
            else:
                found.add(word)
        elif word.startswith(flags):
            name = word[2:] or after
            if not BIGA_DEFINITIONS.fullmatch(name.partition("=")[0]):
                found.add(name.removesuffix("=1"))
    return found | {standard} - {""}


def by_dir(listed, every):
    """listed (paths of every) as (path, 0), or (dir, n) for a dir whose n >= 2 sources
    are all listed (a dir the other build never compiled), never the whole build's."""
    def counts(files):
        n = Counter()
        for f in files:
            n.update(f.parents)
        return n
    in_all, in_listed = counts(every), counts(listed)
    out, done = [], set()
    for path in sorted(listed):
        if path in done:
            continue
        top = None
        for d in path.parents:
            if in_all[d] == len(every) or in_listed[d] != in_all[d]:
                break
            top = d
        if top and in_listed[top] > 1:
            done |= {f for f in listed if f.is_relative_to(top)}
            out.append((top, in_listed[top]))
        else:
            out.append((path, 0))
    return out


def exported(lib):
    """The symbols a shared lib exports: {demangled name: weak}."""
    if not lib.is_file():
        die(f"no {lib}")
    if lib.suffix.lower() == ".dll":
        tool = shutil.which("dumpbin") or die("no dumpbin in PATH: run this in a Visual Studio developer prompt")
        cmd = [tool, "/nologo", "/exports", lib]
        # ordinal, hint, RVA, name; of a C++ name, demangled after it.
        line_re = re.compile(r"^\s+\d+\s+[0-9A-F]+\s+(?:[0-9A-F]{8}\s+)?(\S+)(?: = .*)?$")
    else:
        tool = shutil.which("nm") or shutil.which("llvm-nm") or die("no nm or llvm-nm in PATH, which list a library's symbols")
        cmd = [tool, *(["-gU"] if sys.platform == "darwin" else ["-D", "--defined-only"]), "--demangle", lib]
        line_re = re.compile(r"^[0-9a-f]*\s+(\S)\s+(.+)$")
    done = subprocess.run([str(c) for c in cmd], capture_output=True, text=True, encoding="utf-8", errors="replace")
    if done.returncode:
        die(f"{lib}: {done.stderr.strip() or done.stdout.strip()}")
    symbols = {}
    for line in done.stdout.splitlines():
        found = line_re.match(line)
        if not found:
            continue
        if lib.suffix.lower() == ".dll":
            symbols[found[1]] = False
        elif found[1] not in "UA":
            # Without its version (name@@LIB_1).
            symbols[re.sub(r"@@?[^@ ]+$", "", found[2])] = found[1] in "WVwv"
    return symbols


def check_symbols(old, new):
    """What the old shared lib exports and the new one doesn't."""
    before, after = exported(old), exported(new)
    if not before:
        die(f"{old} exports nothing: is it a shared library?")
    lost = sorted(name for name in before if name not in after)
    # The standard library's templates: any program has its own.
    own = re.compile(r"^(?:[\w ]+ for )?(?:[\w:<>*& ,]+ )?(?:std|__gnu_cxx|__cxxabi\w*)::")
    ours = [name for name in lost if not (before[name] and own.match(name))]
    strong = [name for name in ours if not before[name]]
    weak = [name for name in ours if before[name]]
    print(f"biga: {len(before) - len(lost)} symbols of {old.name} in {new.name}, {f'{len(ours)} missing' if ours else 'nothing missing'}")
    if strong:
        print("No longer exported (who uses them doesn't link):")
        for name in strong:
            print(f"  {name}")
    if weak:
        print("Inline functions and templates no longer exported (fine if their code is in a header: "
              "its users have their own copy; not if it's an `extern template`):")
        for name in weak:
            print(f"  {name}")
    if ours:
        print("Mark them with the library's export macro, or see EXPORTS in `biga self docs targets`.")
        sys.exit(1)


def show_flags(p, files):
    """files: (source, its flags_of in the old build, in the new one). What differs, a
    target's dir at a time. It may be meant, so `migrate-check` doesn't fail for it."""
    dirs = {}
    # A -std or -m of them all, of the C or the C++ ones: once, not at each dir.
    for language, mine in (("C", [f for f in files if f[0].suffix == ".c"]), ("C++", [f for f in files if f[0].suffix != ".c"])):
        every = [set.intersection(*ways) if ways else set() for ways in ([w - n for _, w, n in mine], [n - w for _, w, n in mine])]
        lost, added = [sorted(f for f in names if f[0] in "-/") for names in every]
        if lost or added:
            print(f"Every {language} source: {' '.join(lost) or 'nothing'} in the old build, {' '.join(added) or 'nothing'} in the new one")
        for i, (path, was, now) in enumerate(files):
            if (path.suffix == ".c") == (language == "C"):
                files[i] = path, was - set(lost), now - set(added)
    for path, was, now in files:
        rel = path.relative_to(p.root).parts[:-1] if path.is_relative_to(p.root) else path.parts[:-1]
        count, lost, added = dirs.setdefault("/".join(rel[:2]) or ".", (Counter(), Counter(), Counter()))
        count["all"] += 1
        lost.update(was - now)
        added.update(now - was)
    rows = {d: v for d, v in sorted(dirs.items()) if v[1] or v[2]}
    if rows:
        print("Compiled with other definitions (-D), standard or processor options, by directory:")
    for d, (count, lost, added) in rows.items():
        print(f"  {d}/ ({count['all']} sources)")
        for title, names in (("only in the old build", lost), ("only in the new build", added)):
            if names:
                print(f"    {title}: " + ", ".join(name + ("" if n == count["all"] else f" (in {n})")
                                                   for name, n in sorted(names.items())))


def same_file(a, b):
    try:
        return a.read_bytes() == b.read_bytes()
    except OSError:  # the old one, moved: gone
        return False


def cmd_migrate_check(p, args, rest):
    """Two libs are check_symbols', before a project is looked for. Pairs each source of the new build with the old build's of the same name
    whose path ends the same way (longest common tail first): layouts move. Among
    several files of one name, the name alone pairs nothing: the same content does
    (an old build of another clone), else they are listed."""
    new_db = p.root / "compile_commands.json"
    if not new_db.is_file():
        die(f"no {new_db}: `biga build` writes it")
    old = sources(args.old, None, standards=True)
    new = sources(new_db, p.root / ".build", standards=True)
    # A file both compile (migrated in place) is in both lists, and pairs with itself.
    by_name = {}
    for side, paths in enumerate((old, new)):
        for path in paths:
            by_name.setdefault(path.name, ([], []))[side].append(path)

    def tail(a, b):
        n = 0
        while n < min(len(a.parts), len(b.parts)) and a.parts[-1 - n] == b.parts[-1 - n]:
            n += 1
        return n

    def shown(path):
        return (path.relative_to(p.root) if path.is_relative_to(p.root) else path).as_posix()

    pairs_of = []
    matched, extra, missing, ambiguous = 0, [], [], []
    for name, (olds, news) in sorted(by_name.items()):
        least = 2 if len(olds) > 1 or len(news) > 1 else 1
        pairs = sorted(((tail(o, n), o, n) for o in olds for n in news), key=lambda t: -t[0])
        left_old, left_new = set(olds), set(news)
        for length, o, n in pairs:
            if length >= least and o in left_old and n in left_new:
                left_old.discard(o)
                left_new.discard(n)
                matched += 1
                pairs_of.append((o, n))
        for o in sorted(left_old) if left_new else ():
            same = next((n for n in sorted(left_new) if same_file(o, n)), None)
            if same:
                left_old.discard(o)
                left_new.discard(same)
                matched += 1
                pairs_of.append((o, same))
        if left_old and left_new:
            ambiguous.append((name, sorted(left_new), sorted(left_old)))
            continue
        extra += [(n, len(olds)) for n in sorted(left_new)]
        missing += sorted(left_old)

    print(f"biga: {matched} sources in both builds")
    def listed(path, n, note=""):
        print(f"  {shown(path)}/ ({n} sources)" if n else f"  {shown(path)}{note}")

    if extra:
        print("Only in the new build:")
        # A dir with a possible stale copy is listed file by file.
        notes = {path: olds for path, olds in extra if olds}
        lines = by_dir({path for path, olds in extra if not olds}, new)
        for path, n in sorted(lines + [(path, 0) for path in notes]):
            note = f" (the old build has {notes[path]} of that name, each paired elsewhere: new, or a stale copy?)" if path in notes else ""
            listed(path, n, note)
    if missing:
        print("Only in the old build (not moved, or an EXCLUDE too many?):")
        for path, n in by_dir(set(missing), old):
            listed(path, n)
    if ambiguous:
        print("Only the name matches (moved, new or dropped: check by hand):")
        for name, news, olds in ambiguous:
            print(f"  {name}:")
            for path in news:
                print(f"    new: {shown(path)}")
            for path in olds:
                print(f"    old: {path.as_posix()}")
    show_flags(p, [(n, old[o], new[n]) for o, n in pairs_of])
    legacy = p.legacy()
    if legacy:
        print(f"Legacy, plain CMake (biga_add_legacy), {len(legacy)} targets not biga yet; convert in this order "
              "(those nothing else legacy links first):")
        for i, line in enumerate(legacy, 1):
            print(f"  {i}. {line}")
    if extra or missing or ambiguous:
        sys.exit(1)


def cmd_self_docs(args):
    """This biga's own docs: offline, and of the installed release."""
    # The README's quick start first, as `start`.
    topics = {"start": README} if README.is_file() else {}
    topics.update({doc.stem: doc for doc in sorted(DOCS.glob("*.md"))})
    if not args.topic:
        for name, doc in topics.items():
            title = next((line[2:] for line in doc.read_text(encoding="utf-8").splitlines() if line.startswith("# ")), "")
            if doc == README:
                title = "Quick start (the README)"
            print(f"  {name:<16}{title}")
        return
    if args.topic not in topics:
        close = difflib.get_close_matches(args.topic, topics, n=1)
        hint = f"did you mean `biga self docs {close[0]}`? " if close else ""
        die(f"no docs topic '{args.topic}': {hint}(biga self docs lists them)")
    sys.stdout.write(topics[args.topic].read_text(encoding="utf-8"))


def own_code(root):
    """C and C++ files under root, not in dirs that start with a dot (.git, .build)."""
    for where, dirs, files in os.walk(root):
        dirs[:] = [d for d in dirs if not d.startswith(".")]
        yield from (Path(where) / f for f in files
                    if f.lower().endswith((".c", ".cc", ".cpp", ".cxx", ".h", ".hh", ".hpp", ".hxx", ".ixx", ".cppm", ".m", ".mm")))


def cmd_init(args):
    dest = Path(args.name or ".").resolve()
    # Also the prefix of the project's lib targets (<name>_<lib>) and their
    # namespace (<name>::<lib>): a C identifier reads best there.
    given = args.project_name or dest.name
    name = given.replace("-", "_")
    if not re.fullmatch(r"[A-Za-z][A-Za-z0-9_]*", name):
        die(f"the project's name (--name, else its dir's; '-' made '_'): a letter, then letters, digits or '_'; got '{given}'")
    if dest.exists() and not dest.is_dir():
        die(f"{dest} is a file")
    for src in TEMPLATE.rglob("*"):
        out = dest / src.relative_to(TEMPLATE)
        if src.is_dir() and out.exists() and not out.is_dir():
            die(f"{out} is a file, where the template has a dir")
    if not args.force and dest.is_dir() and any(e.name != ".git" for e in dest.iterdir()):
        if not sys.stdin.isatty():
            die(f"{dest} isn't empty: --force to add the template's files, keeping the ones it has")
        adds, changes = init_plan(dest)
        print(f"biga: {dest} isn't empty. Its files are kept.")
        for title, paths in (("adds", adds), ("changes", changes)):
            if paths:
                print(f"  {title}: {', '.join(paths)}")
        answer = input("Continue? [y/N] ")
        if not answer.lower().startswith("y"):
            die("aborted")
    git_exe = git()

    # cmake/biga/internal/ is biga's: replaced, as `biga upgrade` does, never moved back.
    loader = dest / "cmake/biga/internal/biga.cmake"
    if loader.is_file():
        current = pinned(loader.read_text(encoding="utf-8", errors="replace"))
        if current and numbers(current) > numbers(VERSION):
            die(f"{dest}'s cmake/biga/internal/ is biga {current}, newer than this biga ({VERSION}): `biga self update` first")
    if loader.parent.is_dir():
        remove_tree(loader.parent)

    # A style of its own, maybe with no file for it: `biga fmt` would change every line.
    has_code = any(True for _ in own_code(dest)) and not (dest / ".clang-format").exists()
    # CI of its own, whatever its files are called.
    workflows = dest / ".github/workflows"
    has_ci = workflows.is_dir() and any(f.suffix in (".yml", ".yaml") and f.name != "ci.yml" for f in workflows.iterdir())

    # The dir's own files win: merging them (.gitignore, a CMakeLists.txt) is the user's call.
    kept = []
    dest.mkdir(parents=True, exist_ok=True)
    for src in sorted(TEMPLATE.rglob("*")):
        rel = src.relative_to(TEMPLATE)
        out = dest / rel
        if has_code and rel.as_posix() == ".clang-format":
            print("biga: no .clang-format added, as there's code already and `biga fmt` would reformat it all. "
                  f"To use biga's style, copy {src}")
        elif has_ci and rel.as_posix() == ".github/workflows/ci.yml" and not out.exists():
            print(f"biga: no .github/workflows/ci.yml added, as there are workflows already. To use biga's, copy {src}")
        elif src.is_dir():
            out.mkdir(parents=True, exist_ok=True)
        elif out.exists():
            kept.append(rel.as_posix())
        else:
            shutil.copy2(src, out)
    if "CMakeLists.txt" not in kept:
        # newline="": kept as shipped.
        with open(dest / "CMakeLists.txt", encoding="utf-8", newline="") as f:
            root = f.read()
        with open(dest / "CMakeLists.txt", "w", encoding="utf-8", newline="") as f:
            f.write(re.sub(r"project\(myproj( |\))", rf"project({name}\1", root))
    # Kept files biga needs a part of: that part added, the rest left as it is.
    if ".gitignore" in kept:
        merge_gitignore(dest / ".gitignore")
        kept.remove(".gitignore")
    if "CMakePresets.json" in kept and merge_presets(dest / "CMakePresets.json"):
        kept.remove("CMakePresets.json")
    own_root = "CMakeLists.txt" in kept and "biga_post_project(" not in (dest / "CMakeLists.txt").read_text(
        encoding="utf-8", errors="replace")
    if own_root:
        kept.remove("CMakeLists.txt")
    if kept:
        print(f"biga: kept the dir's own {', '.join(kept)}: merge in the template's by hand ({TEMPLATE})")

    # Not inside an existing repo (a monorepo's): it already tracks the dir.
    inside = subprocess.run([git_exe, "-C", dest, "rev-parse", "--is-inside-work-tree"], capture_output=True)
    if inside.returncode:
        call([git_exe, "init", "-q", dest])
        # main, as the template's CI runs on (git's own default may be master;
        # `init -b` needs git 2.28).
        call([git_exe, "-C", dest, "symbolic-ref", "HEAD", "refs/heads/main"])
    # Before any configure: an IDE's (plain cmake) finds biga offline too.
    seed(dest, loader.read_text(encoding="utf-8", errors="replace"))
    if own_root:
        # Its CMakeLists.txt isn't biga's yet: biga new/run would fail.
        print(f"Added biga v{VERSION} to {dest}. Its CMakeLists.txt is its own: biga builds once it loads biga "
              f"(as {TEMPLATE / 'CMakeLists.txt'}); `biga self docs migrating` moves a project over, "
              "biga_add_legacy() a dir at a time.")
        return
    print(f"Created {name} (biga v{VERSION}) in {dest}. Next:")
    if args.name:
        print(f"  cd {args.name}")
    print(f"  biga new {name}\n  biga run {name}")


def init_plan(dest):
    """What `init` adds to a dir with files (a whole new dir once, as dir/), and the
    files of its own it changes: what biga needs a part of, and cmake/biga/internal/."""
    adds, changes = [], []
    for src in sorted(TEMPLATE.rglob("*")):
        rel = src.relative_to(TEMPLATE)
        path = rel.as_posix()
        if any(path.startswith(done) for done in adds + changes if done.endswith("/")):
            continue
        if path == "cmake/biga/internal" and (dest / rel).is_dir():
            changes.append(path + "/")
        elif not (dest / rel).exists():
            adds.append(path + ("/" if src.is_dir() else ""))
        elif path in (".gitignore", "CMakePresets.json"):
            changes.append(path)
    return adds, changes


# .gitignore lines biga needs: its dirs and per-machine files.
BIGA_IGNORES = (".build/", ".install/", ".deps/", ".cache/", "/compile_commands.json", "CMakeUserPresets.json")


def merge_gitignore(path):
    """Appends the biga lines a project's own .gitignore lacks."""
    text = path.read_text(encoding="utf-8", errors="replace")
    # .build, .build/ and /.build/ ignore it alike here.
    have = {line.strip().strip("/") for line in text.splitlines()}
    missing = [line for line in BIGA_IGNORES if line.strip("/") not in have]
    if not missing:
        return
    block = "\n# biga (biga init)\n" + "".join(f"{line}\n" for line in missing)
    with open(path, "a", encoding="utf-8", newline="") as f:
        f.write(("" if text.endswith("\n") or not text else "\n") + block)
    print(f"biga: added to .gitignore: {' '.join(missing)}")


def presets_with(text, data, rel):
    """The presets file's text with data's version and rel first in its include, the
    rest as written; None if that isn't what comes out (the caller writes it whole)."""
    version = re.compile(r'("version"\s*:\s*)\d+')
    edited = version.sub(rf"\g<1>{data['version']}", text, count=1)
    if data["include"] == [rel]:
        # After the version's line, with its indent.
        found = re.search(r'^([ \t]*)"version"\s*:\s*\d+,(\r?\n)', edited, re.M)
        if not found:
            return None
        edited = edited[:found.end()] + f'{found[1]}"include": ["{rel}"],{found[2]}' + edited[found.end():]
    else:
        edited = re.sub(r'("include"\s*:\s*\[)(\s*)', rf'\g<1>\g<2>"{rel}",\g<2>', edited, count=1)
        edited = edited.replace(f'"{rel}","', f'"{rel}", "', 1)
    try:
        return edited if json.loads(edited) == data else None
    except ValueError:
        return None


def merge_presets(path):
    """Includes biga's presets in a project's own CMakePresets.json; False when
    it can't (not JSON, or a preset of biga's names): said, left as it is."""
    rel = "cmake/biga/internal/presets.json"
    try:
        data = json.loads(path.read_text(encoding="utf-8"))
    except ValueError:
        data = None
    if not isinstance(data, dict):
        print(f"biga: CMakePresets.json isn't a presets file: include \"{rel}\" in it by hand")
        return False
    include = data.get("include", [])
    if rel in include:
        return True
    biga_names = {"base", "test-base", "debug", "profile", "release"}
    names = {p.get("name") for kind in ("configurePresets", "buildPresets", "testPresets", "workflowPresets")
             for p in data.get(kind, []) if isinstance(p, dict)}
    if names & biga_names:
        print(f"biga: CMakePresets.json has presets named as biga's ({', '.join(sorted(names & biga_names))}): "
              f"rename them, then include \"{rel}\"")
        return False
    data["include"] = [rel, *include]
    # include needs version 4; biga's own presets are 8.
    data["version"] = max(int(data.get("version", 0)), 8)
    with open(path, encoding="utf-8", newline="") as f:
        text = f.read()
    edited = presets_with(text, data, rel)
    with open(path, "w", encoding="utf-8", newline="") as f:
        f.write(edited or json.dumps(data, indent=2, ensure_ascii=False) + "\n")
    print(f"biga: CMakePresets.json includes {rel} (biga's debug, profile, release)")
    return True


def breaking_note(tag, repo):
    """What to say before going to a release that may break projects, or ""."""
    if not re.fullmatch(r"v\d+\.\d+\.\d+", tag) or numbers(tag[1:]) < numbers(VERSION) or compat(tag) == compat(VERSION):
        return ""
    why = "in 0.x, any minor release may" if tag.startswith("v0.") else "a major release may"
    github = re.fullmatch(r"(https://github\.com/[^/]+/[^/]+?)(?:\.git)?/?", repo)
    where = f"{github[1]}/blob/{tag}/CHANGELOG.md" if github else "its CHANGELOG.md"
    return (f"biga: {tag} may break your projects ({why}): read \"Breaking\" in the changelog before you upgrade one:\n"
            f"    {where}")


def cmd_self_update(args):
    uv = shutil.which("uv") or die("uv not found: biga is installed and updated with uv (https://docs.astral.sh/uv/)")
    installed = origin()
    if "vcs_info" not in installed:
        die("this biga isn't installed from a git repo (an editable or a path install): update it from there")
    repo = installed["url"]

    tag = args.version
    if tag and tag[0].isdigit():
        tag = "v" + tag
    # A GitHub repo: its latest release, which CI publishes only once every
    # job passed (its tag comes first); elsewhere, the highest tag.
    github = re.fullmatch(r"https://github\.com/([^/]+)/([^/]+?)(?:\.git)?/?", repo)
    if not tag and github:
        import urllib.request  # slow to import, and only used here
        url = f"https://github.com/{github[1]}/{github[2]}/releases/latest"
        try:
            # Redirects to .../releases/tag/<tag>, or to .../releases without one.
            with urllib.request.urlopen(url, timeout=30) as page:
                landed = page.geturl()
        except OSError as e:
            die(f"cannot read {url}: {e}")
        m = re.search(r"/releases/tag/(v\d+\.\d+\.\d+)$", landed)
        if not m:
            die(f"no release in {url}: `biga self update <version>` installs a tag")
        tag = m.group(1)
        # A tag installed by name may be ahead of the release.
        if numbers(tag[1:]) < numbers(VERSION):
            print(f"biga: biga {VERSION} is newer than the latest release ({tag})")
            return
    if not tag:
        refs = subprocess.run([git(), "ls-remote", "--tags", "--refs", repo, "v*"], capture_output=True, text=True,
                              env={**os.environ, "GIT_TERMINAL_PROMPT": "0"})
        versions = re.findall(r"refs/tags/v(\d+\.\d+\.\d+)$", refs.stdout, re.M)
        if refs.returncode or not versions:
            die(f"no v<major>.<minor>.<patch> tag found in {repo}")
        tag = "v" + max(versions, key=numbers)
    if tag == f"v{VERSION}":
        print(f"biga: already biga {VERSION}")
        return
    note = breaking_note(tag, repo)
    if note:
        print(note, flush=True)
    cmd = [uv, "tool", "install", "--force", f"git+{repo}@{tag}"]
    if subprocess.run(cmd).returncode:
        # Windows can refuse to replace the biga.exe that is running this.
        die("update failed; to retry by hand: " + " ".join(f'"{c}"' if " " in c else c for c in cmd))


# --- Arguments ---


def parser():
    top = argparse.ArgumentParser(prog="biga", description="biga projects: make them, build, run and test them.")
    top.add_argument("--version", action="version", version=f"biga {VERSION}")
    sub = top.add_subparsers(dest="command", required=True, metavar="<command>")

    preset = argparse.ArgumentParser(add_help=False)
    group = preset.add_mutually_exclusive_group()
    group.add_argument("--release", dest="preset", action="store_const", const="release", help="release preset")
    group.add_argument("--profile", dest="preset", action="store_const", const="profile",
                       help="profile preset (optimized, with debug info)")
    group.add_argument("--preset", help="any preset (default: the last configured one, else debug)")

    compiler = argparse.ArgumentParser(add_help=False)
    group = compiler.add_mutually_exclusive_group()
    for kind, what in COMPILER_NAMES.items():
        group.add_argument(f"--{kind}", dest="compiler", action="store_const", const=kind,
                           help=f"build with {what}: preset <preset>-{kind}, in its own build dir")

    checks = argparse.ArgumentParser(add_help=False)
    for name, (_, what) in CHECKS.items():
        checks.add_argument("--" + name.replace("_", "-"), action=argparse.BooleanOptionalAction, help=what)
    checks.add_argument("--warnings", choices=["strict", "baseline"],
                        help="own targets' warnings: biga's strict set (default), or baseline (-Wall -Wextra -Wpedantic)")
    checks.add_argument("--fresh", action="store_true", help="reconfigure from scratch")
    checks.add_argument("-j", "--jobs", help="parallel jobs: a count or a percent of the cores (default 80%%, or BIGA_JOBS)")

    coverage = argparse.ArgumentParser(add_help=False, parents=[checks])
    group = coverage.add_mutually_exclusive_group()
    for kind, what in COMPILER_NAMES.items():
        group.add_argument(f"--{kind}", dest="compiler", action="store_const", const=kind,
                           help=f"with {what}, in .build/coverage-{kind}")

    build = argparse.ArgumentParser(add_help=False, parents=[preset, compiler, checks])
    build.add_argument("--clean-first", action="store_true", help="clean the targets before building them")
    build.add_argument("-k", "--keep-going", action="store_true",
                       help="build on after errors, to see them all (Ninja, Makefiles)")

    def add(name, func, help, parents=(), **kw):
        s = sub.add_parser(name, help=help, description=help, parents=list(parents), **kw)
        s.set_defaults(func=func)
        return s

    s = sub.add_parser("init", help="new project in <name>/, or in the current dir",
                       description="New biga project in <name>/, or in the current dir, named after its dir.")
    s.add_argument("name", nargs="?", help="made in <name>/, which also names it and its lib namespace (- made _)")
    s.add_argument("--name", dest="project_name", metavar="NAME",
                   help="the project's name and lib namespace, in place of its dir's")
    s.add_argument("-f", "--force", action="store_true",
                   help="go on in a dir that isn't empty: the template's files are added, its own kept")
    s.set_defaults(func=None)

    s = add("new", cmd_new, "new target in targets/<name>/: an executable unless a lib kind is given; "
            "--test: tests/test_<name>.cpp, --example: examples/<name>.cpp, --benchmark: benchmarks/<name>.cpp")
    s.add_argument("name")
    kind = s.add_mutually_exclusive_group()
    kind.add_argument("--lib", action="store_true", help="shared library")
    kind.add_argument("--static", action="store_true", help="static library")
    kind.add_argument("--header", action="store_true", help="header-only library")
    kind.add_argument("--module", action="store_true", help="plugin, loaded at run time (dlopen, QPluginLoader)")
    kind.add_argument("--test", action="store_true", help="test in tests/test_<name>.cpp (test_ added if missing)")
    for k in PROGRAMS:
        kind.add_argument(f"--{k}", action="store_true", help=f"program in {k}s/<name>.cpp, not installed")

    s = add("add", cmd_add, "add a dependency to cmake/biga/deps.cmake: biga add <org>/<repo>[@<version>] (GitHub; gl:, bb:, cb: "
            "before it for GitLab, Bitbucket, Codeberg), a git URL, or --system <package>", [preset])
    s.usage = "biga add [options] <repo>[@<version>]\n       biga add [options] --system <package>[@<version>]..."
    s.add_argument("repo", nargs="+", metavar="<repo>[@<version>]", help="the latest release without a version")
    s.add_argument("--system", action="store_true",
                   help="installed CMake packages instead (the system's, vcpkg's, Conan's), not fetched: "
                        "OpenSSL::SSL, Qt6::Widgets@6.5 (at least)")
    s.add_argument("--all", action="store_true",
                   help="with --system: choose among all the package defines, internal ones too (Qt6::GuiPrivate)")
    s.add_argument("--dev", action="store_true",
                   help="only for tests/, examples/ and benchmarks/ (DEV): not fetched when the project is inside another one")
    s.add_argument("--target", help="which of its libraries (SDL3::SDL3), when it has several")
    s.add_argument("--include-dir", metavar="DIR", help="its include dir in the repo, when biga can't tell")
    s.add_argument("--keep", action="store_true",
                   help="fetched, but it doesn't configure: leave it in cmake/biga/deps.cmake to finish by hand, without asking")
    for name, what in (("link", "choose which targets use a dependency, or a library of the project"),
                       ("unlink", "choose which targets stop using it")):
        s = add(name, cmd_link, f"{what}: biga {name} [<dependency> [<targets>]]", [preset])
        s.add_argument("dep", nargs="?", metavar="<dependency>", help="fmt or fmt::fmt; asked without it")
        s.add_argument("targets", nargs="*", metavar="<target>",
                       help="as biga list shows them, `tests` for the one-file tests; asked without any")
        if name == "link":
            s.add_argument("--private", action="store_true",
                           help="PRIVATE_DEPS in shared and static libraries: only their .cpp files use it")
    s = add("remove", cmd_remove, "remove a dependency from cmake/biga/deps.cmake and from the targets using it", [preset])
    s.add_argument("dep", nargs="?", metavar="<dependency>", help="fmt or fmt::fmt; asked without it")
    s = add("update", cmd_update, "raise the versions of the fetched dependencies: biga update [<dependency>[@<version>]...] "
            "(biga upgrade: the project's biga)", [preset])
    s.add_argument("deps", nargs="*", metavar="<dependency>[@<version>]",
                   help="to the latest release, or to that version; asked without any")
    s = add("list", cmd_list, "executables, libraries, tests, presets and checks", [preset])
    s.add_argument("--json", action="store_true", help="for scripts: the targets and presets as JSON")
    s = add("tree", cmd_tree, "which targets use which dependencies, and their versions: biga tree [<target>], "
            "biga tree --who <dependency>", [preset])
    s.add_argument("--json", action="store_true", help="for scripts: the targets, the dependencies and what each uses, as JSON")
    group = s.add_mutually_exclusive_group()
    group.add_argument("target", nargs="?", help="only what this target, or dependency, uses")
    group.add_argument("--who", metavar="<dependency>", help="the tree the other way: who uses it (a dependency, or a library of the project)")
    add("vendor", cmd_vendor, "copy the sources of the fetched dependencies into cmake/biga/vendor/, to build without network "
        "(update them: again after biga update)", [preset])
    add("config", cmd_config, "configure (also after editing CMakePresets.json)", [preset, compiler, checks])
    s = add("build", cmd_build, "build the given targets, or all: biga build [<targets>] [-- <build tool args>]", [build])
    s.add_argument("targets", nargs="*")
    s.add_argument("--timings", action="store_true", help="then list what takes longest to build, and draw this build in an HTML page (Ninja only)")
    add("run", cmd_run, "build and run an executable: biga run [<name>] [-- <args>]", [build]).add_argument(
        "target", nargs="?", help="may be left out when the project has only one")
    add("test", cmd_test, "build and run the given tests, or all: biga test [<tests>] [-- <ctest args>]",
        [build]).add_argument("tests", nargs="*")
    add("coverage", cmd_coverage, "coverage of targets/ by the tests: summary and HTML report", [coverage])
    s = add("doc", cmd_doc, "web of the project's libraries, from the comments in their headers (needs Doxygen; "
            "biga's own docs: biga self docs)", [preset])
    s.add_argument("--open", action="store_true", help="then open it in the browser")
    s.add_argument("--show", action="store_true",
                   help="print what has no comment and Doxygen's warnings, by file")
    add("install", cmd_install, "install tree into the preset's installDir (.install/<preset>/)", [build])
    add("package", cmd_package, "CPack archive of the install tree (<build>/packages/)", [build])

    s = add("clean", cmd_clean, "remove build outputs (default), the fetched deps, or all")
    group = s.add_mutually_exclusive_group()
    group.add_argument("--deps", action="store_true", help="the fetched deps (.deps/) only")
    group.add_argument("--all", action="store_true", help="build outputs and deps")
    group.add_argument("--deps-cache", action="store_true",
                       help="from ~/.biga/cache, the deps no project has used in --days (works anywhere)")
    s.add_argument("--days", type=int, metavar="N", help="with --deps-cache: days without use (default 90; 0: all)")
    s.add_argument("-y", "--yes", action="store_true", help="with --deps-cache: delete them all, without asking which")

    s = add("migrate-check", cmd_migrate_check,
            "compare the sources this build compiles with an old build's, or the symbols of an old and a new shared library")
    s.add_argument("old", help="the old build's compile_commands.json, or its shared library")
    s.add_argument("new", nargs="?", help="with an old library: this build's (.build/<preset>/lib/...)")
    add("upgrade", cmd_upgrade, "update the project's cmake/biga/internal/ to this biga's release (newer biga: biga self update; dependencies: biga update)")
    add("user-preset", cmd_user_preset, "personal presets: cmake/biga/user_presets/<name>.json (committed), "
        "included by this machine's CMakeUserPresets.json").add_argument("name", help="your name, as the file's")
    add("set-remote", cmd_set_remote, "set the project's git remote origin (added, or replaced)").add_argument("url")
    add("fmt", cmd_fmt, "clang-format over targets/, tests/, examples/ and benchmarks/").add_argument(
        "--check", action="store_true", help="fail on unformatted files instead (what CI runs)")

    s = add("crash", cmd_crash, "the target's last crash as the OS recorded it: cause and stack")
    s.add_argument("target")
    mode = s.add_mutually_exclusive_group()
    mode.add_argument("--debug", action="store_true", help="open it in a debugger (Linux, Windows with dumps on)")
    mode.add_argument("--dumps", choices=["on", "off"], help="Windows: WER full dumps of the target (admin shell)")

    s = sub.add_parser("completions", help="print the script that completes biga's commands, flags and targets with Tab: "
                       "biga self docs project says where it goes",
                       description="Print the script that completes biga's commands, flags and targets with Tab.")
    s.add_argument("shell", choices=["bash", "zsh", "fish", "powershell"])

    s = sub.add_parser("self", help="biga itself: self update, self docs", description="biga itself.")
    self_sub = s.add_subparsers(dest="self_command", required=True, metavar="<command>")
    s = self_sub.add_parser("update", help="install the latest biga release, or the given one",
                            description="Install the latest biga release, or the given one, with uv.")
    s.add_argument("version", nargs="?", help="0.5.0 or v0.5.0 (default: the latest release)")
    s = self_sub.add_parser("docs", help="this biga's docs: biga self docs lists the topics, biga self docs <topic> prints one",
                            description="This biga's docs, offline: biga self docs lists the topics, biga self docs <topic> prints one.")
    s.add_argument("topic", nargs="?", help="a topic (migrating, targets, ...)")
    return top, sub.choices


# --- biga completions ---

# What a command's names are: kinds of row in biga_targets.txt, or dep (cmake/biga/deps.cmake).
COMPLETED = {"build": "exe lib test manual example benchmark", "run": "exe example benchmark test manual", "test": "test",
             "crash": "exe example benchmark test manual", "tree": "exe lib test manual example benchmark dep", "link": "dep exe lib", "unlink": "dep exe lib", "remove": "dep",
             "update": "dep"}

# <TABLE>, a line each: "<command>|<kinds of names>|<its words>", "|<commands>" for
# none yet, and "<command> <flag>||<values>" for a flag with fixed ones. The names
# are read from the last configure's files: completing never runs biga or CMake.
COMPLETIONS = {}
COMPLETIONS["bash"] = r"""# biga's completion for bash and zsh, written by `biga completions`.
_biga_table='<TABLE>'

_biga() {
    local cur="${COMP_WORDS[COMP_CWORD]}" prev="" cmd="" key kinds words has="" values="" dir="$PWD" build kind name rest i
    if [ "$COMP_CWORD" -gt 1 ]; then
        cmd="${COMP_WORDS[1]}" prev="${COMP_WORDS[COMP_CWORD-1]}"
    fi
    COMPREPLY=()
    # After --: the program's, or the build tool's.
    for ((i = 1; i < COMP_CWORD; i++)); do
        [ "${COMP_WORDS[i]}" = "--" ] && return
    done
    while IFS='|' read -r key kinds words; do
        [ "$key" = "$cmd $prev" ] && values="$words"
        [ "$key" = "$cmd" ] && has="$kinds|$words"
    done <<< "$_biga_table"
    if [ -n "$values" ]; then
        COMPREPLY=($(compgen -W "$values" -- "$cur"))
        return
    fi
    kinds="${has%%|*}" words="${has#*|}"
    if [ -n "$kinds" ] && [ "${cur#-}" = "$cur" ]; then
        words=""
        while [ -n "$dir" ] && [ ! -f "$dir/cmake/biga/internal/biga.cmake" ]; do dir="${dir%/*}"; done
        build="$(sed -n 2p "$dir/.build/active_preset" 2>/dev/null | tr -d '\r')"
        if [ -f "$build/biga_targets.txt" ]; then
            while read -r kind name rest; do
                case " $kinds " in *" $kind "*) words="$words $name" ;; esac
            done < <(tr -d '\r' < "$build/biga_targets.txt")
        fi
        case " $kinds " in *" dep "*)
            for name in $(sed -n 's/^[[:space:]]*biga_[a-z]*_dependency([[:space:]]*\([^[:space:])]*\).*/\1/p' "$dir/cmake/biga/deps.cmake" 2>/dev/null); do
                words="$words ${name##*::}"
            done ;;
        esac
    fi
    COMPREPLY=($(compgen -W "$words" -- "$cur"))
}
complete -o default -F _biga biga
"""
COMPLETIONS["zsh"] = "autoload -Uz +X compinit bashcompinit\n(( $+functions[compdef] )) || compinit\nbashcompinit\n" + COMPLETIONS["bash"]
COMPLETIONS["fish"] = r"""# biga's completion for fish, written by `biga completions`.
set -g __biga_table '<TABLE>'

function __biga_complete
    set -l words (commandline -opc)
    contains -- -- $words; and return
    set -l cur (commandline -ct)
    set -l cmd ""
    test (count $words) -gt 1; and set cmd $words[2]
    set -l kinds
    set -l found
    for line in (string split \n -- $__biga_table)
        set -l row (string split "|" -- $line)
        if test "$row[1]" = "$cmd $words[-1]"
            string split " " -- $row[3]
            return
        else if test "$row[1]" = "$cmd"
            set kinds (string split -n " " -- $row[2])
            set found (string split -n " " -- $row[3])
        end
    end
    if test (count $kinds) -eq 0; or string match -q -- "-*" "$cur"
        printf "%s\n" $found
        return
    end
    set -l dir $PWD
    while test -n "$dir"; and not test -f "$dir/cmake/biga/internal/biga.cmake"
        set dir (string replace -r '/[^/]*$' '' -- $dir)
    end
    set -l build (sed -n 2p "$dir/.build/active_preset" 2>/dev/null)
    if test -f "$build/biga_targets.txt"
        while read -l kind name rest
            contains -- $kind $kinds; and echo $name
        end <"$build/biga_targets.txt"
    end
    if contains dep $kinds; and test -f "$dir/cmake/biga/deps.cmake"
        string match -rg '^\s*biga_[a-z]*_dependency\(\s*([^\s)]+)' <"$dir/cmake/biga/deps.cmake" | string replace -r '.*::' ''
    end
end
complete -c biga -f -a "(__biga_complete)"
"""
COMPLETIONS["powershell"] = r"""# biga's completion for PowerShell, written by `biga completions`.
Register-ArgumentCompleter -Native -CommandName biga -ScriptBlock {
    param($cur, $ast, $cursor)
    $table = '<TABLE>'
    $words = @($ast.CommandElements | Where-Object { $_.Extent.EndOffset -lt $cursor } | ForEach-Object { "$_" })
    if ($words -contains '--') { return }
    $cmd = if ($words.Count -gt 1) { $words[1] } else { '' }
    $kinds = @(); $found = @(); $values = $null
    foreach ($line in $table -split "`r?`n") {
        $key, $k, $w = $line -split '\|'
        if ($key -ceq "$cmd $($words[-1])") { $values = $w -split ' ' }
        elseif ($key -ceq $cmd) { $kinds = @($k -split ' ' | Where-Object { $_ }); $found = @($w -split ' ') }
    }
    if ($values) { $found = $values }
    elseif ($kinds -and -not $cur.StartsWith('-')) {
        $found = @()
        $dir = (Get-Location).ProviderPath
        while ($dir -and -not (Test-Path -LiteralPath (Join-Path $dir 'cmake/biga/internal/biga.cmake'))) { $dir = Split-Path $dir }
        if (-not $dir) { return }
        $active = Join-Path $dir '.build/active_preset'
        $build = if (Test-Path -LiteralPath $active) { @(Get-Content -LiteralPath $active)[1] }
        if ($build -and (Test-Path -LiteralPath "$build/biga_targets.txt")) {
            $found = @(Get-Content -LiteralPath "$build/biga_targets.txt" | ForEach-Object {
                $kind, $name, $null = $_ -split ' '
                if ($kinds -ccontains $kind) { $name }
            })
        }
        $deps = Join-Path $dir 'cmake/biga/deps.cmake'
        if ($kinds -ccontains 'dep' -and (Test-Path -LiteralPath $deps)) {
            $found += @(Select-String -LiteralPath $deps -Pattern '^\s*biga_[a-z]*_dependency\(\s*([^\s)]+)' |
                ForEach-Object { $_.Matches[0].Groups[1].Value -replace '.*::' })
        }
    }
    $found | Where-Object { $_ -and $_.StartsWith($cur) } | ForEach-Object {
        [System.Management.Automation.CompletionResult]::new($_, $_, 'ParameterValue', $_)
    }
}
"""


def cmd_completions(args):
    commands = parser()[1]
    rows = ["||" + " ".join([*commands, "--help", "--version"])]
    for name, command in commands.items():
        flags, words = [], []
        for action in command._actions:
            flags += action.option_strings
            if isinstance(action, argparse._SubParsersAction):
                words += action.choices
            elif action.choices and action.option_strings:
                rows += [f"{name} {flag}||" + " ".join(action.choices) for flag in action.option_strings]
            elif action.choices:
                words += action.choices
            elif action.dest == "preset" and action.option_strings:
                rows += [f"{name} {flag}||debug profile release" for flag in action.option_strings if flag == "--preset"]
        rows.append(f"{name}|{COMPLETED.get(name, '')}|" + " ".join([*words, *flags]))
    # Not print(): bash can't read the CRLF it writes on Windows.
    sys.stdout.buffer.write(COMPLETIONS[args.shell].replace("<TABLE>", "\n".join(rows)).encode())


def main():
    # From a git hook or `git rebase --exec`: not the repo of the git calls below.
    for name in "GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE GIT_OBJECT_DIRECTORY GIT_ALTERNATE_OBJECT_DIRECTORIES GIT_COMMON_DIR GIT_PREFIX GIT_NAMESPACE".split():
        os.environ.pop(name, None)
    # Piped on Windows, they're in its old code page: a ? for what isn't in it.
    for stream in (sys.stdout, sys.stderr):
        if isinstance(stream, io.TextIOWrapper):
            stream.reconfigure(errors="replace")
    argv = sys.argv[1:]
    # After `--`: the program's (biga run app -- <args>), the build tool's
    # (biga build -- -d explain) or ctest's (biga test -- --output-junit x.xml).
    rest = []
    if "--" in argv:
        i = argv.index("--")
        argv, rest = argv[:i], argv[i + 1:]
    top, commands = parser()
    # No command: the help, as `biga -h`.
    if not argv:
        top.print_help()
        return
    # An unknown command: the closest one, not argparse's list of all.
    command = next((a for a in argv if not a.startswith("-")), None)
    if command and command not in commands:
        if command == "docs":  # until 0.18, biga's own
            die("no command 'docs': `biga doc` makes your project's documentation, `biga self docs` prints biga's")
        close = difflib.get_close_matches(command, commands, n=1)
        hint = f"did you mean `biga {close[0]}`? " if close else ""
        die(f"no command '{command}': {hint}(biga -h lists them)")
    args, extra = top.parse_known_args(argv)
    # argparse takes the names before a flag only: biga build util --release app.
    if extra and args.command in ("build", "test") and not any(a.startswith("-") for a in extra):
        (args.targets if args.command == "build" else args.tests).extend(extra)
        extra = []
    if extra:
        hint = ""
        # The value of an unknown flag (biga run --port 80), taken for a name.
        if len(extra) == 1 and args.command == "run" and argv.index(extra[0]) + 1 < len(argv):
            value = argv[argv.index(extra[0]) + 1]
            if value == args.target:
                extra.append(value)
        if args.command in ("run", "test", "build"):
            whose = {"run": "the program's", "test": "ctest's", "build": "the build tool's"}[args.command]
            given = [a for a in argv if a not in extra]
            hint = f": {whose} go after `--` (biga {' '.join(given)} -- {' '.join(extra)})"
        flags = [f for a in commands[args.command]._actions for f in a.option_strings]
        close = difflib.get_close_matches(extra[0].partition("=")[0], flags, n=1, cutoff=0.75) if extra[0].startswith("--") else []
        if close:
            hint = f": did you mean `{close[0]}`?" + (f" Else{hint[1:]}" if hint else "")
        die(f"unknown args for `biga {args.command}` {' '.join(extra)}{hint}")
    if rest and args.command not in ("build", "run", "test"):
        die(f"`--` args are for `biga build`, `biga run` and `biga test` only, got them for `biga {args.command}`")
    os.environ.setdefault("NINJA_STATUS", "[%p] ")
    try:
        if args.command == "init":
            cmd_init(args)
            return
        if args.command == "completions":
            cmd_completions(args)
            return
        if args.command == "self":
            (cmd_self_docs if args.self_command == "docs" else cmd_self_update)(args)
            return
        if args.command == "clean" and args.days is not None and (args.days < 0 or not args.deps_cache):
            die("--days: a number of days, 0 or more, with --deps-cache")
        if args.command == "clean" and args.yes and not args.deps_cache:
            die("--yes: with --deps-cache only, the rest asks nothing")
        if args.command == "migrate-check" and args.new:
            # Two files: any directory will do.
            return check_symbols(Path(args.old), Path(args.new))
        if args.command == "clean" and args.deps_cache:
            args.days = 90 if args.days is None else args.days
            clean_deps_cache(args)
            return
        p = Project(args)
        # upgrade moves the project to this biga's release: never another biga's;
        # set-remote and user don't depend on the release.
        if args.command not in ("upgrade", "set-remote", "user-preset"):
            p.delegate(sys.argv[1:])
        if getattr(args, "compiler", None) and args.command != "coverage":
            p.use_compiler(args.compiler)
        if sys.platform == "win32" and not (str(p.root) + os.environ.get("BIGA_DEPS_DIR", "")).isascii():
            preset, build_dir = p.active[:2]
            utf8_console(build_dir if build_dir and preset == p.preset else p.root / ".build" / p.preset)
        args.func(p, args, rest)
        sys.stdout.flush()
    except KeyboardInterrupt:
        sys.exit(130)
    except EOFError:  # Ctrl+D at a question
        print()
        die("nothing done: no answer")
    except BrokenPipeError:  # biga tree | head
        os.dup2(os.open(os.devnull, os.O_WRONLY), sys.stdout.fileno())
        sys.exit(141)
