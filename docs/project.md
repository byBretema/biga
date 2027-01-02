# Project

How to create a biga project, what is in it, and how to keep its biga up to date.

## Creating a project

```sh
biga init hello
cd hello
biga set-remote git@github.com:me/hello.git   # optional: its git origin
biga new hello
biga run hello
```

`biga init hello` creates `hello/` from the template shipped with `biga`, so it
downloads nothing. It also makes it a git repo, unless it is inside one already.

- The directory names the project, with `-` changed to `_`. `--name <name>`
  picks another name.
- Without a directory, `biga init` uses the current one.
- If the directory isn't empty, `biga init` says what it adds and changes, and asks. `--force`
  skips the question, for scripts. Your own files are kept, and biga lists the ones you should
  merge with the template's by hand. Only `cmake/biga/internal/` is replaced.
  If there's C or C++ code, it doesn't add `.clang-format`: `biga fmt` would
  reformat it all. If there are GitHub workflows, it doesn't add its own `ci.yml`.

To start without the `biga` command, copy `template/` from the biga repo and rename
`myproj` in its `CMakeLists.txt`.

## Requirements

You need CMake 3.28+, Ninja, git and a C++23 compiler. For an older C++ standard,
see [`BIGA_CXX_STANDARD`](configuration.md#customizing).

These are optional, and biga uses them when it finds them:

| Tool | Used for |
|---|---|
| [uv](https://docs.astral.sh/uv/) | Installing the `biga` command. |
| ccache or sccache | Faster rebuilds. |
| wild, mold or lld | Faster links on Linux. |
| clang-format, clang-tidy | [`biga fmt`](configuration.md#formatting), [`biga build --tidy`](configuration.md#static-analysis). |
| A coverage tool | [`biga coverage`](configuration.md#coverage). |

Linux is the main platform. biga is tested there with GCC and Clang, on Windows
with MSVC and clang-cl, and on macOS with Apple's Clang.

On Windows, `biga` and `cmake` work from any terminal. biga finds Visual Studio's compiler
by itself: [Visual Studio's compiler
environment](configuration.md#visual-studios-compiler-environment).

## Layout

```
CMakeLists.txt        project name, version, and the biga calls
CMakePresets.json     build presets: biga's (included), then yours
cmake/biga/           what biga reads and writes:
  deps.cmake          the third-party dependencies, one block each
  deps.lock           the commit of each dependency (written by configure)
  doxygen.cmake       the options of `biga doc`, all of them
  patches/            your changes to dependencies
  user_presets/       everyone's personal presets (biga user-preset)
  vendor/             the dependencies' sources, if you want them (biga vendor)
  internal/           biga's own, replaced by `biga upgrade`: don't edit it
targets/<name>/      one target per directory: an executable or a library
tests/*.cpp           one test per file, tests/common/ shared
tests/test_<name>/    a test with its own files or dependencies
examples/*.cpp        one program per file, not installed
benchmarks/*.cpp      the same, to measure (biga new <name> --benchmark)
.github/workflows/    CI with GCC and Clang

.build/  .deps/  .install/  .cache/     generated, ignored by git
```

You can also make a `vendor/` directory, for
[third-party code you can't import](targets.md#code-copied-into-vendor).

The root `CMakeLists.txt` is all the top-level CMake a project needs:

```cmake
cmake_minimum_required(VERSION 3.28)
include(cmake/biga/internal/biga.cmake)

biga_pre_project(BIGA_VERSION x.y)   # the biga it was written for
project(myproj VERSION 0.1.0 DESCRIPTION "")
biga_post_project()

add_subdirectory(targets)
if(PROJECT_IS_TOP_LEVEL)
  biga_setup_testing()
  add_subdirectory(tests)
endif()

biga_setup_export()
```

The project name is also the namespace of your libraries (`myproj::util`) and
the name of the installed package (`find_package(myproj)`).

## Without the biga command

After `biga init`, the `biga` command only runs CMake. These do the same without it:

```sh
cmake --preset debug             # biga config
cmake --build --preset debug     # biga build
ctest --preset debug             # biga test
cmake --workflow --preset debug  # all three
```

## The biga command

```sh
biga self update             # update to the latest release
biga self update <version>   # or to a given one
biga self docs               # the topics of these docs, offline
biga self docs migrating     # print one
```

`Tab` completes its commands, flags, targets and dependencies once your shell loads what
`biga completions` prints:

```sh
# bash, in ~/.bashrc
eval "$(biga completions bash)"
# zsh, in ~/.zshrc
eval "$(biga completions zsh)"
# fish, once (again after biga self update)
biga completions fish > ~/.config/fish/completions/biga.fish
# PowerShell, in $PROFILE
biga completions powershell | Out-String | Invoke-Expression
```

To install it with uv directly:

```sh
uv tool install "git+https://github.com/byBretema/biga@v<version>"
```

A project written for another biga release than the installed one still works: `biga`
runs the matching release. It uses the copy in the project's `.deps/`, or gets it
with `uvx`. This applies to another major version, or another minor in 0.x.

## Upgrading biga

```sh
biga self update    # the biga command
biga upgrade        # the project
```

**While biga is 0.x, a minor release may break your project.** Before you go to one, read
"Breaking" in the [changelog](../CHANGELOG.md): it lists the changes and what to do.
`biga self update` says when the new release is one of those.

`biga upgrade` moves the project to the release of the installed `biga` (for its
dependencies, see [`biga update`](dependencies.md#biga-update)):

1. It replaces `cmake/biga/internal/`, and nothing else. The old one goes to
   `cmake/biga/internal_<old version>.bak/`, ignored by git. Delete it when you don't miss
   anything in it.
2. It prints the changelog between both versions.
3. It lists your files that differ from the new template (`.clang-format`,
   `.clang-tidy`, `.gitignore`, the CI workflow, `CMakePresets.json`). It doesn't
   change them.

Once the project builds with the new biga, raise `biga_pre_project(BIGA_VERSION x.y)`
in `CMakeLists.txt`.

If `cmake/biga/internal/` was edited, configure warns, and `biga upgrade` puts biga's files back, also
with no newer release. The edited ones go to the same `.bak` directory.

`biga upgrade` never moves a project back. To upgrade to a release that isn't the
installed one:

```sh
uvx --from "git+https://github.com/byBretema/biga@v<version>" biga upgrade
```

Without the `biga` command, copy that release's `template/cmake/biga/internal/` over yours.

## Which biga a project loads

`cmake/biga/internal/biga.cmake` loads biga from the first of these:

1. `BIGA_DIR`, the `framework/` directory of a biga checkout. Set it as a cache
   variable or an environment variable, usually in your
   [personal presets](configuration.md#personal-presets).
2. A biga installed as a CMake package, if it has the same minor version as
   `cmake/biga/internal/`.
3. The release `cmake/biga/internal/` comes from, fetched once into `.deps/`. A `biga` command
   of that same release copies its own instead, so nothing is downloaded.

`BIGA_GIT_REPOSITORY` and `BIGA_GIT_TAG` change what the third one fetches. The tag
must not move: a fetched copy is never updated.

`biga_pre_project(BIGA_VERSION x.y)` says which biga the project was written for. biga
refuses a project that doesn't say it, or one written for a newer biga. In 0.x, a
biga takes projects written for its own minor version or the one before it. From
1.0 on, it takes any older one of the same major.

## Stability

While biga is 0.x, a minor release may break projects. The changelog lists those
changes under "Breaking", and they apply to every project that loads that biga.

From 1.0 on, a release keeps working with projects made for an older one of the
same major. A release may add functions, keywords, options and commands, but
doesn't remove, rename or change them. If a later release does change what biga
does, a project written for an older one keeps the old behaviour until you raise
its `BIGA_VERSION`.

What a later major will remove is deprecated first. It keeps working, and warns
with the name of its replacement. CMake's `-Wno-deprecated` hides these warnings,
and `-Werror=deprecated` makes them errors.

This covers:

- **Functions and their keywords**: `biga_pre_project`, `biga_post_project`,
  `biga_make_exe`, `biga_make_lib`, `biga_make_test`, `biga_make_tests`, `biga_make_manual_test`,
  `biga_make_examples`, `biga_make_benchmarks`,
  `biga_setup_testing`, `biga_setup_export`, `biga_import_dependency`,
  `biga_find_dependency`, `biga_import_prebuilt`, `biga_dep_source_dir`,
  `biga_runtime_files`, `biga_glob`, `biga_add_legacy` and the
  [logging functions](#logging-from-your-cmake-files).
- **Options and variables**: the `BIGA_*` ones in
  [Configuration](configuration.md), `BIGA_CXX_STANDARD`, `BIGA_EXTRA_WARNINGS`,
  `BIGA_GENERATED_DIR`, `BIGA_TARGET`, `<project>_INSTALL`, `<project>_INSTALL_DEPS`, and
  `BIGA_DEP_SOURCE_DIR` in dependency patches.
- **Generated names**: `<project>::<name>`, `<project>::tests_common`, executable
  names, the `<project>/<name>/` include prefix, `<PROJECT>_<NAME>_API`,
  `<project>/<name>/export.hpp`, `<project>::vendor`, and the `coverage`, `verify_headers` and
  `<project>_doc` targets.
- **Files**: the layout above, and an older `cmake/biga/internal/` with a newer biga.
- **Commands**: `biga` and its options, the `debug`, `profile` and `release`
  presets, and the options of `install.sh` and `install.ps1`.

Anything else may change in any release. That includes CMake names starting with
`_` and the files biga keeps for itself in `.deps/`.

## Logging from your CMake files

These print in the style of biga's own log. Each takes the text, as `message()`
does: `biga_log_status("SDK -> ${sdk_dir}")`.

| Function | |
|---|---|
| `biga_log_status` | A line of information. |
| `biga_log_warning` | A warning. |
| `biga_log_error` | An error: configure goes on, but generates nothing. |
| `biga_log_fatal` | An error that stops configure. |
| `biga_log_header` | A `[ section ]` title, printed with the first `biga_log_status` line after it. |
| `biga_log_ln()` | An empty line. |

biga's log has what is particular to your build, such as the checks and options that the
build directory keeps (`Sanitizers -> asan`, `Options -> BIGA_USE_LTO=OFF`), and leaves out
what has its default value. `cmake --preset debug --log-level=VERBOSE` shows it all.

`-D BIGA_PRE_LOG_TAG=<text>` puts a text before each line of biga's log, to tell it from
a parent project's.

## Cleaning

```sh
biga clean               # builds, installs, .cache/ and compile_commands.json
biga clean --deps        # fetched dependencies, but those with changes of yours
biga clean --all         # both
biga clean --deps-cache  # from ~/.biga/cache, the dependencies unused for 90 days: asks which
```

`--deps-cache` cleans what your projects share when dependencies are
[built once per machine](dependencies.md#build-dependencies-once), so it works in any
directory, and is never part of `--all`. `--days <n>` changes the 90 days, and `--days 0`
lists all of it. The list comes with all marked: unmark those to keep. `-y` deletes them
without asking. It only touches a directory that biga made for this.
