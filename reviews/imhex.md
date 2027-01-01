# Review: ImHex moved to biga

biga 0.19.0 (`83c957c`, in development), ImHex `6e03e05` (1.39.0.WIP). Linux only: GCC 14.
Nothing in biga was changed for it. The migrated code is in the private repository `biga-migrations`, `imhex/`.

**Result**: it builds, gives the same results as the original in its 101 tests, the interface ones included, and once installed
it starts and loads its 11 plugins. Its C++ code didn't change, only two includes. Its 3,500 lines of CMake are now 830. Its 14 git
submodules, and three of the libraries it had copied, are now lines in `cmake/biga/deps.cmake`. Its kit for writing
plugins outside ImHex went from a copy of 32 MB of sources to biga's package and one small file.
biga made two mistakes without a word (findings 1 and 2). Both changed what the program does, and only a test and
starting the program showed them.

## After the review

What changed in biga for it, in 0.19.0 too, checked on ImHex itself. None is open.

| Finding | Now |
|---|---|
| 1 | Fixed: the objects go in each target with the library in its `DEPS`, and configure says so. The two `target_sources` are gone |
| 2 | Documented: what changes, how to find it, and how to turn extensions on for one target or for all |
| 3 | Fixed: it doesn't link. `UNDEFINED_OK` is for plugins that use symbols of the program |
| 4 | Fixed: one built in `bin/plugins/` is installed there. The symbolic links are gone |
| 5 | Fixed: with several directories in the target, it takes them. It asks only if biga installs the headers |
| 6 | Fixed: it counts whoever links the library, for it and what it uses of its own repository |
| 7 | Fixed: several names in one import, and a later one takes `TAG`, `PATCH` and `SUBMODULES` from the first |
| 8 | Fixed: PatternLanguage's package isn't taken for CLI11's, and yours asks for CLI11's if it needs it |
| 9 | Fixed: `INCLUDE_PREFIX .` |
| 10 | Fixed |

Done later, in the migration only:

- ImGui is a dependency: its version 1.93.1 (docking) and a patch of 2,000 lines with ImHex's changes, in place of a
  copy of 83,875 lines. It installs the same headers.
- Unity build and precompiled headers, as options. biga needed no change. From scratch, 4 cores, no compiler cache, GCC 14:
  531 s as it is, 361 s with unity build, 592 s with precompiled headers.
- The tests give the same results in the three. `CommandLineOpenFile` fails now and then when several run at once, seen only
  with the two options; the interface test stopped once in 4 runs, without a known cause.

The rest of this page is the review as it was.

## Findings

### High

1. **A dependency made of loose objects isn't linked, and biga doesn't say so.** Some libraries are
   `add_library(x OBJECT ...)`. CMake gives their objects only to who links them directly, and biga puts a target of its
   own in between, so nothing arrives. The import says `From fetch`, and the headers work. ImHex has three:
   PatternLanguage's `libpl` and `plcli`, and Capstone's `capstone`, the name anyone would write (its real library is
   `capstone_static`). In a SHARED library, the link fails with hundreds of undefined symbols. In a `MODULE`, it
   doesn't fail (finding 3): the disassembler was built, installed, and never loaded, with every test passing. The way
   out is `target_sources(... $<TARGET_OBJECTS:libpl>)`, by hand. biga knows the kind of each target when it imports
   it: it could link the objects itself, or stop and explain.
2. **biga turns the compiler's extensions off, and a program can change.** It builds with `-std=c++23`, and CMake by
   itself with `-std=gnu++23`. In ImHex, `std::signed_integral<__int128>` is true only with the second, so
   `encodeSleb128(0x7F)` returned wrong bytes. It compiled without a warning; one test saw it. The way out is
   `set(CMAKE_CXX_EXTENSIONS ON)` after `biga_post_project()`. No page of the documentation says any of this, and
   `docs/migrating.md` should. The default is a good one for new projects.

### Medium

3. **A `MODULE` with a missing symbol builds.** biga links SHARED libraries with `--no-undefined`, so a missing one
   stops the link. `MODULE` ones go without it: a plugin can use symbols of the program that loads it. But many don't,
   and then the error comes out when a user opens the program. Here all of them pass with it, added by hand.
4. **A SHARED library is always installed in `lib/`.** biga follows the output directory of a `MODULE` when it installs
   it (`bin/plugins/`), and not that of a SHARED one. ImHex has two plugins that others link, `fonts` and `ui`, and it
   looks for them in `plugins/` like the rest. Undone with two symbolic links, which don't work on Windows.
5. **It asks for `INCLUDE_DIR` when the library already says its directories.** HashLibPlus declares 14, and PatternLanguage
   two. biga stops with `couldn't infer INCLUDE_DIR, its target declares several`. Any of them will do as an answer,
   because the target brings the rest: a question whose answer changes nothing. It could go on with what the target says.

### Low

6. `DUPLICATE_OK` counts only for who links the library through biga. `fmt` and `libwolv` have it, and they still are in
   the warning about copies in several libraries, because PatternLanguage and Disassembler link them too.
7. To use three targets of one repository, it is imported three times, and `SUBMODULES` and `PATCH` must be in all of
   them, or biga warns that it ignores the later ones. The documentation says that the options go in the first import only.
   For `OPTIONS` that works.
8. A dependency with `install(TARGETS)` and no CMake package goes in the project's package, which works well. It stops
   working if a third library inside it has a package: with CLI11 in PatternLanguage's `external/`, biga takes that package for
   PatternLanguage's. CMake's error is about export sets, and names neither.
9. `INCLUDE_PREFIX` has no way to say "none". ImHex's plugins include `<hex.hpp>` and `<imgui.h>`, which are above any prefix, so
   those are added and installed by hand. One of its libraries had four top directories, now four libraries.
10. A typo: `found no a library file nettle nor the header nettle/sha2.h`.

### What biga did well

- **The plugin kit.** A plugin of others, made from ImHex's template, compiles with `find_package(ImHex)` against what
  biga installs, and ImHex loads it. The original installs the sources of its libraries, and every plugin builds them again.
- **The warning about copies was right.** GLFW was in `libimhex`, in the program and in a plugin, each with its own state: the
  window opened by one doesn't exist for another. biga named the three before building anything, with the solution:
  `OPTIONS BUILD_SHARED_LIBS=ON`.
- **`PATCH` for what has no CMake.** YARA, miniaudio 0.11.21 and Boost.Regex without the rest of Boost are files of 10 to 30
  lines. Before, they were copies, or submodules with their CMake apart.
- **No git submodules.** Upstream stops when somebody clones without `--recursive`. Here nothing is needed. One of the submodules
  has another inside, on a server this machine can't reach: `SUBMODULES OFF` and a patch of two lines take that file from the system.
- **Plugins.** `MODULE` libraries of a project's own function, each with its files embedded, are lines such as
  `imhex_plugin(DEPS ImHex::ui edlib::edlib)`.
- One lock file has the commit of each dependency, and the licenses of 18 are installed. The original installed only its own.

### Out of biga's reach

- The test `Project/ImportLegacy` fails as root, which can write in any file.
- ImHex's changes to ImGui, ImPlot and others are in copies it keeps. They stay in `vendor/`, built by six plain
  CMake lines. That is right: they aren't dependencies.

## The earlier projects' findings, again?

| Finding | In ImHex |
|---|---|
| Public include paths | Kept with `INCLUDE_PREFIX` in seven libraries, except for finding 9 |
| Find modules | None needed for magic, libssh2, zstd, LZ4 and Nettle: `LIBRARY` and `HEADER` do it. Ten of its eleven are gone |
| Tests with their own list of cases | `NO_CTEST`, and one function of four lines |
| Installed `.cmake` files of the project | `install(FILES)` next to the package, and `find_package(ImHex)` loads it |
| `cmake/biga/` | ImHex has its own `cmake/`, and nothing got mixed |

## What was checked

- Release: 101 tests, against the original's on the same machine. 97 pass in both, and the same 4 fail in both: 3 ask ImHex's
  server, which this machine can't reach, and one fails as root. One of the 101 is the interface: 56 cases in a virtual
  screen (Xvfb). They all pass with nothing else running; with the machine busy, a few fail at random, in the original too.
- ASan and UBSan: the same results in the 101, without one report.
- With Nettle instead of Mbed TLS: ImHex's library, the YARA plugin and the algorithms' 18 tests. Without tests, updater and
  one plugin: configure only.
- The original's own files, 331, are all compiled. Its installed files are all there. The plugins are in `bin/plugins/`, and not in
  `lib/imhex/plugins/`: ImHex looks in both. The rest is new: GLFW's library, and the package.
- The installed program, started: 11 plugins loaded. A plugin made from the template: compiled and loaded.
- Moved, but never run: Windows and its installer, macOS, the .NET part of the script plugin.
- Not moved: the web version, and what the original does to its macOS application after installing it (Homebrew's
  libraries, signing, the patterns inside). Its unity builds and precompiled headers neither.
