#!/usr/bin/env python3
"""Real, popular libraries through biga, as a user has them (CONTRIBUTING.md
"Real libraries"). Not in ctest nor CI: it needs the network and takes minutes.

    just test_real [<name>...]         # python3 tests/real_libs.py [<name>...]
    just test_real fmt curl@curl-8_11_0
    just test_real --cache             # with BIGA_DEPS_CACHE, its dir .build/real/cache

Each one: biga init, biga add (its latest release, or the version after @), a lib
that has it in its headers, biga install, then a plain CMake project that finds the
package, builds and runs. The latest release on purpose: a library that changes
how it installs is what this finds. One dir per library in .build/real/<name>,
with a log.txt; only the fetched sources are kept between runs."""
import argparse
import concurrent.futures
import json
import os
import re
import shutil
import subprocess
import sys
import threading
import time
from pathlib import Path

REPO = Path(__file__).resolve().parent.parent
OUT = REPO / ".build/real"
BIN = OUT / "venv" / ("Scripts" if os.name == "nt" else "bin")
BIGA = BIN / ("biga.exe" if os.name == "nt" else "biga")  # this checkout's, not the installed one

# name: (what biga add takes, or --conan <requirement> <what biga add --system takes>
#        [<Conan option>...], target in DEPS, include, an int expression that is 0,
#        the OPTIONS it doesn't configure without: biga link finds the install ones).
# Those that aren't installed, or need a package that isn't, are skipped (--no-skip: fail).
LIBS = {
    "fmt": ("fmtlib/fmt", "fmt::fmt", "fmt/format.h", 'fmt::format("{}", 42) != "42"', ""),
    "spdlog": ("gabime/spdlog", "spdlog::spdlog", "spdlog/spdlog.h", "SPDLOG_VER_MAJOR < 1", ""),
    "json": ("nlohmann/json", "nlohmann_json::nlohmann_json", "nlohmann/json.hpp",
             'nlohmann::json::parse("[1,2]").size() != 2', ""),
    "eigen": ("gl:libeigen/eigen", "Eigen3::Eigen", "Eigen/Dense", "Eigen::Vector3d(1, 2, 2).norm() != 3", ""),
    "glm": ("g-truc/glm", "glm::glm", "glm/glm.hpp", "glm::dot(glm::vec2(1, 2), glm::vec2(2, 1)) != 4.0f", ""),
    "zlib": ("madler/zlib", "ZLIB::ZLIB", "zlib.h", "zlibVersion()[0] != ZLIB_VERSION[0]", ""),
    "libpng": ("pnggroup/libpng", "libpng::png_shared", "png.h",
               "png_access_version_number() != PNG_LIBPNG_VER", ""),
    "curl": ("curl/curl", "CURL::libcurl", "curl/curl.h",
             "curl_version_info(CURLVERSION_NOW)->version_num != LIBCURL_VERSION_NUM",
             "CURL_USE_LIBPSL=OFF CURL_USE_LIBSSH2=OFF"),
    "mbedtls": ("Mbed-TLS/mbedtls@v3.6.2", "MbedTLS::mbedtls", "mbedtls/ssl.h",
                "[] { mbedtls_ssl_config c; mbedtls_ssl_config_init(&c); mbedtls_ssl_config_free(&c); return 0; }()", ""),
    "abseil": ("abseil/abseil-cpp", "absl::strings", "absl/strings/str_cat.h",
               'absl::StrCat("a", 1) != "a1"', ""),
    "yaml-cpp": ("jbeder/yaml-cpp", "yaml-cpp::yaml-cpp", "yaml-cpp/yaml.h",
                 'YAML::Load("[1, 2]").size() != 2', ""),
    "pugixml": ("zeux/pugixml", "pugixml::pugixml", "pugixml.hpp",
                '!pugi::xml_document().load_string("<a/>")', ""),
    "sdl": ("libsdl-org/SDL", "SDL3::SDL3", "SDL3/SDL.h", "SDL_GetVersion() != SDL_VERSION",
            "SDL_X11=OFF SDL_WAYLAND=OFF SDL_UNIX_CONSOLE_BUILD=ON"),
    "cli11": ("CLIUtils/CLI11", "CLI11::CLI11", "CLI/CLI.hpp", 'CLI::App("a").get_description() != "a"', ""),
    "stb": ("nothings/stb@master", "stb::stb", "stb_easy_font.h", "stb_easy_font_height(const_cast<char*>(\"\")) != 0", ""),
    "raylib": ("raysan5/raylib", "raylib::raylib", "raylib.h", "Vector2{1, 0}.x != 1 || GetRandomValue(1, 1) != 1",
               # No window: its desktop needs X11's headers. That mode doesn't build with MSVC.
               "PLATFORM=Memory" if sys.platform == "linux" else ""),
    "flatbuffers": ("google/flatbuffers", "FlatBuffers::FlatBuffers", "flatbuffers/flatbuffers.h",
                    "flatbuffers::FlatBufferBuilder().GetSize() != 0", ""),
    "magic_enum": ("Neargye/magic_enum", "magic_enum::magic_enum", "magic_enum/magic_enum.hpp",
                   "[] { enum class E { a, b }; return magic_enum::enum_count<E>() != 2; }()", ""),
    "stduuid": ("mariusbancila/stduuid --include-dir include", "stduuid::stduuid", "uuid.h", "!uuids::uuid().is_nil()", ""),
    # SOURCE_SUBDIR, which biga add writes; its program, which it installs through a macro.
    "expat": ("libexpat/libexpat", "expat::expat", "expat.h", "XML_ExpatVersionInfo().major != XML_MAJOR_VERSION", ""),
    "lz4": ("lz4/lz4", "LZ4::lz4", "lz4.h", "LZ4_versionNumber() != LZ4_VERSION_NUMBER",
            "LZ4_BUNDLED_MODE=OFF LZ4_BUILD_CLI=OFF"),
    "sqlitecpp": ("SRombauts/SQLiteCpp", "SQLiteCpp::SQLiteCpp", "SQLiteCpp/SQLiteCpp.h",
                  "SQLite::getLibVersionNumber() < 3000000", ""),
    "openssl-system": ("--system OpenSSL::SSL", "OpenSSL::SSL", "openssl/ssl.h",
                       "OPENSSL_VERSION_MAJOR < 1", ""),
    "boost-system": ("--system Boost::filesystem", "Boost::filesystem", "boost/filesystem.hpp",
                     'boost::filesystem::path("/a/b").filename() != "b"', ""),
    "glfw-system": ("--system glfw3", "glfw", "GLFW/glfw3.h", "glfwGetVersionString() == nullptr", ""),
    "qt-system": ("--system Qt6::Network", "Qt6::Network", "QtNetwork/QHostAddress",
                  'QHostAddress("1.2.3.4").isNull()', ""),
    "fmt-conan": ("--conan fmt/[>=11] fmt", "fmt::fmt", "fmt/format.h", 'fmt::format("{}", 42) != "42"', ""),
    "fmt-conan-shared": ("--conan fmt/[>=11] fmt fmt/*:shared=True", "fmt::fmt", "fmt/format.h",
                         'fmt::format("{}", 42) != "42"', ""),
    "openssl-conan": ("--conan openssl/[~3] OpenSSL::SSL", "OpenSSL::SSL", "openssl/ssl.h",
                      "[] { SSL_CTX* c = SSL_CTX_new(TLS_method()); SSL_CTX_free(c); return c == nullptr; }()", ""),
    "boost-conan": ("--conan boost/[>=1.83] Boost::filesystem", "Boost::filesystem", "boost/filesystem.hpp",
                    'boost::filesystem::path("/a/b").filename() != "b"', ""),
}
CONAN = threading.Lock()  # its cache takes one conan at a time


class Failed(Exception):
    pass


def check(name, jobs, cache=False):
    """'ok', or why it was skipped; raises Failed with the end of the log."""
    name, _, version = name.partition("@")
    source, target, include, wrong, options = LIBS[name]
    system = source.startswith("--system")
    conan = source.split()[1:] if source.startswith("--conan") else None
    if conan and not shutil.which("conan"):
        return "skipped, not installed: conan"
    if version:
        source = f"{source.partition('@')[0]}@{version}"
    work = OUT / name
    shutil.rmtree(work, ignore_errors=True)
    work.mkdir(parents=True)
    log = work / "log.txt"
    env = {**os.environ, "BIGA_DIR": (REPO / "framework").as_posix(), "BIGA_DEPS_DIR": (OUT / "deps").as_posix(),
           "CMAKE_BUILD_PARALLEL_LEVEL": str(jobs)}
    if cache:
        env.update(BIGA_DEPS_CACHE="ON", BIGA_DEPS_CACHE_DIR=(OUT / "cache").as_posix())
    if not system:
        env.pop("CMAKE_PREFIX_PATH", None)

    def end():
        lines = log.read_text(encoding="utf-8", errors="replace").splitlines()
        # Other jobs, or the rest of a configure, go on after the error: it can be far from the end.
        errors = [i for i, line in enumerate(lines[:-25]) if re.search(r"\b(error|fatal)\b.*:|CMake Error", line, re.I)][-10:]
        shown = sorted({j for i in errors for j in range(i, min(i + 6, len(lines) - 25))})
        return "\n".join([*(lines[i] for i in shown), "...", *lines[-25:]])

    def run(*command, cwd, may_fail=False):
        with log.open("a", encoding="utf-8") as out:
            out.write(f"\n$ {' '.join(map(str, command))}\n")
            out.flush()
            rc = subprocess.run([str(c) for c in command], cwd=cwd, env=env, stdin=subprocess.DEVNULL,
                                stdout=out, stderr=subprocess.STDOUT).returncode
        if rc and not may_fail:
            raise Failed(f"exit {rc}: {' '.join(map(str, command))}\n{end()}")
        return rc

    def biga(*args, **kw):
        return run(BIGA, *args, **kw)

    biga("init", "own", cwd=work)
    own = work / "own"
    biga("new", "--lib", "wrap", cwd=own)
    toolchain = []
    if conan:  # as docs/dependencies.md says, "Conan 2"
        requirement, package, *settings = conan
        source, system = f"--system {package}", True
        (own / "conanfile.txt").write_text(
            f"[requires]\n{requirement}\n\n[generators]\nCMakeDeps\nCMakeToolchain\n", encoding="utf-8")
        with CONAN:
            run("conan", "profile", "detect", "--exist-ok", cwd=own)
            run("conan", "install", ".", "--output-folder=.build/conan", "--build=missing", "-s", "build_type=Debug",
                "-c", "tools.cmake.cmaketoolchain:generator=Ninja", "-c", "tools.cmake.cmaketoolchain:user_presets=",
                *(a for s in settings for a in ("-o", s)),
                "--deployer=runtime_deploy", f"--deployer-folder={work / 'runtime'}", cwd=own)
        (own / "CMakeUserPresets.json").write_text(json.dumps({"version": 8, "include": ["CMakePresets.json"], "configurePresets": [
            {"name": "with-conan", "inherits": "debug",
             "toolchainFile": "${sourceDir}/.build/conan/conan_toolchain.cmake"}]}), encoding="utf-8")
        biga("build", "--preset", "with-conan", cwd=own)
        toolchain = ["-D", f"CMAKE_TOOLCHAIN_FILE={(own / '.build/conan/conan_toolchain.cmake').as_posix()}"]
    deps = own / "cmake/biga/deps.cmake"
    failed = biga("add", *source.split(), *([] if system or name == "stb" else ["--target", target]),
                *(["--keep"] if options else []), cwd=own, may_fail=True)
    if failed:
        text = log.read_text(encoding="utf-8", errors="replace")
        needs = re.search(r"packages it needs aren't installed: (.*?)\. Install", text)
        if "CMake finds no package" in text:
            return "skipped, not installed"
        if needs:
            return f"skipped, it needs {needs[1]}"
        raise Failed(f"biga add failed\n{end()}")
    if options:
        text = deps.read_text(encoding="utf-8")
        text, kept = re.subn(r"# OPTIONS( +)<NAME>=<value>", lambda m: f"OPTIONS{m[1]}{options}", text)
        if not kept:  # biga's own, not the comment's example
            text, kept = re.subn(r"(?m)^(  OPTIONS +[^\n]+)", rf"\1 {options}", text)
        if not kept:  # it configures here without them
            end = text.rindex(")")
            text = f"{text[:end]}  OPTIONS {options}\n)\n"
        deps.write_text(text, encoding="utf-8")
    biga("link", target, "wrap", cwd=own)
    (own / "targets/wrap/wrap.hpp").write_text(
        f"#pragma once\n#include <own/wrap/export.hpp>\n#include <{include}>\nOWN_WRAP_API int wrap();\n",
        encoding="utf-8")
    (own / "targets/wrap/wrap.cpp").write_text(
        f'#include "wrap.hpp"\nint wrap() {{ return ({wrong}) ? 1 : 0; }}\n', encoding="utf-8")
    if conan:  # in the project too: on Windows, biga puts the package's DLLs beside it
        biga("new", "app", cwd=own)
        biga("link", target, "app", cwd=own)
        (own / "targets/app/main.cpp").write_text(
            f"#include <{include}>\nint main() {{ return ({wrong}) ? 1 : 0; }}\n", encoding="utf-8")
        biga("run", "app", cwd=own)
    biga("install", cwd=own)
    if cache:
        biga("tree", cwd=own)
        # What its package leaves in the CMake cache must not make another build.
        repo = LIBS[name][0].rpartition("/")[2].partition("@")[0].removesuffix(".git")
        before = set((OUT / "cache/pkg").glob(f"{repo}-*"))
        biga("config", cwd=own)
        if set((OUT / "cache/pkg").glob(f"{repo}-*")) != before:
            raise Failed("configuring again built it again")

    use = work / "use"
    use.mkdir()
    (use / "CMakeLists.txt").write_text(f"""cmake_minimum_required(VERSION 3.28)
project(use LANGUAGES C CXX)
set(CMAKE_CXX_STANDARD 23)
find_package(own REQUIRED)
add_executable(use main.cpp)
target_link_libraries(use PRIVATE own::wrap)
""", encoding="utf-8")
    (use / "main.cpp").write_text(
        f"#include <own/wrap/wrap.hpp>\nint main() {{ return wrap() + (({wrong}) ? 2 : 0); }}\n", encoding="utf-8")
    prefix = own / ".install" / ("with-conan" if conan else "debug")
    env["PATH"] = f"{prefix / 'bin'}{os.pathsep}{env['PATH']}"
    if conan:  # what its shared libraries need to run, as its conanrun script does
        dirs = str(work / "runtime")
        for var in ("PATH", "LD_LIBRARY_PATH", "DYLD_LIBRARY_PATH"):
            env[var] = os.pathsep.join(filter(None, [dirs, env.get(var)]))
    run("cmake", "-S", use, "-B", use / "build", "-G", "Ninja", "-D", "CMAKE_BUILD_TYPE=Debug",
        "-D", f"CMAKE_PREFIX_PATH={prefix.as_posix()}", *toolchain, cwd=use)
    leaked = [f for f in (prefix / "lib/cmake/own").glob("*.cmake")
              if (OUT / "deps").as_posix() in f.read_text(encoding="utf-8")]
    leaked += [f for pattern in ("*.cmake", "*.pc") for f in prefix.rglob(pattern)
               if (OUT / "cache").as_posix() in f.read_text(encoding="utf-8", errors="replace")]
    if leaked:
        raise Failed(f"the package points at the sources, or at the cache: {leaked}")
    run("cmake", "--build", use / "build", cwd=use)
    run(use / "build" / ("use.exe" if os.name == "nt" else "use"), cwd=use)
    text = log.read_text(encoding="utf-8", errors="replace")
    mode = re.search(r"^[|`├└].*  (cached|built here: .*)$", text, re.M) if cache else None
    return (f"[{mode[1]}] " if mode else "") + \
        next((re.split(" (?:to|in) cmake", line)[0] for line in text.splitlines() if line.startswith(("Added ", "Left "))), "") + \
        (" (with warnings: see the log)" if "CMake Warning" in text else "")


def main():
    sys.stdout.reconfigure(errors="replace")  # a log's characters, in Windows' code page
    parser = argparse.ArgumentParser(description="Real libraries through biga: add, install, use from plain CMake.")
    parser.add_argument("names", nargs="*", metavar="<name>[@<version>]", help=f"default all: {', '.join(LIBS)}")
    parser.add_argument("-j", type=int, default=2, help="libraries at once (default 2)")
    parser.add_argument("--cache", action="store_true", help="with BIGA_DEPS_CACHE, from an empty cache")
    parser.add_argument("--no-skip", action="store_true", help="one that isn't installed fails, where all should be")
    args = parser.parse_args()
    unknown = [n for n in args.names if n.partition("@")[0] not in LIBS]
    if unknown:
        parser.error(f"unknown {', '.join(unknown)}; there are {', '.join(LIBS)}")
    names = args.names or list(LIBS)
    if not BIGA.is_file():
        subprocess.run([sys.executable, "-m", "venv", str(OUT / "venv")], check=True)
        subprocess.run([str(BIN / "python"), "-m", "pip", "install", "-q", "--disable-pip-version-check",
                        "-e", str(REPO)], check=True)
    jobs = max(1, (os.cpu_count() or 2) // args.j)
    failed, skipped = [], []
    if args.cache:
        shutil.rmtree(OUT / "cache", ignore_errors=True)

    def one(name):
        start = time.monotonic()
        try:
            result, ok = check(name, jobs, args.cache), True
        except Failed as error:
            result, ok = str(error), False
        return name, ok, result, time.monotonic() - start

    with concurrent.futures.ThreadPoolExecutor(args.j) as pool:
        for future in concurrent.futures.as_completed([pool.submit(one, n) for n in names]):
            name, ok, result, seconds = future.result()
            if result.startswith("skipped"):
                ok = not args.no_skip
                if ok:
                    skipped.append(name)
            print(f"{'FAIL' if not ok else 'skip' if name in skipped else 'ok  '} {name:15} {seconds:4.0f}s  {result}", flush=True)
            if not ok:
                failed.append(name)
    fine = len(names) - len(failed) - len(skipped)
    print(f"\n{fine} of {len(names)} fine" + (f"; skipped: {', '.join(skipped)}" if skipped else "") + (f"; failed: {', '.join(failed)}" if failed else "")
          + f". Logs: {OUT}/<name>/log.txt")
    return bool(failed)


if __name__ == "__main__":
    sys.exit(main())
