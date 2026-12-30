# Review: spdlog moved to biga

biga 0.18.1, spdlog `c8143c8` (1.17.0). Linux only: GCC 13, Clang 18. Nothing in biga was changed for it.
The migrated code is in the private repository `biga-migrations`, `spdlog/`.

**Result**: it builds, its own unit tests pass and the installed package works, without changing a line of C++.
One of its three tests can't pass with biga (finding 1), and three defaults had to be undone by hand
(findings 2 to 4). Following `docs/migrating.md` to the letter breaks every user of the library.

## After biga 0.19.0

What changed in biga after this review, checked on spdlog itself:

| Finding | Now |
|---|---|
| 1 | Fixed: `set(spdlog_INSTALL ON)` installs it whole inside another project, and `spdlog-cmake-tweakme` passes. An fmt that the parent has is used, and not installed again |
| 2 | `INCLUDE_PREFIX`. Not used here: two libraries share all the headers, which would need a third one |
| 3 | Fixed: the compile commands say `-std=c++11` |
| 4, 8 | `EXPORTS ALL`: no `export.hpp`, and every symbol exported. `biga migrate-check` compares two libraries |
| 5 | `verify_headers` says that 109 headers in `include/` aren't checked |
| 6 | `ARGS --order decl` |
| 7 | `biga_setup_export(PKGCONFIG)`. Not used here: spdlog's own files are kept |
| 9 | Open: spdlog's code |

The rest of this page is the review as it was, with biga 0.18.1.

## Findings

### High

1. **Inside a plain CMake project, biga can't install a library's package.** `biga_setup_export()` in a
   subproject installs only what executables load. spdlog's test `spdlog-cmake-tweakme` adds spdlog with
   `add_subdirectory`, installs, and then does `find_package(spdlog)`: `Could not find a package configuration
   file`. spdlog has an option for it (`SPDLOG_INSTALL=ON`). Documented (`docs/subprojects.md`), so it's a
   decision, but a library used by others can't move to biga without losing this.
2. **Public include paths can't be kept.** Headers are always `<project>/<lib>/<path>`: spdlog's users would
   need `<spdlog/spdlog/spdlog.h>`. `LEGACY_INCLUDES` hides it, because it works in the build and not in the
   installed package: the project's own build is green and an external consumer stops at
   `spdlog/spdlog.h: No such file or directory`. The way out was to leave the headers in `include/`, outside
   biga: own `target_include_directories` and `install(DIRECTORY)`. That costs finding 5.
3. **`BIGA_CXX_STANDARD 11` builds as C++17.** It becomes `cxx_std_11`, a minimum, and GCC 13's own default is
   17. The log says `C++ standard -> 11`; the compile commands say `-std=c++17`. The original uses `-std=c++11`.
   A library that promises C++11 can break it and never know. Affects any value below the compiler's default.
   Undone with `set(CMAKE_CXX_STANDARD ...)` after `biga_post_project()`. The user docs don't say it's a minimum.

### Medium

4. **Hidden visibility drops exported symbols silently.** The shared lib lost, among others, `spdlog::swap` and
   the methods of `base_sink<null_mutex>`: a program that links with the original fails with `undefined
   reference`. spdlog's tests don't see it. The fix is documented in `docs/targets.md`, but `docs/migrating.md`
   never mentions visibility, which is where someone would look.
5. **`verify_headers` passes without checking anything.** With the headers in `include/` it compiled one, the
   `export.hpp` biga generates, and none of spdlog's. It should at least say how many it checked.
6. **A test can't have arguments.** spdlog's tests only pass in the order they are written (`--order decl`;
   the original binary fails with `--order rand` too, and plain runs failed here). `biga_make_test` has no way to
   say it: its test is `DISABLED` and another is added by hand with `add_test`.

### Low

7. No pkg-config files. spdlog installs two; kept with its own templates.
8. `export.hpp` and `SPDLOG_SPDLOG_STATIC_DEFINE` are installed though spdlog has its own macro, and the define
   reached the `.pc` file. There is no way to leave them out.
9. `--strict` stops at 2 warnings in spdlog's headers (`-Wundef`). `--warnings baseline` as errors is clean.

### To add to `docs/migrating.md`

Libraries with users of their own (includes, visibility, file names, C++ standard, pkg-config), one set of
headers for two libraries (compiled and header-only), and tests with arguments.

## What went well

- CMake lines, without comments or blank ones: 586 before, about 279 after (not counting `cmake/biga/`).
- Sanitizers, clang-tidy, PCH, PIC and warnings no longer need code of the project (clang-tidy and PCH not run).
- `biga init --force` on the existing project kept its files and said what to merge.
- Two `biga_make_test` in one directory work: the same sources against both libraries, without copies.
- `biga migrate-check`: 37 sources in both builds. No `biga_add_legacy` was needed.

## Checked

| What | Result |
|---|---|
| Unit tests, compiled and header-only, GCC Release | Pass |
| Same, Clang Debug with ASan and UBSan | Pass |
| `spdlog-cmake-tweakme` | **Fails** (finding 1); passes in the original |
| Installed headers | The same, plus `export.hpp` |
| Symbols of the shared lib, without LTO | The same (with LTO, copies of inline functions go) |
| External consumer of the package: static, shared, Debug, external fmt (both kinds), `std::format` | Builds and runs |
| `SPDLOG_NO_EXCEPTIONS`; the benchmarks | Build (not run) |

Build times weren't compared: the machine was busy with other builds.

Not checked: Windows and macOS (nothing was built there), the systemd tests (no libsystemd here), and making the
packages with CPack. Not moved: spdlog's CI, which still passes options that no longer exist
(`SPDLOG_BUILD_TESTS`...), the separate header-only example, the CUDA flag for MSVC, and most of the CPack settings
for RPM and DEB.
