# Configuration

How to choose a build type and a compiler, turn checks on, and change biga's
defaults.

## Presets and checks

A preset is a build type: `debug`, `profile` (optimized, with debug info) or
`release`. Checks go on top of any of them:

```sh
biga build --release          # another preset (also --profile, --preset <name>)
biga build --asan --ubsan     # sanitizers on
biga build                    # same preset, same checks: biga remembers them
biga build --no-asan          # one of them off
biga build --fresh            # start again from the defaults
```

Each preset builds in `.build/<preset>/`. Checks stay on in that directory until you
change them or use `--fresh`. If biga refuses a combination of sanitizers, that directory
keeps the ones it had.

| Flag | Option | Default | |
|---|---|---|---|
| `--strict` | `BIGA_WARNINGS_AS_ERRORS` | `OFF` | Warnings are errors. |
| `--warnings <level>` | `BIGA_WARNINGS` | `strict` | `baseline`: only `-Wall -Wextra -Wpedantic` (`/W4`), for code not ready for `strict`. In C, without `-Wpedantic`. |
| `--asan` | `BIGA_ENABLE_ASAN` | `OFF` | Out-of-bounds access, use after free, leaks on Linux. |
| `--ubsan` | `BIGA_ENABLE_UBSAN` | `OFF` | Undefined behaviour: overflow, bad casts, null access. |
| `--tsan` | `BIGA_ENABLE_TSAN` | `OFF` | Data races. 5 to 15 times slower. |
| `--msan` | `BIGA_ENABLE_MSAN` | `OFF` | Reads of uninitialized memory. Clang only. |
| `--lsan` | `BIGA_ENABLE_LSAN` | `OFF` | Leaks only, cheap. |
| `--hardening` | `BIGA_ENABLE_HARDENING` | `ON` | Stops on memory bugs: [Hardening](#hardening). |
| `--stl-assertions` | `BIGA_ENABLE_STL_ASSERTIONS` | `OFF` | Standard library bounds checks outside Debug too. |
| `--tidy` | `BIGA_USE_CLANG_TIDY` | `OFF` | clang-tidy while building: [Static analysis](#static-analysis). |
| `--lto` | `BIGA_USE_LTO` | `ON` | [LTO](targets.md#lto) in release and profile. |
| `--pch` | `BIGA_USE_PCH` | `OFF` | [Precompiled headers](targets.md#precompiled-headers). |
| `--deps-cache` | `BIGA_DEPS_CACHE` | `OFF` | [Dependencies built once per machine](dependencies.md#build-dependencies-once). |
| `--deps-warnings` | `BIGA_DEPS_WARNINGS` | `OFF` | Warnings and messages of your dependencies. |
| `--locked` | `BIGA_DEPS_LOCKED` | `OFF` | Stops if a dependency isn't in the [lock file](dependencies.md#lock-file), for CI. |
| `--offline` | `BIGA_DEPS_OFFLINE` | `OFF` | [Fetches nothing](dependencies.md#without-network). |

`--no-<flag>` turns one off: `biga build --no-lto`.

`config`, `build`, `run`, `test`, `install`, `package` and `coverage` take these
flags, and also:

| Flag | |
|---|---|
| `-j <jobs>` | Parallel jobs, as a count or a percentage of the cores. The default is `80%`, or `BIGA_JOBS` from the environment. |
| `-k` | Go on after errors, to see them all. Not for `config` and `coverage`. |

What goes after `--` is for the tool biga runs:

```sh
biga build -- -v                             # Ninja
biga test -- --output-junit junit.xml        # ctest
biga run app -- --input data.txt             # your program
```

With a single executable in the project, `biga run` needs no name.

With plain CMake, use the options:

```sh
cmake --preset debug -D BIGA_ENABLE_ASAN=ON
```

## Options

Set these with `-D`, in a preset, or [as your project's default](#customizing). The
checks above are options too.

| Option | Default | |
|---|---|---|
| `BIGA_COMPILER_CACHE` | `auto` | `auto`, `ccache`, `sccache` or `none`: [Compiler cache](#compiler-cache). |
| `BIGA_LINKER` | `auto` | `auto`, `default`, `wild`, `mold` or `lld`: [Linker](#linker). |
| `BIGA_USE_COMPILE_COMMANDS` | `ON` | Writes `compile_commands.json` in the project root. |
| `BIGA_ENABLE_COVERAGE` | `OFF` | Adds the `coverage` target: [Coverage](#coverage). |
| `BIGA_DEPS_DIR` | `.deps/` | Where dependencies are fetched. Also from the environment. |
| `BIGA_DEPS_BUILD_TYPE` | your build type | Build type of the dependencies: [Deps build as your project](dependencies.md#deps-build-as-your-project). |
| `BIGA_DEPS_SHARED` | none | `ON` or `OFF`: all dependencies shared or static. [Shared or static](dependencies.md#shared-or-static). |
| `BIGA_DEPS_MIRROR` | none | Other servers to fetch from: [Mirrors](dependencies.md#mirrors). Also from the environment. |
| `BIGA_DEPS_CACHE` | `OFF`, or `$BIGA_DEPS_CACHE` in a new build directory | Build dependencies once per machine: [Build dependencies once](dependencies.md#build-dependencies-once). |
| `BIGA_DEPS_CACHE_DIR` | `$BIGA_DEPS_CACHE_DIR`, or `~/.biga/cache` | Where they are kept. |
| `BIGA_DEPS_ONE_COPY` | `ON` | A dependency that downloads a library you import gets yours: [Two versions of one dependency](dependencies.md#two-versions-of-one-dependency). |
| `BIGA_INSTALL_LICENSES` | `ON` | Installs the [licenses of your dependencies](install.md#licenses-of-the-dependencies). |
| `<project>_INSTALL` | `OFF` inside another project | Installs the project whole with its parent: [Installing it with the parent](subprojects.md#installing-it-with-the-parent). |
| `<project>_INSTALL_DEPS` | `ON` | `OFF`: its package looks for the dependencies, and doesn't install them. |
| `BIGA_DEPS_LOCK` | `cmake/biga/deps.lock` | The [lock file](dependencies.md#lock-file). Empty: none. |
| `BIGA_MSVC_ENV` | `ON` | Windows: finds [Visual Studio's compiler environment](#visual-studios-compiler-environment). |
| `BIGA_DIR` | none | A biga `framework/` directory to use. Also from the environment. |
| `BIGA_GIT_REPOSITORY`, `BIGA_GIT_TAG` | biga's repo and release | Where biga is fetched from: [Which biga a project loads](project.md#which-biga-a-project-loads). |

clangd and other tools find `compile_commands.json` without setup. Each build updates
it, of one target too, so it has the flags of the preset you last built. It lists
only your sources.

If you configure with plain `cmake -B build` and give no build type, biga uses the
same one as `profile`. With MSVC and clang-cl it is Debug, which is CMake's own
default.

## Choosing the compiler

```sh
biga build --clang             # in .build/debug-clang/
biga test --gcc --release      # in .build/release-gcc/
biga build --msvc              # Windows only
```

Each compiler has its own build directory, so switching between them rebuilds
nothing. biga keeps using the last one. `--release`, `--profile` and
`--preset debug` without a compiler flag go back to the default one.

Without these flags, CMake chooses: `CC` and `CXX` from the environment, or else the
system's default.

- `--clang` means `clang-cl` on Windows. If it isn't on `PATH`, biga takes Visual
  Studio's, from its "C++ Clang tools" component.
- If `clang++` or `g++` isn't on `PATH`, biga takes the newest one with a version in its
  name (`clang++-19`, `g++-14`). On macOS, `--gcc` needs one of these, because `g++`
  there is Apple's Clang.
- The flag adds a preset such as `debug-clang` to `CMakeUserPresets.json`, which git
  ignores. `cmake --preset debug-clang` and your IDE can use it too. If you already
  have a preset with that name, biga uses yours.

## Personal presets

Settings only you need, such as a Qt directory, a compiler or a biga checkout, go in
your own presets:

```sh
biga user-preset ana
biga build --preset ana
```

`biga user-preset ana` writes two files:

- `cmake/biga/user_presets/ana.json`, with an `ana` preset based on `debug`. Commit it, so
  you have it on every machine.
- `CMakeUserPresets.json`, which includes the first one. Git ignores it. On another
  machine, run `biga user-preset ana` again to create it.

Then edit your file. For example:

```json
{
  "version": 8,
  "include": ["../../../CMakePresets.json"],
  "configurePresets": [
    { "name": "ana", "inherits": "debug",
      "cacheVariables": { "BIGA_DIR": "/home/ana/src/biga/framework" } },
    { "name": "ana-asan", "inherits": "debug",
      "cacheVariables": { "BIGA_ENABLE_ASAN": "ON", "BIGA_ENABLE_UBSAN": "ON" } },
    { "name": "ana-qt", "inherits": "debug",
      "cacheVariables": { "CMAKE_PREFIX_PATH": "C:/Qt/6.12.1/msvc2022_64" } }
  ]
}
```

- Start preset names with yours. Two included files can't have a preset with the same
  name.
- Paths can use `$env{HOME}` and `${sourceDir}`.
- Each preset has its own build directory, so one per Qt version or compiler lets you
  switch without rebuilding.
- `biga build` and `biga test` need only the configure preset. For
  `cmake --build --preset` and some IDEs, add a build and a test preset too, like the
  ones `biga user-preset` writes for `ana`.

## Customizing

You change biga from your project, never by editing `cmake/biga/internal/`. Most settings go in the
root `CMakeLists.txt`, before `biga_post_project()`:

```cmake
biga_pre_project(BIGA_VERSION x.y)
project(myproj VERSION 0.1.0 DESCRIPTION "")

set(BIGA_CXX_STANDARD 20)        # default: 23
set(BIGA_WARNINGS baseline)      # this project's default for a biga option
set(BIGA_EXTRA_WARNINGS -Wno-shadow)

biga_post_project()
```

| What | Where |
|---|---|
| `BIGA_CXX_STANDARD`: the C++ standard your targets compile with. A target whose dependency needs a newer one uses that. For a newer one in one target, `set_target_properties(${BIGA_TARGET} PROPERTIES CXX_STANDARD 23)` after its `biga_make_*` | Before `biga_post_project()`. |
| Your default for a `BIGA_*` option | Before `biga_post_project()`. `-D` and `biga` flags still win. Set later, it has no effect, and configure warns. |
| `BIGA_EXTRA_WARNINGS`: flags added after biga's, so they can also turn one off | Before the targets it is for: in the root, or in one target's `CMakeLists.txt` before its `biga_make_*`. |
| `CMAKE_RUNTIME_OUTPUT_DIRECTORY`, `CMAKE_LIBRARY_OUTPUT_DIRECTORY`, `CMAKE_ARCHIVE_OUTPUT_DIRECTORY` | Before `biga_post_project()`. |
| `CMAKE_INSTALL_RPATH`, `CMAKE_BUILD_RPATH` | Before `biga_post_project()`. |
| Variables a `find_package` needs | At the top of `cmake/biga/deps.cmake`. |
| Other CMake variables biga sets, such as `CMAKE_CXX_VISIBILITY_PRESET` | After `biga_post_project()`. For LTO, use [biga's own settings](targets.md#lto). |
| `CMAKE_CXX_EXTENSIONS`: the compiler's extensions to C++, off by default: [Compiler extensions](migrating.md#compiler-extensions) | Before or after `biga_post_project()`. |
| `CPACK_*` | Before `biga_setup_export()`. |
| One target | After its `biga_make_*`, with [`${BIGA_TARGET}`](targets.md#changing-a-target-further). |

`biga_post_project()` runs `cmake/biga/deps.cmake`. Variables you set there also reach
`targets/`.

### When a default changes

If you change a default in `CMakeLists.txt`, or a new biga changes one, existing build
directories follow it. A value you set with `-D` or a flag stays. Configure prints a
warning with both:

```
biga <old> -> <new>, option defaults changed for this build dir:
  BIGA_USE_PCH -> 'ON' (its default changed from 'OFF': followed)
  BIGA_USE_LTO -> 'OFF' (yours, kept: its default is now 'ON': -D BIGA_USE_LTO=ON follows it)
```

### Output directories

Executables and DLLs go to `<build>/bin`, and libraries to `<build>/lib`. It is the
same layout as when installed, so an app that looks for files next to its executable
finds them in both. To move one target:

```cmake
set_target_properties(${BIGA_TARGET} PROPERTIES RUNTIME_OUTPUT_DIRECTORY ${CMAKE_BINARY_DIR}/tools)
```

## Sanitizers

Sanitizers find bugs while your program runs. They check your targets, not your
dependencies: see
[what that misses](dependencies.md#sanitizers-and-dependencies).

| | Compilers | Can't be combined with |
|---|---|---|
| ASan | All | TSan, MSan |
| UBSan | GCC, Clang, clang-cl | |
| TSan | GCC, Clang | ASan, MSan, LSan |
| MSan | Clang | ASan, TSan, LSan |
| LSan | GCC, Clang | TSan, MSan |

Configure stops if the compiler can't do what you ask.

- **TSan** may stop at startup with "unexpected memory mapping" on recent Linux
  kernels. Run `sudo sysctl vm.mmap_rnd_bits=28`, or start the program with
  `setarch -R <exe>`.
- **MSan** gives false positives for memory written by dependencies and the standard
  library.
- **LSan** is already part of ASan on Linux.
- **ASan on Windows** needs its DLL. biga copies it next to each executable.
- **ASan with clang-cl** builds everything with the release runtime (`/MD`), even in
  Debug, because it doesn't work with the debug one.

## Hardening

Hardening makes a memory bug stop the program with a message, such as
`*** buffer overflow detected ***`, instead of running on with bad data. It costs 0
to 3%, and Linux distributions build their packages with the same flags. It is on by
default. `biga build --no-hardening` turns it off.

With GCC and Clang, biga adds what the compiler supports from:

- Stack protection: `-fstack-protector-strong`, `-fstack-clash-protection`.
- Control-flow protection: `-fcf-protection` (x86), `-mbranch-protection=standard`
  (ARM64).
- Read-only relocations on Linux: `-z relro -z now`.
- `_FORTIFY_SOURCE` in optimized builds without sanitizers.
- Standard library checks in Debug, such as the bounds of `operator[]`.
  `--stl-assertions` turns them on in every build.

MSVC already does the equivalent by default.

**Your own flags win.** If your project sets one of these, in any way
(`add_compile_options`, `target_compile_options`, `CMAKE_CXX_FLAGS`, a definition), the compiler
uses yours, and biga keeps the others. The configure log says it:

```
-- Hardening -> the project's -fstack-protector-all, over biga's
```

| To | |
|---|---|
| Turn it all off | `biga build --no-hardening`, or `set(BIGA_ENABLE_HARDENING OFF)` before `biga_post_project()` |
| Check the standard library in every build, not only in Debug | `biga build --stl-assertions`, or `set(BIGA_ENABLE_STL_ASSERTIONS ON)` in the same place |
| Change one flag for all your targets | `add_compile_options(-fstack-protector-all)` after `biga_post_project()` |
| Change one flag for one target | `target_compile_options(${BIGA_TARGET} PRIVATE -fno-stack-protector)` after its `biga_make_*` |

## Formatting

```sh
biga fmt            # clang-format over targets/, tests/, examples/ and benchmarks/
biga fmt --check    # fails on unformatted files (CI)
```

The style is in `.clang-format`. Its `# clang-format-version: <version>` line says
which clang-format to use, because each one formats a little differently. biga warns
about another version, and stops if yours has an older major version.

biga looks for `clang-format-<major>`, then `clang-format`, then the newest
`clang-format-<n>`. `CLANG_FORMAT=<path>` in the environment picks one.

## Static analysis

```sh
biga build --tidy             # clang-tidy on each of your files as it compiles
biga build --tidy --strict    # its findings are errors (CI)
```

The checks are in `.clang-tidy`. Only your code in `targets/`, `tests/` and
`examples/` is checked. Builds are slower while it is on.

To ignore a finding, add `// NOLINT(<check>)` to its line.

biga looks for the `clang-tidy-<n>` of your Clang version, then `clang-tidy`, then the
newest `clang-tidy-<n>`. `CLANG_TIDY=<path>` in the environment picks one.

## Coverage

```sh
biga coverage                 # with your default compiler
biga coverage --clang         # or --gcc, --msvc: in .build/coverage-clang/
```

It builds in `.build/coverage/`, runs the tests, and prints which lines of your
executables and libraries they ran. The HTML report is
`.build/coverage/coverage/html/index.html`. It uses the `debug` preset, whichever you use
for the rest.

| Compiler | Tool to install |
|---|---|
| Clang, clang-cl | `llvm-cov`, `llvm-profdata` and the runtime (`libclang-rt-<n>-dev` in Debian and Ubuntu), of the same version |
| Apple's Clang | None: Xcode has them |
| GCC | [gcovr](https://gcovr.com) 8.4+: `pip install gcovr` |
| MSVC | [OpenCppCoverage](https://github.com/OpenCppCoverage/OpenCppCoverage): `choco install opencppcoverage` |

With Clang, an executable that no test runs is missing from the report.

With plain CMake, configure with `-D BIGA_ENABLE_COVERAGE=ON`, then
`cmake --build <dir> --target coverage`. The project needs `biga_setup_testing()`, as
the template has.

## Documentation

```sh
biga doc          # a web of your libraries, in <build>/doc/html/
biga doc --open   # and open it in the browser
biga doc --show   # and print what has no comment, and the warnings
```

It needs [Doxygen](https://www.doxygen.nl/download.html): `apt install doxygen`,
`brew install doxygen` or `winget install DimitriVanHeesch.Doxygen`. Only `biga doc` looks
for it, so the rest takes the same time with it or without it.

The web has the public headers of your libraries, with or without comments, and the
project's `README.md` as its first page, empty without one. The page of each header says how to include it.
Programs, plugins, tests, dependencies, [`EXCLUDE`d files](targets.md#which-files-are-compiled)
and [legacy directories](migrating.md) aren't in it. A project without libraries has
nothing to document.

```cpp
/// Adds two numbers.
/// @param a the first one
int sum(int a, int b);
```

It also writes two lists, next to the web, and the console says how many each has:

- `<build>/doc/missing.txt`: the classes, functions... without a comment.
- `<build>/doc/warnings.txt`: mistakes, such as a `@param` that doesn't exist.

`--show` prints them, by file. To make it fail when Doxygen has warnings, as a CI may want:
`set(DOXYGEN_WARN_AS_ERROR FAIL_ON_WARNINGS)`, in the file below, and `biga doc --show`, so
that the log has them.

All of Doxygen's options are in `cmake/biga/doxygen.cmake`, commented out, each with its value
and what it does. To change one, take off its `#`:

```cmake
# Diagrams of classes and calls: needs Graphviz installed. The options below need this one
set(DOXYGEN_HAVE_DOT YES)
```

The file has the options of Doxygen 1.18, and works with any version. If yours doesn't have
one that you turned on, `biga doc` leaves it out and says so in `warnings.txt`. A newer
option can be added by hand, as `DOXYGEN_<option>`.

The look is the [Catppuccin](https://catppuccin.com) theme, light (Latte) or dark (Mocha) as
your system, with a button to change it. It needs Doxygen 1.9.5 or newer: an older one keeps its own look.
The diagrams have it too, Graphviz's (`DOXYGEN_HAVE_DOT`) as well: of your CSS, they take the `--accent`.
To change something in the pages, add your CSS after biga's:

```cmake
set(DOXYGEN_HTML_EXTRA_STYLESHEET biga.css docs/web.css)
```

```css
/* docs/web.css */
html:root { --accent: var(--ctp-red); }
```

`set(DOXYGEN_HTML_EXTRA_STYLESHEET "")` goes back to Doxygen's look.

`set(DOXYGEN_INPUT docs)` adds the Markdown pages in `docs/`, which the links in your
`README.md` may need.

Formulas (`@f$ x^2 @f$`) need LaTeX installed, or `set(DOXYGEN_USE_MATHJAX YES)`: the
browser draws them, with a script from the internet.

A project made with an earlier biga doesn't have the file, and works without it. To add
it, run `biga init` in the project: it keeps your files.

Without `biga`: `cmake --build --preset debug --target <project>_doc`. If you
have a library named `doc`, it's `biga_<project>_doc`.

## Crashes

```sh
biga crash app                # why app crashed last, and where
biga crash app --debug        # open that crash in a debugger
biga crash app --dumps on     # Windows, admin shell: keep full dumps (off: --dumps off)
```

| System | What you need |
|---|---|
| Linux | `systemd-coredump`, and gdb for `--debug`. |
| Windows | Nothing for the basic report. For a stack, turn dumps on and install the Windows SDK's Debugging Tools. `--debug` opens the dump in WinDbg or Visual Studio. |
| macOS | Nothing. There are no core dumps, so `--debug` doesn't work: run the program in `lldb`. |

## What takes long to build

```sh
biga build --timings                # what is already built
biga build --clean-first --timings  # building all of it now
```

It lists the files and links that take longest, and the time of each target's files added
up, dependencies included. Times are those of the last build of each file: one that came
from the compiler cache shows how long that took. Only Ninja, the default, records them.

It also draws what this build ran in `<build>/biga_timings.html`, a page to open in the
browser. Each row is one more step at the same time, so the gaps show when the build
could do nothing else. The table under it says how long each step ran alone, with
everything else waiting or done: what makes the whole build longer. For a chart of the
whole project, use `--clean-first`.

Without `biga`: `cmake -D BUILD_DIR=.build/debug -P <biga>/utils/timings.cmake`. For the
chart too, copy `.build/debug/.ninja_log` before the build and add `-D BEFORE=<the copy>`.

## Compiler cache

A compiler cache reuses what it compiled before. With `BIGA_COMPILER_CACHE=auto`, biga
takes the first one it finds: ccache, then sccache.

- If sccache has remote storage in the environment (`SCCACHE_BUCKET`,
  `SCCACHE_GHA_ENABLED`, `SCCACHE_REDIS_ENDPOINT` and others), it goes first.
- With `ccache` or `sccache`, configure stops if it isn't found.
- A `CMAKE_<LANG>_COMPILER_LAUNCHER` that you set wins.
- The cache uses its own directory and settings, such as `CCACHE_DIR`.
- With MSVC and clang-cl, debug info goes inside the object files (`/Z7`), because
  the default can't be cached. Set `CMAKE_MSVC_DEBUG_INFORMATION_FORMAT` to change it.

## Sharing the cache across worktrees

By default, a second worktree or clone of a project can't reuse what the first one
compiled, because the cache keeps absolute paths. To share it with ccache:

1. Set the directory that holds your worktrees in `ccache.conf`:

   ```ini
   base_dir = /home/ana/src
   ```

2. For debug builds, add this to your [personal preset](#personal-presets):

   ```json
   { "name": "ana", "inherits": "debug",
     "cacheVariables": {
       "CMAKE_C_FLAGS": "-fdebug-prefix-map=${sourceDir}=.",
       "CMAKE_CXX_FLAGS": "-fdebug-prefix-map=${sourceDir}=." } }
   ```

The price is relative paths in compiler messages, `__FILE__` and debug info. Start the
debugger in the worktree's root. Don't add Clang's `-fdiagnostics-absolute-paths`: the
messages would name the worktree that compiled the file first.

With sccache, set `SCCACHE_BASEDIRS` to the root of every worktree, separated by
colons, before its server starts.

## Linker

On Linux, `BIGA_LINKER=auto` takes the first of wild, mold and lld that works with your
compiler, or else the compiler's own. `default` always uses the compiler's own. With
`wild`, `mold` or `lld`, configure stops if it doesn't work.

A linker you choose with `CMAKE_LINKER_TYPE`, `-fuse-ld=`, `--ld-path=` or `LDFLAGS`
wins. On Windows and macOS, biga keeps the system's.

### Fewer links while editing

On Linux and macOS, a change in a SHARED library links again everything that uses it.
To avoid it, add this to your personal preset:

```json
{ "name": "ana", "inherits": "debug",
  "cacheVariables": { "CMAKE_LINK_DEPENDS_NO_SHARED": "ON" } }
```

Keep it off in CI, because it can hide mistakes. If you remove a function that
something still uses, that fails when it runs instead of when it links. Files made by
running one of your own programs also aren't updated when only a library changed.

## Visual Studio's compiler environment

On Windows, Ninja needs settings that only a Developer PowerShell or Command Prompt
has. In any other terminal, biga gets them from Visual Studio when it configures, so
`biga` and `cmake` work there too.

You need Visual Studio 2017 or later, or its Build Tools, with "Desktop development
with C++".

- biga does this for `cl` and `clang-cl`, or when no compiler is on `PATH`. It leaves
  others, such as MinGW's `g++`, alone.
- With plain `cmake`, `clang-cl` must be on `PATH`, or named by its full path. `biga build
  --clang` finds it.
- After a Visual Studio update, configure may tell you to run again with `--fresh`.
- To build for another architecture, use a Developer prompt for it.
- `-D BIGA_MSVC_ENV=OFF` turns this off.

## Accents in paths

Projects under a path such as `C:\Users\José\app` build normally. On Windows, there are
some differences:

- `BIGA_COMPILER_CACHE=auto` uses no cache, because ccache can crash there and sccache
  can miss changes in headers. To use ccache 4.12 or later anyway, set
  `-D BIGA_COMPILER_CACHE=ccache`.
- If only your user folder has the accent, ccache older than 4.11 crashes. biga then
  builds without it. Update ccache to use it.
- With `cl` and plain `cmake`, run `chcp 65001` first. Otherwise every build compiles
  everything again. Configure warns when you need it, and `biga` commands do it for you.

## Multi-config generators

biga's presets use Ninja, with one build type per directory. If you use Ninja
Multi-Config, Visual Studio or Xcode instead:

- Dependencies build in each configuration, and `BIGA_DEPS_BUILD_TYPE` does nothing.
- `ctest` needs `-C <config>`.
- Install each configuration in its own directory:
  `cmake --install <build> --config <config> --prefix <dir>`. In the same one, they
  overwrite each other.
- `biga run` runs the configuration `cmake --build` builds by default.
- `compile_commands.json` is written only with Ninja and Makefiles.
