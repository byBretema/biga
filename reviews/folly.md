# Review: Folly moved to biga

biga 0.20.0 (not released yet), Folly `52859f4` (v2026.12.28.00). Linux only: GCC 13 and Clang 18. The nine findings are solved in biga since: [below](#solved).
The migrated code is in the private repository `biga-migrations`, `folly/`.

Folly is Facebook's C++ library: 371 sources in one static library, 1,050 installed headers, and about 290 test programs of
one file each. It was chosen for two things: its CMake declares 867 small libraries, one for each part, and it has more
dependencies than any project before, 9 that biga fetches and 13 that it takes from the system.

**Result**: the 5,422 test cases give the same result: one fails in both, as it needs a user that isn't root, and 2 are skipped. The installed headers are the same, and a program
that uses the installed package builds and runs with the old names and with the new ones. Two bugs of biga showed up: a configure that takes 20 times what it should
(finding 1), and an install that stops (finding 2).

103 `CMakeLists.txt` with 14,661 lines, and 2,958 more in `cmake/`, became 75 files with 483 lines,
and 1,100 in `cmake/`. Most of those are Folly's own: its checks of the system, Visual Studio's flags and the list of old names.

## Findings

### High

1. **Configure takes 157 seconds, and 144 of them are one check of biga's.** With 340 targets and 22 dependencies, the search for
   "a library that brings its own copy of another" (`__biga_own_copies`) compares every pair of libraries that each target
   reaches, again for each target. The tests all reach the same ones. Looking once at each different set gives the same
   result in 8 seconds: tried in a copy of biga. It happens on every configure, so also when a file is added. In a project with
   30 tests it isn't noticed.

### Medium

2. **Everything builds, and then the install stops: `file INSTALL cannot find libevent_extra.a`.** biga builds what a dependency installs,
   even if nothing uses it. To know what that is, it reads the dependency's CMake files, and here it reads two wrong, without noticing:
   - libevent: `install(TARGETS "${LIB_NAME}_${TYPE}")`, in a macro. biga doesn't know either, reads `_`, and takes it for a name. When it
     reads nothing it builds all the dependency's libraries, which is right here too. Checking that the name is a target solves it: tried in
     a copy of biga. Here three lines in the project build them.
   - gflags, shared and static at once: `foreach(opts IN ITEMS "" _nothreads)`. The empty item is lost, so `gflags_shared` is never seen.
3. **Many small libraries in one directory have no place in biga.** Folly declares a library for almost each header or source, 867 of them, so that
   a program links only what it uses. 38 directories have several libraries with sources. biga makes one target for each
   directory, so that would mean 322 directories. Here Folly is one library, and the 867 names are names for it
   in a `.cmake` file of the package. Folly's own CMake does that too in its shared build. What's lost: linking a small part, and
   dependencies for each part.
4. **Assembly files are ignored without a word.** `memcpy.S` and `memset.S` are in the library's directory, and biga doesn't
   look for `.S`, `.s` or `.asm`. The library is made, and the error comes later, in who uses it, as undefined symbols. They go
   by hand with `target_sources`. `.qrc` files had the same problem, until Bitcoin's review.
5. **`biga migrate-check` compares definitions, but no other flags.** Folly's old build uses `-std=gnu++20`, and biga `-std=c++20`.
   The guide says so, and it was missed here all the same: one test didn't compile, and the library did, with other results for `__int128`.
   Folly also gives `-mavx2`, `-msse4.2` or `-mno-avx` to 10 sources. Nothing tells if one is forgotten.

### Low

6. **Programs of one file are only tests or examples.** Folly has 49 benchmarks of one file each. `biga_make_examples` builds them, but says
   "Examples". The names come from the file, so five tests were renamed: `test/ConvTest.cpp` and `chrono/test/ConvTest.cpp` can't
   both be there. The error says it well.
7. **A dependency without install rules gives CMake's error, not biga's.** gflags, lz4 and libevent don't install inside another
   project, or not that target. CMake says `requires target "lz4" that is not in any export set`, at the end and five times. The fix is an
   option of each one (`LZ4_BUNDLED_MODE=OFF`, `GFLAGS_INSTALL_STATIC_LIBS=ON`), which biga could look for, as `biga link` does.
8. **`set(CMAKE_CXX_EXTENSIONS ON)` before `biga_post_project()` is lost, without a warning.** It must go after. The
   guide says it, but the standard and every other option go before.
9. **`verify_headers` fails on `-inl.h` files.** 73 of its 96 failures here. They are the second half of another header, and never compile
   alone: Google's naming, used in many projects. biga already leaves out `.inl`, `.ipp`, `.tpp` and `.tcc`. The other 23 are real: 13 need Python, and 10
   have other reasons. They hide among the 73.

### Solved

| Finding | In biga now |
|---|---|
| 1 | Each different set of libraries is looked at once. Folly configures in 8 seconds. A test counts the commands that biga runs for a project, and for one twice as big |
| 2 | A name that a macro puts together isn't taken for a target, and the empty item of a `foreach` counts. The three lines of the project are gone |
| 3 | The migration guide has the way used here: one library, and the old names in a `.cmake` file. Two libraries in one directory stop configure; before, they built and didn't install |
| 4 | `.S` and `.s` files are compiled if `project()` has `ASM`, and there is a warning if it doesn't. Here `memcpy.S` and `memset.S` come in by themselves. Those of `external/` are for 11 processors and systems, so they are in `EXCLUDE`, and Folly's own CMake chooses |
| 5 | `biga migrate-check` compares `-std` and the processor's options too |
| 6 | `benchmarks/`, with `biga_make_benchmarks` and `biga new <name> --benchmark`. `biga run` warns about one in a debug build |
| 7 | A warning with the dependency's name, the condition that isn't met and the option that would change it. lz4's is right. gflags' is near: it says `INSTALL_STATIC_LIBS`, and it is `GFLAGS_INSTALL_STATIC_LIBS` |
| 8 | Set before `biga_post_project()`, it counts, for the project's own targets only |
| 9 | `verify_headers` leaves out the headers whose name ends in `-inl.h` |

With these changes the generated build of Folly is the same, and it installs the same files.

### Out of biga's reach

- **gflags' package gives its targets without `gflags::`**, unless whoever calls it asks for them. glog and Folly link `gflags::`, so
  the installed package failed in who used it. And inside another project gflags has no `google` namespace. A patch of two lines
  (`cmake/biga/patches/gflags.cmake`) solves both. Another for glog, which looked for gflags in the
  system, and one for snappy, which Folly needs with RTTI.
- glog and libiberty both have a `demangle.h`, and glog's came first. One line puts the right one before.
- Folly names the categories of its log after the path of each file. Five lines tell it about `targets/`, `tests/` and `benchmarks/`.
- **Not carried**: the Python bindings, `memcpy` and `memset` under other names (the same source compiled again), and building
  OpenSSL. The dependencies that Folly's CMake uses only if it finds them are now required.
- 498 test and benchmark files that Folly's CMake doesn't build either (they are for Buck, Facebook's own tool) are in `EXCLUDE` lists.
- Folly's CI and `tool/fbcode_builder`, the scripts that build it with its dependencies, weren't tried.
- A test replaces the system's `fchmod()` with its own. With Folly as a shared library that needs a visible symbol, and biga hides them: one
  line, `CXX_VISIBILITY_PRESET default`, on that test.
- `NotificationQueueTest.UseAfterFork` fails at random when the computer is busy. Four at once, 100 runs: 11 fail in the original, 20 in biga.

## What went well

- No source of Folly changed: 3,000 files moved, and not one line of C++ is different. `INCLUDE_PREFIX folly` keeps `#include <folly/...>`.
- `biga migrate-check` found four files that the migration had left out: three tests and a benchmark.
- The nine dependencies that biga fetches are installed with Folly, and its package finds them. With Folly's own install, a program stops
  at `find_package(folly)` if `fmt` isn't installed too.
- The old names, `Folly::folly` and `Folly::folly_<part>`, are one `.cmake` file next to the package, loaded by itself.
- One test of three files takes `biga_make_tests` and one `target_sources`.

## Checked

| | Folly's CMake | biga |
|---|---|---|
| Sources of `libfolly`, their `-D` and processor flags | 371 | the same |
| Test cases, without two programs that are another one compiled twice | 5,340: 1 fails, 2 skipped | the same |
| `HazptrTest`, 82 cases, each on its own (together they hang, in both) | pass | pass |
| Benchmarks | 49 build | 50 build; the last one needs `fast_float`, which Folly's CMake didn't find |
| Installed headers | 1,050 | the same |
| A program with `find_package(folly)`: `Folly::folly`, `Folly::folly_io_async_async_base`, `folly::folly` | | builds and runs |
| The same program with `pkg-config libfolly` | its `.pc` has `-lfmt::fmt`, which no linker takes | builds and runs |
| Folly as a shared library | not built | the same tests pass, and the program runs |
| Folly with `add_subdirectory` in a plain CMake project | not built | builds, runs and installs |
| Clang 18 | 3 tests don't compile | the same 3; the other 282 programs give the same results |
| Clean build of the library, 4 cores, no cache | 187 s | 183 s (each measured once) |
| Configure, the second time | 7 s | 157 s; 8 s with finding 1 solved |
| `verify_headers` | | 96 headers fail (finding 9) |

Everything was built with the copy of biga that had finding 1 solved. With biga as it was, the generated build is the same.

## Not checked

Windows and macOS: their code is there (`FollyCompilerMSVC.cmake`, other sources), but wasn't built. ARM, and its assembly files. Sanitizers. Running the benchmarks.
