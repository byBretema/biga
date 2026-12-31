"""python keeps.py <biga> <dir>
What the user has isn't lost, with made-up repos in <dir>:
- biga add writes in cmake/biga/deps.cmake as it is then, and takes only its own lines back;
- biga clean --deps leaves the checkouts with changes, and a re-fetch stops at them,
  commits and files that git's config hides too;
- a dep whose configure fails leaves no BUILD_SHARED_LIBS for the others;
- a file of both line endings keeps them; an option isn't written inside a comment;
- a SHARED dep without install rules is installed with what links it."""
import os
import shutil
import subprocess
import sys
from pathlib import Path

biga, work = sys.argv[1], Path(sys.argv[2])
repo = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(repo / "cli"))
import biga_cli  # noqa: E402

shutil.rmtree(work, onerror=lambda f, path, _: (os.chmod(path, 0o700), f(path))) if work.exists() else None
work.mkdir(parents=True)
env = {k: v for k, v in os.environ.items() if not k.startswith(("BIGA_", "GIT_"))}
env.update(BIGA_DIR=(repo / "framework").as_posix(), BIGA_DEPS_CACHE="OFF", GIT_AUTHOR_NAME="me", GIT_AUTHOR_EMAIL="me@localhost",
           GIT_COMMITTER_NAME="me", GIT_COMMITTER_EMAIL="me@localhost")


def run(*command, cwd, fails=False):
    done = subprocess.run(command, cwd=cwd, env=env, text=True, stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                          encoding="utf-8", errors="replace", stdin=subprocess.DEVNULL)
    assert (done.returncode != 0) == fails, f"{command} in {cwd}: {done.returncode}\n{done.stdout}"
    return " ".join(done.stdout.split())


def library(name, more="", kind=""):
    where = work / "repos" / name
    (where / "include").mkdir(parents=True)
    (where / "include" / f"{name}.hpp").write_text(f"#pragma once\nint {name}();\n")
    (where / f"{name}.cpp").write_text(f"int {name}() {{ return 42; }}\n")
    (where / "CMakeLists.txt").write_text(f"""cmake_minimum_required(VERSION 3.20)
project({name} LANGUAGES CXX)
{more}
add_library({name} {kind} {name}.cpp)
set_target_properties({name} PROPERTIES WINDOWS_EXPORT_ALL_SYMBOLS ON)
target_include_directories({name} PUBLIC $<BUILD_INTERFACE:${{CMAKE_CURRENT_SOURCE_DIR}}/include>)
""")
    for args in (["init", "-q"], ["add", "-A"], ["commit", "-qm", "one"], ["tag", "v1"], ["commit", "-qm", "two", "--allow-empty"],
                 ["tag", "v2"]):
        run("git", "-c", "commit.gpgsign=false", "-c", "tag.gpgsign=false", *args, cwd=where)
    return where.as_uri()


def project(name):
    run(biga, "init", name, cwd=work)
    run(biga, "new", "app", cwd=work / name)
    return work / name


# Its configure edits the project's deps.cmake, as someone would meanwhile.
note = 'file(APPEND "${CMAKE_SOURCE_DIR}/cmake/biga/deps.cmake" "# mine\\n")'
good = library("good", note)
bad = library("bad", note + '\nif(NOT DEFINED ENV{__BIGA_PROBE_DEP})\n  message(FATAL_ERROR "no")\nendif()\n')
adding = project("adding")
deps = adding / "cmake/biga/deps.cmake"
before = deps.read_text()
run(biga, "add", good + "@v1", cwd=adding)
text = deps.read_text()
assert text.count("# mine") == 2 and "biga_import_dependency(good::good" in text, text
run(biga, "add", bad + "@v1", cwd=adding, fails=True)
after = deps.read_text()
assert "bad::bad" not in after and after.startswith(text) and after.count("# mine") > 2, after

# Changes in .deps/.
plain = library("plain")
other = library("other")
kept = project("kept")
imports = "".join(f"biga_import_dependency({n}::{n} REPOSITORY {u} TAG v1 INCLUDE_DIR include)\n" for n, u in (("plain", plain), ("other", other)))
deps = kept / "cmake/biga/deps.cmake"
deps.write_text(imports)
run(biga, "config", cwd=kept)
checkout = next((kept / ".deps").glob("*plain-src"))
run("git", "config", "status.showUntrackedFiles", "no", cwd=checkout)
(checkout / "new.cpp").write_text("int x;\n")
out = run(biga, "clean", "--deps", cwd=kept)
assert checkout.name in out and (checkout / "new.cpp").is_file(), out
assert [d.name for d in (kept / ".deps").glob("*-src")] == [checkout.name]
run(biga, "config", cwd=kept)
deps.write_text(imports.replace("v1", "v2"))
assert "new.cpp" in run(biga, "config", cwd=kept, fails=True)
run("git", "add", "-A", cwd=checkout)
run("git", "-c", "commit.gpgsign=false", "commit", "-qm", "my fix", cwd=checkout)
assert "my fix" in run(biga, "config", cwd=kept, fails=True)
assert "my fix" in run("git", "log", cwd=checkout)
assert checkout.name in run(biga, "clean", "--deps", cwd=kept)
run("git", "reset", "-q", "--hard", "biga-base", cwd=checkout)
run(biga, "clean", "--deps", cwd=kept)
assert not (kept / ".deps").exists()

# A dep that stops in the middle.
stops = library("stops", 'option(BUILD_SHARED_LIBS "" ON)\noption(STOPS_X "" ON)\nmessage(FATAL_ERROR "no")')
left = project("left")
deps = left / "cmake/biga/deps.cmake"
was = deps.read_text()
deps.write_text(was + f"biga_import_dependency(stops::stops REPOSITORY {stops} TAG v1)\n")
run(biga, "config", cwd=left, fails=True)
deps.write_text(was)
run(biga, "config", cwd=left)
cache = next((left / ".build").glob("*/CMakeCache.txt")).read_text()
assert "\nBUILD_SHARED_LIBS:" not in cache and "STOPS_X:" not in cache, "left in the cache"

# Text.
file = work / "mixed.txt"
file.write_bytes(b"one\r\ntwo\nthree\r\n")
biga_cli.write_text(file, "one\ntwo\nnew\nthree\n")
assert file.read_bytes() == b"one\r\ntwo\nnew\r\nthree\r\n", file.read_bytes()
file.write_bytes(b"\xef\xbb\xbfa\r\nb\r\n")
biga_cli.write_text(file, "a\nc\n")
assert file.read_bytes() == b"\xef\xbb\xbfa\r\nc\r\n"
call = 'biga_import_dependency(a::a\n  GITHUB a/a\n  TAG    v1 #[[ one\n  two ]]\n)\n'
got = biga_cli.with_option(call, "a::a", "A=ON")
assert "]]\n  OPTIONS A=ON" in got, got
call = 'biga_import_dependency(a::a\n  GITHUB a/a\n  TAG    v1 # one\n)\n'
assert "# one\n  OPTIONS A=ON" in biga_cli.with_option(call, "a::a", "A=ON")

# A SHARED dep that installs nothing, used inside a SHARED library.
hidden = library("hidden", kind="SHARED")
ships = project("ships")
run(biga, "new", "core", "--lib", cwd=ships)
(ships / "cmake/biga/deps.cmake").write_text(f"biga_import_dependency(hidden::hidden REPOSITORY {hidden} TAG v1 INCLUDE_DIR include)\n")
(ships / "projects/core/CMakeLists.txt").write_text("biga_make_lib(core SHARED PRIVATE_DEPS hidden::hidden)\n")
(ships / "projects/core/core.cpp").write_text('#include "core.hpp"\n#include <hidden.hpp>\nint core::answer() { return hidden(); }\n')
(ships / "projects/core/core.hpp").write_text('#pragma once\n#include "ships/core/export.hpp"\nnamespace core { SHIPS_CORE_API int answer(); }\n')
(ships / "projects/app/CMakeLists.txt").write_text("biga_make_exe(app DEPS ships::core)\n")
(ships / "projects/app/main.cpp").write_text("#include <ships/core/core.hpp>\nint main() { return core::answer() == 42 ? 0 : 1; }\n")
run(biga, "install", cwd=ships)
moved = work / "moved"
shutil.move(ships / ".install", moved)
shutil.rmtree(ships / ".build", onerror=lambda f, path, _: (os.chmod(path, 0o700), f(path)))
app = next(f for f in moved.rglob("app*") if f.stem == "app" and f.parent.name == "bin")
subprocess.run([str(app)], check=True, env=env)
print("keeps: nothing lost")
