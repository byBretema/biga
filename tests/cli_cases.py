"""python cli_cases.py <biga> <dir>
Things biga did wrong once, in projects made in <dir>:
- biga test <lib's name> runs its test, a name without tests fails, one made since the
  last configure is found; names after a flag; a copied project isn't the original's;
- biga test <a test with NO_CTEST> runs its cases;
- biga run leaves Ctrl+C to the program; a preset without biga's base runs no other's;
- output in an old code page; no CMake; biga fmt after clean --deps;
- files in other encodings and line endings, comments, quoted project names;
- biga remove sees names in generator expressions; biga user-preset's two bad files;
- biga upgrade puts an edited cmake/biga/internal/ back;
- biga self update says when a release may break projects."""
import json
import os
import re
import shutil
import signal
import subprocess
import sys
from pathlib import Path

biga, work = sys.argv[1], Path(sys.argv[2])
repo = Path(__file__).resolve().parents[1]
shutil.rmtree(work, onerror=lambda f, path, _: (os.chmod(path, 0o700), f(path))) if work.exists() else None
work.mkdir(parents=True)
env = {k: v for k, v in os.environ.items() if not k.startswith(("BIGA_", "GIT_"))}
env.update(BIGA_DIR=(repo / "framework").as_posix(), BIGA_DEPS_CACHE="OFF", GIT_AUTHOR_NAME="me", GIT_AUTHOR_EMAIL="me@localhost",
           GIT_COMMITTER_NAME="me", GIT_COMMITTER_EMAIL="me@localhost")


def run(*args, cwd, rc=0, **more):
    done = subprocess.run([biga, *args], cwd=cwd, env={**env, **more}, text=True, stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                          encoding="utf-8", errors="replace", stdin=subprocess.DEVNULL)
    assert (done.returncode != 0) if rc is None else done.returncode == rc, f"biga {args}: {done.returncode}, not {rc}\n{done.stdout}"
    assert "Traceback" not in done.stdout, f"biga {args}:\n{done.stdout}"
    return done.stdout


def has(text, *wanted):
    for each in wanted:
        assert each in " ".join(text.split()), f"no '{each}' in:\n{text}"


def program(says, returns=0):
    return f'#include <cstdio>\nint main() {{ std::puts("{says}"); return {returns}; }}\n'


run("init", "demo", cwd=work)
demo = work / "demo"
for args in (["app"], ["util", "--lib"], ["util", "--test"]):
    run("new", *args, cwd=demo)
main = demo / "targets/app/main.cpp"
has(run("run", "app", cwd=demo), "Hello from app")
main.write_text(program("ORIGINAL"))
(demo / "tests/test_util.cpp").write_text(program("util's test", 1))

# Names of tests.
has(run("test", "util", cwd=demo, rc=8), "util's test")
run("test", "app", cwd=demo, rc=None)
run("new", "late", "--test", cwd=demo)
has(run("test", "late", cwd=demo), "100% tests passed", "out of 1")

# One with NO_CTEST, whose ctest names are others: only its tests, by its program.
own = demo / "tests/test_own"
own.mkdir()
(own / "main.cpp").write_text(program("own's test"))
(own / "CMakeLists.txt").write_text("biga_make_test(test_own NO_CTEST)\n")
with (demo / "tests/CMakeLists.txt").open("a") as lists:
    lists.write("add_subdirectory(test_own)\n")
has(run("build", cwd=demo), "test_own NO_CTEST): ctest never runs it")
has(run("test", "test_own", cwd=demo, rc=1), "ctest has no tests of test_own")
(own / "CMakeLists.txt").write_text("biga_make_test(test_own NO_CTEST)\nadd_test(NAME case.one COMMAND test_own 1)\nadd_test(NAME case.two COMMAND test_own 2)\n")
has(run("test", "own", cwd=demo), "case.one", "case.two", "100% tests passed", "out of 2")
has(run("test", "own", "late", cwd=demo), "case.one", "test_late", "out of 3")
has(run("list", cwd=demo), "test_own")
by_hand = demo / "tests/by_hand"
by_hand.mkdir()
(by_hand / "main.cpp").write_text(program("by hand"))
(by_hand / "CMakeLists.txt").write_text("biga_make_manual_test(by_hand)\n")
with (demo / "tests/CMakeLists.txt").open("a") as lists:
    lists.write("add_subdirectory(by_hand)\n")
has(run("run", "by_hand", cwd=demo), "by hand")
has(run("list", cwd=demo), "Manual tests, not in ctest (biga run <name>): by_hand")
has(run("test", "by_hand", cwd=demo, rc=1), "by_hand is a manual test, not in ctest: biga run by_hand")
run("new", "later", "--test", cwd=demo)
run("build", "util", "--strict", "later", cwd=demo)
has(run("run", "app", "--port", "80", cwd=demo, rc=1), "(biga run app -- --port 80)")
has(run("build", "--assan", cwd=demo, rc=1), "did you mean `--asan`?")
if sys.platform.startswith("linux"):
    run("build", "--ubsan", cwd=demo)
    has(run("build", "--asan", "--tsan", cwd=demo, rc=None), "the ones it had (ubsan)")
    has(run("config", cwd=demo), "-> ubsan")
    run("build", "--no-ubsan", cwd=demo)
has(run("run", "--port", "80", cwd=demo, rc=1), "-- --port 80)")

# A copy; the original's build dir isn't its own.
copy = work / "copy"
shutil.copytree(demo, copy, symlinks=True)
(copy / "targets/app/main.cpp").write_text(program("COPY"))
has(run("run", "app", cwd=copy, rc=1), "copied or moved from", "biga clean")
run("clean", cwd=copy)
has(run("run", "app", cwd=copy), "COPY")
has(run("run", "app", cwd=demo), "ORIGINAL")

# A preset that isn't on biga's base, beside a debug that was built.
(demo / "CMakeUserPresets.json").write_text("""{"version": 8, "configurePresets": [{"name": "mine", "generator": "Ninja",
  "binaryDir": "${sourceDir}/out/mine", "cacheVariables": {"CMAKE_BUILD_TYPE": "Release"}}],
  "buildPresets": [{"name": "mine", "configurePreset": "mine"}]}""")
has(run("run", "app", "--preset", "mine", cwd=demo, rc=1), "recorded no build dir")
(demo / "CMakeUserPresets.json").unlink()

# Ctrl+C: the program's, which ends in its own time, with its own code.
if sys.platform != "win32":
    main.write_text("""#include <csignal>
#include <cstdio>
#include <chrono>
#include <thread>
volatile std::sig_atomic_t stop = 0;
int main() {
    std::signal(SIGINT, [](int) { stop = 1; });
    std::puts("ready"); std::fflush(stdout);
    while (!stop) std::this_thread::sleep_for(std::chrono::milliseconds(5));
    std::this_thread::sleep_for(std::chrono::milliseconds(700));
    std::puts("clean end");
    return 7;
}
""")
    running = subprocess.Popen([biga, "run", "app"], cwd=demo, env=env, text=True, stdout=subprocess.PIPE,
                               stderr=subprocess.STDOUT, start_new_session=True)
    out = ""
    for line in running.stdout:
        out += line
        if line.strip() == "ready":
            os.killpg(running.pid, signal.SIGINT)
            break
    out += running.stdout.read()
    assert running.wait() == 7 and "clean end" in out, f"{running.returncode}\n{out}"
    main.write_text(program("ORIGINAL"))

    # Python and git, but no CMake.
    tools = work / "tools"
    tools.mkdir()
    (tools / "git").symlink_to(shutil.which("git"))
    has(run("build", cwd=demo, rc=1, PATH=str(tools)), "CMake isn't installed")

run("self", "docs", "dependencies", cwd=work, PYTHONIOENCODING="cp1252", PYTHONUTF8="0")

# Other encodings, line endings and comments.
other = demo / "targets/app/third_party/CMakeLists.txt"
other.parent.mkdir()
other.write_bytes(b"# Librer\xeda\n")
made = demo / "targets/app/CMakeLists.txt"
made.write_bytes(b"# aplicaci\xf3n\nbiga_make_exe(app EXCLUDE third_party)\n")
run("link", "demo::util", "app", cwd=demo)
assert made.read_bytes() == b"# aplicaci\xf3n\nbiga_make_exe(app EXCLUDE third_party DEPS demo::util)\n", made.read_bytes()
made.write_text("biga_make_exe(app EXCLUDE third_party\n  DEPS\n    # what it uses\n\n    demo::util)\n", newline="")
run("unlink", "demo::util", "app", cwd=demo)
assert "# what it uses\n" in made.read_text() and "demo::util" not in made.read_text(), made.read_text()
made.write_text("biga_make_exe(app EXCLUDE third_party)\n")

root = demo / "CMakeLists.txt"
root.write_bytes(root.read_bytes().replace(b"\r\n", b"\n").replace(b"project(demo", b'project("demo"').replace(b"\n", b"\r\n"))
(demo / "examples").mkdir(exist_ok=True)
(demo / "examples/CMakeLists.txt").write_text("# mine\n")
run("new", "show", "--example", cwd=demo)
text = root.read_bytes()
assert b"add_subdirectory(examples)" in text and text.count(b"\r\n") == text.count(b"\n"), text
assert "biga_make_examples(" in (demo / "examples/CMakeLists.txt").read_text()
run("new", "other", "--lib", cwd=demo)
assert '"demo/other/export.hpp"' in (demo / "targets/other/other.hpp").read_text()
run("link", "demo::other", "app", cwd=demo)
has(run("build", "show", "app", cwd=demo), "show")
listed = demo / "targets/app/CMakeLists.txt"
was = listed.read_text()
listed.write_text(was.replace("demo::other", "demo::othr"))
has(run("build", "app", cwd=demo, rc=None), "DEPS demo::othr: there's no such target. Did you mean demo::other?")
listed.write_text("biga_make_exe(app EXCLUDE third_party DEPS CLI11::CLI11)\n")
has(run("build", "app", cwd=demo, rc=None), "`biga add <org>/<repo>` puts it there")
listed.write_text(was)
has(run("new", "install", cwd=demo, rc=1), "another name")

# biga remove: a use in a generator expression; the comments that aren't the block's.
deps = demo / "cmake/biga/deps.cmake"
was = deps.read_text()
deps.write_text(was + """
# --- Threads ---
# biga_find_dependency(Boost::json)
biga_find_dependency(Threads::Threads)
""")
made.write_text('biga_make_exe(app EXCLUDE third_party DEPS $<$<PLATFORM_ID:None>:Threads::Threads>)\n')
has(run("remove", "Threads::Threads", cwd=demo, rc=1), "targets/app/CMakeLists.txt:1")
made.write_text("biga_make_exe(app EXCLUDE third_party)\n")
run("remove", "Threads::Threads", cwd=demo)
assert "Threads::" not in deps.read_text() and "# biga_find_dependency(Boost::json)" in deps.read_text(), deps.read_text()

# biga user-preset.
mine = demo / "CMakeUserPresets.json"
mine.write_text('{"version": 3, "configurePresets": [{"name": "ana", "displayName": "campeón", "inherits": "debug"}]}', encoding="utf-8")
has(run("user-preset", "ana", cwd=demo, rc=1), "there's a preset 'ana' already")
run("user-preset", "eva", cwd=demo)
assert "campeón" in mine.read_text(encoding="utf-8")
listed = subprocess.run(["cmake", "--list-presets"], cwd=demo, env=env, capture_output=True, text=True)
assert listed.returncode == 0 and '"eva"' in listed.stdout, listed.stdout + listed.stderr

# biga clean --deps: git can't tell (its config is broken), a stash.
dep = demo / ".deps/x-src"
dep.mkdir(parents=True)
git = ["git", "-c", "commit.gpgsign=false"]
for args in (["init", "-q"], ["commit", "-qm", "one", "--allow-empty"]):
    subprocess.run([*git, *args], cwd=dep, env=env, check=True)
(dep / "f").write_text("mine")
subprocess.run([*git, "stash", "-uq"], cwd=dep, env=env, check=True)
has(run("clean", "--deps", cwd=demo), "changes that would be lost")
config = dep / ".git/config"
good = config.read_text()
subprocess.run([*git, "stash", "drop", "-q"], cwd=dep, env=env, check=True)
config.write_text("[broken")
has(run("clean", "--deps", cwd=demo), "git can't tell")
config.write_text(good)
run("clean", "--deps", cwd=demo)
assert not dep.exists()

# cmake/biga/internal/ edited, no newer biga: upgrade puts it back.
has(run("upgrade", cwd=demo), "is already biga")
loader = demo / "cmake/biga/internal/biga.cmake"
theirs = loader.read_bytes()
loader.write_bytes(theirs.replace(b"\r\n", b"\n").replace(b"\n", b"\r\n"))
has(run("upgrade", cwd=demo), "is already biga")
loader.write_bytes(theirs + b"# mine\n")
has(run("upgrade", cwd=demo), "its own files are back")
assert loader.read_bytes() == theirs
kept, = (demo / "cmake/biga").glob("internal_*.bak")
assert (kept / "biga.cmake").read_bytes() == theirs + b"# mine\n"

has(run("init", "demo/CMakeLists.txt", "--name", "x", cwd=work, rc=1), "is a file")

# A project written for an older biga, its targets in projects/.
(demo / "targets").rename(demo / "projects")
has(run("build", cwd=demo, rc=None), "in projects/: rename it targets/")
(demo / "projects").rename(demo / "targets")

# What only another system compiles, seen by verify_headers.
sdk = demo / "targets/other/sdk.hpp"
sdk.write_text("#pragma once\n#include <no_such_sdk.h>\n")
has(run("build", "verify_headers", cwd=demo, rc=None), "goes in its target's ONLY_WINDOWS")
sdk.unlink()

# biga init where there's code: no .clang-format, as that would reformat it.
for name, file, added in (("code", "src/a.cpp", False), ("docs", "notes.txt", True), ("dots", ".cache/a.cpp", True)):
    (work / name / file).parent.mkdir(parents=True)
    (work / name / file).write_text("")
    out = run("init", name, "--force", cwd=work)
    assert (work / name / ".clang-format").exists() == added, name
    assert ("no .clang-format added" in " ".join(out.split())) != added, out

# Nor biga's CI next to the project's own.
for name, file, added in (("ci_own", "build.yaml", False), ("ci_none", "README.md", True)):
    (work / name / ".github/workflows").mkdir(parents=True)
    (work / name / ".github/workflows" / file).write_text("")
    out = run("init", name, "--force", cwd=work)
    assert (work / name / ".github/workflows/ci.yml").exists() == added, name
    assert ("no .github/workflows/ci.yml added" in " ".join(out.split())) != added, out

# init keeps a presets file as it's written: only biga's include and the version.
inc = '"cmake/biga/internal/presets.json"'
for name, before, after in (
        ("presets_new", '{\n    "version": 3,\n    "configurePresets": [\n        {"name": "dev", "generator": "Ninja"}\n    ]\n}\n',
         f'{{\n    "version": 8,\n    "include": [{inc}],\n    "configurePresets": [\n        {{"name": "dev", "generator": "Ninja"}}\n    ]\n}}\n'),
        ("presets_more", '{\r\n\t"version": 9,\r\n\t"include": ["ci.json"]\r\n}\r\n',
         f'{{\r\n\t"version": 9,\r\n\t"include": [{inc}, "ci.json"]\r\n}}\r\n'),
        ("presets_line", '{"configurePresets": [{"name": "dev"}], "version": 6}', None)):
    (work / name).mkdir()
    (work / name / "CMakePresets.json").write_bytes(before.encode())
    run("init", name, "--force", cwd=work)
    text = (work / name / "CMakePresets.json").read_bytes().decode()
    data = json.loads(text)
    assert (text == after) if after else (data["version"] == 8 and data["include"] == [inc.strip('"')]), text

# What biga self update says before a release (the update itself needs a network).
sys.path.insert(0, str(repo / "cli"))
sys.dont_write_bytecode = True
import biga_cli  # noqa: E402

# What init says before it asks.
plan = work / "plan"
(plan / "tests").mkdir(parents=True)
(plan / ".gitignore").write_text("")
adds, changes = biga_cli.init_plan(plan)
assert changes == [".gitignore"] and "targets/" in adds and "cmake/" in adds and "tests/" not in adds, (adds, changes)
assert not any(path.startswith("cmake/") and path != "cmake/" for path in adds), adds

# migrate-check counts the sources inside a unity build's files: CMake's, in both
# builds, and one that the project writes itself. Not other generated ones.
unity = work / "unity"
made = unity / ".build/CMakeFiles/a.dir/Unity"
made.mkdir(parents=True)
(unity / ".build/CMakeCache.txt").write_text("")
for name in ("a.cpp", "b.cpp", "c.c", "gen.cpp"):
    (unity / name).write_text("")
(made / "unity_0_cxx.cxx").write_text(
    f'/* generated by CMake */\n\n/* NOLINTNEXTLINE(x) */\n#include "{(unity / "a.cpp").as_posix()}"\n#undef X\n'
    f'#include "{(unity / ".build/made.cpp").as_posix()}"\n')
(unity / ".build/ub_all.cpp").write_text('// Unity Build\n#include "../b.cpp"\n')
(unity / ".build/moc.cpp").write_text('#include "../gen.cpp"\nint x;\n')
(unity / "db.json").write_text(json.dumps([
    {"directory": str(unity / ".build"), "file": str(file), "command": f"c++ -DU -c {file}"}
    for file in (made / "unity_0_cxx.cxx", unity / ".build/ub_all.cpp", unity / ".build/moc.cpp", unity / "c.c")]))
for skip in (None, (unity / ".build").resolve()):
    found = biga_cli.sources(unity / "db.json", skip)
    assert {path.name: defs for path, defs in found.items()} == {"a.cpp": {"U"}, "b.cpp": {"U"}, "c.c": {"U"}}, found

# migrate-check against the old build of another clone: files of one name pair by
# their content, and their definitions are compared.
here, there = work / "here", work / "there"
for root, place in ((here, "targets/{}/init.cpp"), (there, "src/{}/init.cpp")):
    db = []
    for dir in ("net", "db"):
        file = root / place.format(dir if root == here else dir + "_old")
        file.parent.mkdir(parents=True)
        file.write_text(f"int {dir};\n")
        db.append({"directory": str(root / ".build"), "file": str(file), "command": f"c++ {'-DLOST ' if root == there else ''}-c {file}"})
    (root / "compile_commands.json").write_text(json.dumps(db))
    (root / ".build").mkdir()
    (root / ".build/CMakeCache.txt").write_text("")
(here / "cmake/biga/internal").mkdir(parents=True)
(here / "cmake/biga/internal/biga.cmake").write_text("")
out = run("migrate-check", str(there / "compile_commands.json"), cwd=here)
assert "2 sources in both builds" in out and "LOST" in out and "Only" not in out, out

# The standard and the processor's options too: one that all the sources have, once.
flags = {here: "-std=c++23 -mbranch-protection=standard", there: "-std=gnu++17"}
for root in (here, there):
    db = json.loads((root / "compile_commands.json").read_text())
    for i, entry in enumerate(db):
        entry["command"] += f" {flags[root]}{' -msse4.2' if root == there and i == 0 else ''}"
    (root / "compile_commands.json").write_text(json.dumps(db))
out = run("migrate-check", str(there / "compile_commands.json"), cwd=here)
assert "Every C++ source: -std=gnu++17 in the old build, -std=c++23 in the new one" in out and out.count("-std=") == 2, out
assert "net/ (1 sources)" in out and out.count("-msse4.2") == 1 and "branch" not in out, out
cl = {"command": "cl.exe /std:c++17 /DA -std:c++20 /arch:AVX2 -mfoo a.cpp"}
assert biga_cli.flags_of(cl) == {"A", "-std:c++20", "/arch:AVX2"}, biga_cli.flags_of(cl)

# One that CMake leaves out, as it is the compiler's own, is the same standard.
if cc := shutil.which("gcc") or shutil.which("clang"):
    own = biga_cli.default_standard((cc,), True)
    assert re.fullmatch(r"-std=gnu\d\d", own), own
    sides = []
    for name, flags in (("with", own), ("without", ""), ("other", "-std=gnu99")):
        (unity / f"{name}.json").write_text(json.dumps([
            {"directory": str(unity / ".build"), "file": str(unity / "c.c"), "command": f"{Path(cc).as_posix()} {flags} -c c.c"}]))
        sides.append(biga_cli.sources(unity / f"{name}.json", None, standards=True)[(unity / "c.c").resolve()])
    assert sides[0] == sides[1] == {own} and sides[2] == {"-std=gnu99"}, sides
assert biga_cli.default_standard((), True) == biga_cli.default_standard(("no-such-compiler",), False) == ""
assert biga_cli.compiler_of({"command": "ccache /usr/bin/cc -c a.c"}) == ("ccache", "/usr/bin/cc")

url = "https://github.com/me/biga"
for mine, tag, says in (("0.5.1", "v0.6.0", "in 0.x"), ("0.5.1", "v1.0.0", "a major release"), ("1.2.0", "v2.0.0", "a major release"),
                        ("0.5.1", "v0.5.2", ""), ("0.5.1", "v0.4.0", ""), ("1.2.0", "v1.3.0", ""), ("0.5.1", "main", "")):
    biga_cli.VERSION = mine
    note = biga_cli.breaking_note(tag, url + ".git")
    assert (says in note and f"{url}/blob/{tag}/CHANGELOG.md" in note) if says else note == "", f"{mine} to {tag}: '{note}'"
print("cli cases: checked")
