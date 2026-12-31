# Review: Drogon moved to biga

biga 0.19.0 (`8540894`, in development), Drogon `5f833c2` (1.9.14 and later). Linux only: GCC 13. Nothing in biga
was changed for it. The migrated code is in the private repository `biga-migrations`, `drogon/`.

**Result**: it builds and passes all of the original's tests, with PostgreSQL, MariaDB and Redis running, without
changing a line of Drogon's library or its program (only the tests' includes). Six of its dependencies are now
fetched, instead of installed by hand. Its package needed one thing biga has no place for (finding 3), and two
findings are plain bugs of biga (1 and 2).

## After the review

What changed in biga for it, in 0.19.0 too, checked on Drogon itself:

| Finding | Now |
|---|---|
| 1 | Fixed: only what an installed target loads is installed. The tests use `biga_runtime_files` |
| 2 | Fixed |
| 3 | Fixed: what `install(FILES)` puts next to the package is loaded by `find_package(Drogon)` |
| 4 | Fixed: headers in the compiler's own directories aren't a dependency's |
| 5 | `COMPONENTS` in the import. zlib's shared library isn't built anymore |
| 6 | Fixed: `drogon_ctl`. Two programs with one name stop configure |
| 7, 8 | Documented: the error and its two ways out; sources that two programs share |
| 9 | Fixed: Brotli's libraries go in Drogon's package. The patch is gone |
| 10 | `biga_make_manual_test`: built, listed apart, run with `biga run`. No warnings |
| 11 | Fixed: `version.h` and `exports.h` are installed as any header, and `config.h` is in `PRIVATE_HEADERS` |
| 12 | Fixed: of a dependency's `share/doc/`, only licenses are installed |

The rest of this page is the review as it was.

## Findings

### High

1. **What a test needs at run time is installed.** `biga_runtime_files()` in a directory of `tests/` copies the files
   next to the test, and also installs them in `bin/`: `biga install` and `biga package` shipped eleven files of
   Drogon's integration test, with `server.key`, a private key. Tests themselves aren't installed, so their files
   shouldn't be. Undone with a `POST_BUILD` copy.
2. **`INTERNALS_OF` a library with `windows:` or `linux:` in its `DEPS` breaks the build.** Configure says nothing,
   and then nothing builds: `ninja: error: build.ninja:10131: bad $-escape`. biga passes the library's links on without
   evaluating them. Seen in a project of two files too.
3. **The package has no place for the project's own CMake functions.** `find_package(Drogon)` gives
   `drogon_create_views()`, which compiles its HTML templates. Its users call it, and so does every project that
   `drogon_ctl create project` writes. Undone by adding two `include()` to the `DrogonConfig.cmake` biga wrote, after
   `biga_setup_export()`: it works, but nothing says it always will. Qt, Protobuf and gRPC packages do the same thing.

### Medium

4. **`verify_headers` blames a system package for the C library's headers.** Drogon's `FindSQLite3.cmake` gives
   `/usr/include` as its include directory. biga then takes `assert.h`, `string.h` and `stdio.h` for SQLite's, and fails
   with 7 errors such as `CacheMap.h includes assert.h, of SQLite3_lib, which is in PRIVATE_DEPS`. Many find modules do
   the same.
5. **A package can ask for a dependency in a way that fails.** With only zlib's static library built, the project
   builds, and `find_package(Drogon)` stops: `Target ZLIB::ZLIB not created [...] specify COMPONENTS static`. zlib 1.4
   wants the kind as a component, and biga writes `find_dependency(ZLIB 1.4)`. Undone by building the shared one too,
   which is then installed for nothing.
6. **Inside another project, installed programs change name.** With `Drogon_INSTALL=ON`, `drogon_ctl` is installed as
   `Drogon_drogon_ctl`. The prefix is there so that targets don't clash, but whoever asks for the whole project
   expects its programs' names. This is part of `<project>_INSTALL`, which is new in 0.19.0.
7. **Hidden symbols again** (spdlog's finding 4). Drogon has its own macro, but on Linux nobody noticed that
   `orm::SqlError` lacks it, because the original hides nothing. With `EXPORTS OWN` the shared library builds, and two
   tests don't link: `undefined reference to typeinfo for drogon::orm::SqlError`. Undone with
   `CXX_VISIBILITY_PRESET default`. `EXPORTS OWN` could mention it, or be the way to say it.

### Low

8. Two programs can't share source files: `_drogon_ctl` writes code that `drogon_ctl` compiles, and four files are in
   both. The second one takes them with `target_sources()`. A library doesn't fit, as those classes register
   themselves and a static one would lose them.
9. Brotli installs its libraries without a CMake package, so a static library that uses it can't be installed:
   `requires target "brotlidec" that is not in any export set`. A patch of two lines solves it. The documentation
   explains the message for libraries that turn their install rules off, not for this case.
10. Programs that need a server or a database aren't for `ctest`. With `biga_make_test(... NO_CTEST)` each one gives a
    warning (14 here). `biga_make_exe(... NO_INSTALL)` in `tests/` works, and isn't documented for this.
11. Generated headers that users include (`version.h`, `exports.h`) need an `install()` of their own.
12. zlib's documentation is installed in `share/doc/Drogon/zlib/`, 7 files, one of them a PDF.

### Out of biga's reach

Drogon's own, found by moving it:

- `UploadFile.h` and `utils/monitoring/Gauge.h` don't compile on their own: `verify_headers` says so, and it's right.
- Its `-Wall -Wextra -Werror` is never applied to it on Linux: the `if()` reads `CMAKE_PLATFORM_NAME`, which doesn't
  exist.
- `CookieSameSite` and `SessionRotationInvalidatesOldId` use the same port, so `ctest -j` fails or hangs at times. Here
  they have a `RESOURCE_LOCK`.
- `examples/prometheus_example` and `examples/redis_cache` don't compile with GCC 13, in the original either.

## spdlog's and SFML's findings, again?

| Finding | In Drogon |
|---|---|
| Package inside a plain CMake project | Works with `Drogon_INSTALL=ON`, but for the programs' names (6) |
| Public include paths | `INCLUDE_PREFIX drogon`: `<drogon/orm/Mapper.h>` is as it was |
| Private headers | `PRIVATE_HEADERS lib orm_lib nosql_lib`. None is installed |
| Own export macro | `EXPORTS OWN`, with finding 7 |
| The project's find modules in the package | They are there, and the package finds the three databases and UUID with them |
| Dependencies that become shared with the library | `BIGA_DEPS_SHARED OFF`, except trantor and jsoncpp, which are in Drogon's headers |
| Strict warnings | Thousands, most of them in public headers. `BIGA_WARNINGS baseline` and one flag off leave about thirty |

## What went well

- CMake lines, without comments or blank ones: 1664 before, 620 after (not counting `cmake/biga/`, the find modules and
  the examples that are projects of their own).
- `biga add` wrote four of the seven imports with nothing else to say, and listed the names to choose from in the
  other three.
- The same 902 functions of Drogon in the static library. `biga migrate-check`: no source missing.
- `biga` followed the options changed halfway, and said which.
- Changing `DROGON_USE_SYSTEM_DEPS` leaves `cmake/deps.lock` as it was.

## Checked

| What | Result |
|---|---|
| Unit tests, static, C++17, Release | 138 of 138. The original has 211: these, 69 of trantor's own, and 4 of a find module no longer needed |
| Same, shared, C++20 | 147 of 147, with the coroutine ones |
| Same, static, C++20, Debug with ASan and UBSan | 143 of 143 (the other 4 weren't built) |
| `test.sh`: server and client, twice, and a project made by `drogon_ctl` against the installed package | Passes in the three |
| PostgreSQL, MariaDB, SQLite and Redis tests (7 programs) | Pass, static and shared. `db_test` with ASan passes only without leak detection: the leaks weren't compared with the original's |
| Installed files | All of the original's but the 12 examples; plus 4 headers that Drogon's list forgets (`QueryBuilder.h`...) |
| `find_package(Drogon)` from `simple_reverse_proxy`, `tests/model_generation` and a program with a view | Build and run |
| Inside a plain CMake project, with `Drogon_INSTALL=ON` | Builds, runs and installs (6) |
| Everything from the system but trantor (`DROGON_USE_SYSTEM_DEPS`) | 138 of 138 and `test.sh`. The program uses the system's six libraries |

Not checked: Windows, macOS, Clang, Boost's UUID, and Coz. Not moved: the Docker files, the Conan file, `build.sh` and
the workflows. Build times weren't compared.
