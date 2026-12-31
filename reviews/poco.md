# Review: POCO moved to biga

biga 0.19.0, POCO `484d8c4` (1.15.4, in development). Linux only: GCC 13, Clang 18. Nothing in biga was changed for it.
The migrated code is in the private repository `biga-migrations`, `poco/`.

POCO is 47 libraries (one is a C++20 module), 8 programs, about 90 examples, 45 test runners and 30 fuzzers.

**Result**: it builds and gives the same test results as the original. No library source was changed: only nine paths in
the tests, which had the old directories. The installed headers are the same 1,100 files, less the ones of other systems. The one serious
problem is again in the installed package (finding 1).

323 CMake files with 11,000 lines became 192 files with 3,500, and eleven dependencies no longer have a copy
in the repository (406,000 lines less of C and C++).

## After the review

What changed in biga for it, in 0.20.0, checked on POCO itself. None is open.

| Finding | Now |
|---|---|
| 1 | Fixed: `COMPONENTS Foundation` searches only for what `Foundation` needs |
| 2 | Fixed: it warns only if the library uses what it found. Both warnings are gone |
| 3 | Fixed: a library whose headers are all made in the build needs no `INCLUDE_DIR`, as pcre2 in another project. POCO keeps it for pcre2's internal tables, in `src`. libharu keeps its patch: its target declares no directory |
| 4 | Fixed: `SOURCE_SUBDIR expat`, which `biga add` finds and writes. The patch is gone |
| 5 | Fixed: `VERSION` does nothing in a STATIC library |
| 6 | Not changed: `INCLUDE_PREFIX` is for published libraries. `LEGACY_INCLUDES` is for this |
| 7 | Fixed: `biga migrate-check` compares the definitions too |
| 8 | Fixed |
| 9 | Fixed: where there's code already, `biga init` doesn't add it |
| 10 | Nothing to add: a MODULE doesn't need `EXPORTS`, as the code's own macro works. The error says so now |
| 11 | A mistake of the migration: those headers go in `ONLY_WINDOWS` and `EXCLUDE`. Now `biga` says it when the check fails, and the docs too |

`projects/` is now `targets/` in biga. The migrated code still has the old name, as it uses 0.19.0.

The rest of this page is the review as it was, but for finding 11.

## Findings

### High

1. **`find_package(Poco COMPONENTS Foundation)` asks for the system packages of every library.** The package has one
   `find_dependency` list for all: OpenSSL, MySQL, PostgreSQL and ODBC. Who only wants `Foundation` must have the four, or
   configure fails. With POCO's own package it doesn't. It affects any biga project with several libraries when
   only some use a system package. SFML had the same list, but its libraries need nearly all of it.

### Medium

2. **"Uses the system's ZLIB" when it doesn't.** The warning says that a program will have two copies of zlib. Twice here,
   both wrong:
   - pcre2 searches for ZLIB only for `pcre2grep`, which isn't built. The library links no zlib.
   - libharu is patched to use the project's zlib, and links it. The warning comes from `ZLIB_INCLUDE_DIR`, which pcre2's
     search left in the cache.

   It names a risk that isn't there, and the only way to silence it is one more patch.
3. **`INCLUDE_DIR` can't name a directory of the build.** pcre2 and libharu make a header while they configure
   (`pcre2.h`, `hpdf_config.h`). biga only accepts a directory of the repository. pcre2 got `src`, where the header isn't
   (its target adds the right one). libharu needed a patch.
4. **A dependency whose `CMakeLists.txt` isn't at its root needs a patch.** expat has it in `expat/`. So do zstd and lz4,
   in `build/cmake/`. `FetchContent` has `SOURCE_SUBDIR` for it.
5. **`VERSION` is an error in a STATIC library.** POCO is shared or static by an option, as many projects are:
   the kind has to carry it (`set(POCO_KIND SHARED VERSION 124)`). Ignoring it in a static library would be enough.
6. **A library that isn't installed can't keep its include paths.** `INCLUDE_PREFIX` is only for installed ones. The tests'
   `CppUnit/TestCase.h` and `Poco/Data/Test/...` had to use `LEGACY_INCLUDES`, which warns in every configure and
   can't be solved without changing about 1,350 includes.
7. **`biga migrate-check` doesn't compare definitions.** It compares which files are compiled. A definition lost on the way
   (`POCO_HAVE_SENDFILE`) left out one test of 1,202, with all green. A script of 20 lines over the two
   `compile_commands.json` found it.

### Low

8. `windows:wepoll::wepoll` warns on Linux that there's no such target, when the import is inside `if(WIN32)`.
9. `biga init` adds its `.clang-format` to a project that has its own style. Deleted by hand.
10. A MODULE library can't have `EXPORTS`, and its file goes to `bin/`, without version. `mod_poco` was a SHARED library with
    one, but it needs symbols that only Apache has, and `UNDEFINED_OK` is only for MODULE.
11. `verify_headers` compiled the headers of other systems (`Mutex_WIN32.h`, `Thread_VX.h`), and 29 failed on Linux.
    Nothing said that `ONLY_WINDOWS` and `EXCLUDE` are for headers too. With them, three are left. `TypeList.h` has an
    `#error` on purpose if it's included alone. The other two are real mistakes of POCO: `Net/SocketDefs.h` and
    `Net/SingleSocketPoller.h` don't compile alone. On Linux, the headers of other systems are no longer installed.

### Out of biga's reach

- Android, iOS and Emscripten, which POCO supports. Not carried.
- POCO makes one package for each library too (`find_package(PocoFoundation)`). biga makes one, with components.
- With `POCO_UNBUNDLED`, pcre2 is still POCO's copy: `Poco::Unicode` reads its internal tables.
- sqlite3, sqlite-vec and 7zip stay in the tree, inside the library that uses each: they are amalgamations, or have POCO's fixes.

## What went well

- All 47 libraries fit `biga_make_lib` with `EXPORTS OWN` and `INCLUDE_PREFIX .`, most of them in two lines.
- The package works from any directory: the same small program runs with biga's install and not with POCO's
  (`libPocoCrypto.so.124: cannot open shared object file`), whose libraries have no path to find each other.
- The static package brings its own dependencies: zlib, pcre2, expat and the rest are found with nothing else to do.
- The internal symbols are hidden. `Foundation` exports 6,515 symbols, before 8,624; its file is 21 % smaller.
- biga's errors said what to do each time: `VERSION`, `INCLUDE_DIR`, `NO_INSTALL`, `EXPORTS`.
- C++20 modules with their partitions needed nothing special: 31 files in one library, and a program that imports it.

## Checked

| | POCO's CMake | biga |
|---|---|---|
| Tests, default options (37) | 32 pass | the same 32 |
| `Net`, without network | 1,202 tests, 4 errors | the same 4 |
| `NetSSL` | 210 tests, 55 fail | the same 55 |
| MySQL, PostgreSQL, ODBC | fail: no server here | the same |
| Names of the tests in each runner | | the same |
| Optional libraries: SSH, 7zip, PDF, MCP, AI, XSD validator | pass | pass |
| MCP over HTTP | not run | pass |
| Sources compiled, definitions of each one | | the same, but for dependencies |
| Clean build of `Foundation` and `Net`, no cache | 104 s | 108 s; 120 s with LTO, biga's default in Release |
| Program that uses the installed package | shared | shared and static |
| Clang 18: C++20 module, 27 fuzzers | not run | build; four fuzzers and the module's example run |
| `verify_headers` | | three headers of POCO fail (finding 11) |

`Net` runs without network because with this container's it doesn't end in 400 s, in either of them.

## Not checked

Windows and macOS. `mod_poco` in an Apache (it builds). The database libraries against a server. `POCO_UNBUNDLED`. The
C++20 module's own test runner. Strict warnings: POCO isn't ready for them, so it uses `baseline`.

