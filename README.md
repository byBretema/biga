# biga

> *biga* (BEE-ga) is the starter that pizza dough is made from.

**Write C++, not CMake boilerplate.** Put code in a directory, say what it uses,
and build it.

biga is a **pure CMake framework**, so your IDE opens its projects as any other, with a
small **command line** on top that makes the daily steps short. It handles:

- **Dependencies**, the toppings: fetched from git, or found on your system.
- **Checks**: strict warnings, sanitizers, clang-tidy and coverage, each one a flag.
- **Fast builds**: a compiler cache and a fast linker, if you have them.
- **Shipping**: install rules and packages, already written.

## Install

```sh
# Linux, macOS
curl -fsSL https://github.com/byBretema/biga/releases/latest/download/install.sh | sh
```

```powershell
# Windows
irm https://github.com/byBretema/biga/releases/latest/download/install.ps1 | iex
```

biga is still 0.x: a new minor release may break your project. Read the
[changelog](CHANGELOG.md) before you update.

## Start

**1. Create a project** with an executable, and run it:

```sh
biga init hello && cd hello
biga new hello
biga run hello
```

**2. Add a library** with `biga new utils --lib`. Each target is a directory, and every
source file in it is compiled:

```
projects/hello/          your executable
projects/utils/          your library
tests/                   one test per file
cmake/biga/deps.cmake    third-party libraries (biga add <org>/<repo>)
```

**3. Use it.** List it in `projects/hello/CMakeLists.txt`, then
`#include "hello/utils/utils.hpp"` in your code:

```cmake
biga_make_exe(hello DEPS hello::utils)
```

`biga link utils hello` writes that for you. The library's own `CMakeLists.txt` is one line
too: `biga_make_lib(utils SHARED)`. What other targets call needs `HELLO_UTILS_API` before it,
as the function in the new `utils.hpp` has.

**4. Test it.** Create `tests/test_utils.cpp`, let the tests use the library, and run them
with the address sanitizer on:

```sh
biga new utils --test
biga link utils tests
biga test --asan
```

From here, `biga -h` lists every command and `biga self docs` prints the docs.

## What you can do

### Dependencies

```sh
biga add fmtlib/fmt        # the latest release; @11.2.0 for another. GitLab, any git URL too
biga add --system Qt6      # one you have installed: the system's, vcpkg's, Conan's
biga link fmt utils        # use it in a target
biga update                # what has a newer release: you mark which ones to raise
biga remove fmt            # out of the project, and of the targets that used it
```

`biga add` writes the dependency in `cmake/biga/deps.cmake` and checks that the project still
configures. If it doesn't, it puts the file back. The commit of each one is kept in a lock
file, so everybody builds the same.

```
$ biga tree
hello
├─ nlohmann_json::nlohmann_json v3.12.0
└─ utils (shared)
   └─ fmt::fmt 12.2.1
```

`biga tree --who fmt` turns it around: who uses it.

For a CI or a plane, `--locked` accepts only what the lock file has, `--offline` downloads
nothing, and `biga vendor` keeps the sources in your repo.

### Find bugs

```sh
biga test --asan --ubsan      # memory errors, undefined behaviour (--tsan: data races)
biga build --strict --tidy    # warnings are errors, and clang-tidy
biga coverage                 # which lines your tests run
biga build verify_headers     # headers that miss an #include, dependencies in the wrong list
biga crash hello              # why it crashed last, from what the system recorded
```

Out-of-range access to a `std::vector` stops a debug build even without them. biga remembers
the checks and the preset: the next `biga build` has the same until you change them
(`--no-asan`).

### Document it

```sh
biga doc --open    # a web of your libraries, from the comments in their headers
```

It needs [Doxygen](https://www.doxygen.nl/download.html), and has its own look, light and
dark. It also lists what has no comment yet.

### Build faster

```sh
biga build --timings       # what takes long, with a chart
biga build --deps-cache    # each dependency built once per machine, for all your projects
```

### Choose how to build

```sh
biga run hello --release              # or --profile, --preset debug
biga build --clang                    # or --gcc, --msvc: a build of its own
biga run hello -- --input data.txt    # after -- is for your program
```

### Ship it

```sh
biga install     # programs, libraries, headers and the package for find_package()
biga package     # the same, in a .tar.gz or .zip
```

Another CMake project needs only `find_package(hello)` and
`target_link_libraries(app PRIVATE hello::utils)`: the dependencies your headers use are
installed too, with their licenses. Or add your project as a subdirectory of the other.

### Move a project to biga

`biga init` works in a directory that has code: it keeps your files. You can move one
target at a time, and `biga migrate-check` tells you if a file was left out. More in
[Migrating](docs/migrating.md).

And also: `biga fmt` (clang-format), `biga user-preset` (your own presets), `biga completions`
(Tab in your shell), `--json` in `list` and `tree` for your scripts.

## It's still CMake

The `biga` command only starts things. What builds your project is CMake, with your
`CMakeLists.txt` and standard presets, so:

- `cmake --preset debug && cmake --build --preset debug` works without `biga` installed.
- VS Code, CLion and Visual Studio open the project as any other.
- To stop using biga, your sources and `CMakeLists.txt` files stay readable: a line per target
  to write in plain CMake.
- When one line isn't enough, all of CMake is there: `target_compile_definitions` and the
  rest, after `biga_make_exe`.

## Next to other languages' tools

If you come from Cargo or Go, this is where things are:

| | biga (C++) | Cargo (Rust) | Go | Zig | Odin | npm (Node) |
|---|---|---|---|---|---|---|
| New project | `init`, `new` | `new`, `init` | `mod init` | `init` | by hand | `init` |
| Build, run, test | `build`, `run`, `test` | `build`, `run`, `test` | `build`, `run`, `test` | `build`; `run` and `test` are steps in `build.zig` | `build`, `run`, `test` | the scripts you write |
| Add a dependency | `add` | `add` | `get` | `fetch --save` | copy it: no package manager, on purpose | `install` |
| They come from | git, your system, vcpkg, Conan | crates.io, git | the repository, through a proxy | a URL, git | wherever you copy it from | npmjs.com, git |
| Same versions for all | `deps.lock`: commits | `Cargo.lock` | `go.mod`, `go.sum` | hashes in `build.zig.zon` | the copy | `package-lock.json` |
| Sources in your repo | `vendor` | `vendor` | `mod vendor` | – | always | – |
| Format, lint | `fmt`, `build --tidy` | `fmt`, `clippy` | `fmt`, `vet` | `fmt` | `check -vet` | other packages |
| Memory and race checks | `--asan`, `--tsan`... | nightly only | `-race`, `-asan`... | races, C code | `-sanitize` | – |
| Coverage | `coverage` | a compiler flag, and LLVM's tools | `test -cover` | – | – | an option of Node |
| Documentation | `doc`, with Doxygen | `doc` | `doc` | `-femit-docs` | `doc` | other packages |
| Publish | no command yet: push a git tag, others `add` it | `publish` | a git tag | a URL | – | `publish` |
| The compiler | yours: GCC, Clang, MSVC | rustup's | its own | its own | its own | Node |
| The project's file | CMake, a line per target | TOML | `go.mod` | Zig code | none | JSON |

The rest are close to one of these. `uv` (Python) and `dotnet` add packages from PyPI and
nuget.org as Cargo does from crates.io, and `uv` leaves the tests to another tool. Swift's
package manager takes dependencies from git, as biga does, and has sanitizers and coverage
as flags.

### Why some things aren't automatic

Those tools can decide more for you because their language has one main compiler and one way to
build. C++ has several of each, and no tool can hide that without breaking somebody's
code. This is what biga does about it:

- **You bring the compiler.** GCC, Clang, Apple's Clang and MSVC don't accept the same
  code or flags, and your platform or your company often picks one. biga uses the one you
  have, and gives each its own build with `--clang`, `--gcc` or `--msvc`.
- **Dependencies are built on your machine.** The C++ standard doesn't say how compiled
  code fits together, so a library built with another compiler, standard library or
  build type may not link, or crash. biga builds each one with your compiler and your
  build type. That's why the first build is long, and what `--deps-cache` is for.
- **There's one version of each dependency.** Cargo and npm can put two versions of a
  library in one program. In C++ both would define the same names, which often breaks with
  no error at all. biga uses the first one you import and
  [warns you](docs/dependencies.md#two-versions-of-one-dependency) if another
  dependency wants a different one. Which one is right is up to you.
- **There's no `biga add json`.** C++ has several package collections and none is the
  standard one, so you say the repository: `biga add nlohmann/json`. That's
  GitHub, the default (or `gh:`). There's also GitLab (`gl:`), Bitbucket (`bb:`), Codeberg
  (`cb:`) and any git URL: [how to write each one](docs/dependencies.md#biga-add).
- **Libraries have options.** Each has its own build files, with its own switches for
  tests, codecs or how it's linked. biga turns off what it knows it can, such as tests,
  and leaves the rest to you, in [`OPTIONS`](docs/dependencies.md#options).
- **You choose shared or static**, for each of your libraries. It changes what you have to
  ship and what others can replace, so biga doesn't guess. It does write the
  export macros that a shared library needs.
- **Sanitizers are flags, not always on.** They need the program built again, and some can't be
  together. biga rejects the combinations that don't work.

What doesn't depend on your project has a default you never need to write: warnings,
hardening, LTO in release, a fast linker, install rules. Each one can be
[changed](docs/configuration.md).

## Docs

- [Project](docs/project.md): create, upgrade and clean a project.
- [Targets](docs/targets.md): executables, libraries, plugins and tests.
- [Dependencies](docs/dependencies.md): fetched, system and prebuilt libraries.
- [Configuration](docs/configuration.md): presets, options, compilers, checks.
- [Install and package](docs/install.md): what gets installed, and how to use it.
- [Subprojects](docs/subprojects.md): biga inside other CMake projects.
- [Migrating](docs/migrating.md): move an existing project to biga.
- [Contributing](CONTRIBUTING.md): work on biga itself.
- [Changelog](CHANGELOG.md)

## Requirements

- CMake 3.28+, Ninja, git and a C++23 compiler.
- Linux, Windows or macOS. Linux is the most tested.
- [uv](https://docs.astral.sh/uv/), which the installer adds if it's missing.
