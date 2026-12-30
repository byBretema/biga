# Review: SFML moved to biga

biga 0.18.1, SFML `e4bea24` (3.2.0, in development). Linux only: GCC 13, Clang 18. Nothing in biga was changed
for it. The migrated code is in the private repository `biga-migrations`, `SFML/`.

**Result**: it builds and gives the same test results as the original, without changing a line of SFML's code (only
the tests' includes). The build itself went well. The installed package didn't: as biga generates it, SFML's
users can't use it, static or shared (findings 1 to 4).

## After biga 0.19.0

What changed in biga after this review, checked on SFML itself, which no longer needs its workarounds:

| Finding | Now |
|---|---|
| 1, 2, 3 | Fixed. SFML's own external consumer builds with no edited package: shared, static, and static with system dependencies |
| 4 | `PRIVATE_HEADERS`: the 41 are no longer installed, and `verify_headers` passes (104 headers) |
| 5 | A project's `Export.hpp` stops configure, unless `EXPORTS OWN` keeps it: biga then has no `export.hpp` |
| 6 | Fixed |
| 7 | Warned, by decision: each library needs its own fix, and the documentation has the three ways. Without SFML's two patches, biga says that Vorbis uses the system's Ogg 1.3.5 and libssh2 the system's Mbed TLS 2.28.8 |
| 8 | Fixed: the module runs once. The checks added to `FindVorbis.cmake` and `FindMbedTLS.cmake` are gone |
| 9 | `INCLUDE_PREFIX SFML`, with `Graphics.hpp` above `Graphics/` in the library's directory. No `include/` left |
| 10 | Fixed |
| 11 | `set(BIGA_DEPS_SHARED OFF)`, in place of an option in nine imports |
| 12 | No change: `vendor/` is only for what can't be imported. New projects don't have it |
| 13 | `NO_CTEST`, with `catch_discover_tests` as SFML had it: the 84 tests are back, and only `sf::UdpSocket` fails, as in the original (no IPv6 here) |
| New | Fixed: configuring with `SFML_USE_SYSTEM_DEPS=ON` dropped Vorbis's and Mbed TLS's lines from `cmake/deps.lock`. They are imported in a `foreach` (`Vorbis::${lib}`), which biga couldn't read |
| pkg-config | `biga_setup_export(PKGCONFIG)`. Links shared and static. Static ones are named `sfml-*` too; SFML's own are `sfml-*-s` |

The rest of this page is the review as it was, with biga 0.18.1.

## Findings

### High

1. **`find_package(SFML COMPONENTS Graphics)` fails.** It's how SFML's documentation says to use it. The package
   calls `check_required_components()` but never sets `SFML_Graphics_FOUND`: `it set SFML_FOUND to FALSE`. Affects
   every library made with biga. Without `COMPONENTS` it works.
2. **The package of a static library is broken when one of its dependencies uses another.** biga lists only the
   dependencies the project's own targets name:
   - Vorbis uses Ogg: Ogg was imported and never installed, and Vorbis's package looks for it.
   - libssh2 uses Mbed TLS: it is looked for before Mbed TLS, and fails with `The following imported targets are
     referenced, but are missing: MbedTLS::mbedcrypto`.

   Undone by naming all of them, in the right order, in `PRIVATE_DEPS`. Configure says nothing.
3. **The project's own find modules aren't in the package.** A static SFML asks for `find_dependency(UDev)`, found
   while building with `cmake/Modules/FindUDev.cmake`, which isn't installed: `By not providing "FindUDev.cmake"`.
4. **There are no private headers.** All headers of a library's directory are installed: 41 of SFML's
   internal ones (`GlContext.hpp`, `AudioDevice.hpp`...), some of which include `vendor/` files that aren't
   installed. For the same reason `verify_headers` always fails here (`glad/gl.h: No such file`), so it can't be
   used. `EXCLUDE` is no way out: the other modules use some of them.
5. **`export.hpp` replaces SFML's `Export.hpp` on Windows and macOS**, whose file systems don't tell them apart.
   biga does reject a project's `export.hpp`, but compares with case. Simulated on Linux by writing one over the
   other: SFML doesn't compile (`'SFML_VERSION_MAJOR' was not declared`). Both also define the same macro,
   `SFML_SYSTEM_API`.

### Medium

6. **`biga_find_dependency` accepts a package that wasn't found.** SFML's `FindVorbis.cmake` makes the target even
   when it finds nothing. biga only looks at the target, and says `System -> Vorbis::vorbis` with
   `VORBIS_LIBRARY-NOTFOUND`. It should look at `Vorbis_FOUND` too.
7. **A dependency's `find_package` doesn't see what the project imports.** `docs/dependencies.md` promises one copy
   for `FetchContent` and CPM, not for `find_package`: Vorbis stops at `Could NOT find Ogg` with Ogg just imported.
   With libssh2, configure went through because this machine has another Mbed TLS (2.28). SFML patches both too, so
   nothing was lost, but it is the most common way for one library to look for another.
8. **`biga_find_dependency` runs the find module once per target.** Vorbis has three, and its module can't run
   twice (`add_library cannot create imported target "Ogg::ogg"`). Undone with a guard in the project's modules.
9. **Headers above the modules have no place.** `<SFML/Graphics.hpp>` and `<SFML/Config.hpp>` belong to no library:
   they stay in `include/`, with their own include directory and `install()`. Same as spdlog's finding 2.

### Low

10. The configure log names `libsfml-graphics.a`, and the file is `libsfml-graphics-s.a`: it ignores `<CONFIG>_POSTFIX`.
11. With `BUILD_SHARED_LIBS=ON` all dependencies become shared too, and are installed. It's CMake's own behaviour,
    but SFML ships them inside its libraries: `BUILD_SHARED_LIBS=OFF` had to go in each of the 9 imports.
12. `vendor/` gives only its root: three `#include <vulkan.h>` made `vendor/vulkan/*` move up.
13. 84 tests became 5: `biga_make_test` adds one per executable, SFML used `catch_discover_tests`.

### Out of biga's reach

Android, iOS and macOS frameworks, which SFML supports. The migrated SFML stops there with an error.

## spdlog's findings, again?

| spdlog | In SFML |
|---|---|
| 1. No package inside a plain CMake project | Yes: an app that adds SFML installs only the app |
| 2. Public include paths | Half: `<SFML/Graphics/X.hpp>` is exactly biga's scheme; the headers above aren't (9) |
| 3. `BIGA_CXX_STANDARD` is a minimum | Same cause, no effect: 17 is also the compilers' default |
| 4. Symbols lost to hidden visibility | No: SFML marks everything. No `sf::` function lost |
| 5. `verify_headers` checks nothing | The opposite: it checks too much (4) |
| 6. Tests with arguments | Not needed. The working directory is set with `set_tests_properties` |
| 7. pkg-config | Yes: six files, with SFML's templates |
| 8. `export.hpp` can't be turned off | Yes, and worse (5) |
| 9. Strict warnings | 11 `-Wuseless-cast`, turned off with `BIGA_EXTRA_WARNINGS`. The rest is clean, as errors |

## What went well

- CMake lines, without comments or blank ones: 2654 before, 500 after (not counting `cmake/biga/`, the find modules,
  the documentation and the examples not moved). Part of it is what was dropped: Android, iOS, formatting.
- 9 repositories imported, with patches and one with submodules, plus the same ones from the system. A changed
  patch was fetched again on its own.
- Modules, include paths and `common/` for tests fit without touching code.
- `biga migrate-check`: 216 sources in both; missing, only the tests' `main.cpp`, dropped on purpose.
- The shared libraries no longer export their dependencies' symbols: Network goes from 1621 to 225.

## Checked

| What | Result |
|---|---|
| Tests under Xvfb, shared and static, GCC Release | Same as the original: only `sf::UdpSocket` fails, in both (no IPv6 here) |
| Same, Clang Debug with ASan and UBSan | Same. Leaks only from Mesa's driver |
| Installed headers | All of the original's, plus 46 (4, 5) |
| SFML's own external consumer (`tests/install`): shared, static, static with system dependencies | Builds, **only with `cmake/package.cmake`**, which edits the generated package (1, 3) |
| pkg-config, shared | Links |
| `FetchContent` from plain CMake | Builds and runs |
| X11, DRM, OpenGL ES, system dependencies | Libraries build |
| Examples (Linux ones) | Build (not run) |

Not checked: Windows, macOS and BSD (nothing was built there). Not moved: the documentation, formatting and Mesa
targets, the Cocoa and Android examples, and the NSIS installer's settings.
