# Migrating a project

How to move an existing CMake, vcpkg or qmake project to biga. Most of the work is in the
directory layout, and in what the old build did without saying it. Read the warnings in
the configure log after each step: they name most problems.

## Steps

1. Add biga to the project. In its directory, run `biga init`: it says what
   it adds and changes, and asks. Use `--name <name>` if the directory isn't named like the project. Your files are kept,
   and biga lists the ones to merge with the template's. biga's go in `cmake/biga/`. The rest
   of `cmake/` is yours: biga doesn't change it.
2. Move each target to `targets/<name>/`: [Layout](#layout).
3. Declare third-party libraries: [Dependencies](#dependencies).
4. Fix the includes: [Includes and names](#includes-and-names).
5. Build with `biga build`, and compare with the old build:
   `biga migrate-check <old build>/compile_commands.json`. For a shared library that others
   use, compare [its symbols](#comparing-a-librarys-symbols) too.
6. Check what is installed: [Install](#install).
7. Update what is outside CMake and still has the old paths: [The rest of the repository](#the-rest-of-the-repository).

You can also do it [a target at a time](#a-target-at-a-time).

## What usually changes in the code

| Before | With biga |
|---|---|
| Headers included by any path that worked | `"<project>/<lib>/<path>"`. |
| Headers that only the library uses, installed or not | `PRIVATE_HEADERS`: [Private headers](targets.md#private-headers). |
| `../` includes into another target | List the library in `DEPS`. `biga build verify_headers` finds them all. |
| Includes that came from another target | Each target lists what it uses. |
| Every symbol exported (Linux) | Only what has the `<PROJECT>_<NAME>_API` macro: [Exporting symbols](targets.md#exporting-symbols). To keep exporting everything, `EXPORTS ALL`. |
| Tests that `add_test` runs with arguments | `ARGS`: [Tests](targets.md#tests). |
| Tests that another program starts | `LAUNCHER`: [Tests](targets.md#tests). |
| `if(WIN32)` around a list of sources | `ONLY_WINDOWS` and the others: [Files of one system](targets.md#files-of-one-system). |
| `catch_discover_tests`, `gtest_discover_tests` | Keep them, with `NO_CTEST`: [Tests](targets.md#tests). |
| A library built as static and as shared | One kind for each build: [Static or shared](targets.md#static-or-shared). |
| A plugin that is also linked into the program | A `STATIC` library, and a `MODULE` with only its entry point: [Plugins](targets.md#a-plugin-that-programs-can-also-have-inside). |
| Every dependency given `BUILD_SHARED_LIBS=OFF` | `set(BIGA_DEPS_SHARED OFF)`: [Shared or static](dependencies.md#shared-or-static). |
| `Q_OBJECT` classes in headers that several targets include | In a SHARED library: [Qt](targets.md#q_object-in-a-librarys-headers). |
| Files missing from the source lists | They are compiled now. `EXCLUDE` them. |
| Tests that compile an app's `.cpp` files again | Move the app's code to a library, keep a small `main.cpp`, and link the library. For unexported code, see [Testing unexported code](targets.md#testing-unexported-code). |
| `if(WIN32)` blocks for `.rc` files and system libraries | `.rc` files are found on Windows. System libraries take a prefix: `windows:winmm` ([Linking](targets.md#system-libraries)). |

### Existing export macros

If the code already has an export macro, there are two ways:

- Keep it as it is, with `EXPORTS OWN`:
  [Code with its own way to export](targets.md#code-with-its-own-way-to-export). Best for a
  library that others already use.
- Point it to biga's macro, which also covers static builds:

  ```cpp
  #include "myproj/core/export.hpp"
  #define CORE_EXPORT MYPROJ_CORE_API  // was: #ifdef CORE_LIBRARY ... Q_DECL_EXPORT
  ```

  Then don't set the old definition (`CORE_LIBRARY`) in the build.

### Comparing a library's symbols

A symbol that is no longer exported breaks programs that use your library, and your own
build may not notice. Give `migrate-check` the old library and the new one:

```sh
biga migrate-check <old build>/libcore.so .build/release/lib/libmyproj_core.so
```

It lists what the new one lacks, and exits with 1 if there is something. Build both with
the same compiler and build type. It needs `nm` (`dumpbin` on Windows).

### Paths that break at run time

Source paths inside the code still compile after you move files, but fail when the
program runs. Search for them: definitions with the source directory, lists of assets,
code that watches files.

## Layout

- Each target is one directory under `targets/`.
- One-file tests go directly in `tests/`, and what they share in `tests/common/`. Put the
  old directory in the file's name: `tests/core/math/geo.cpp` becomes
  `tests/core_math_geo.cpp`.
- A test with its own dependencies gets a directory: [Tests](targets.md#tests).
- Benchmarks go in `benchmarks/`, one program per file: [Benchmarks](targets.md#benchmarks).
- Two libraries can't be in one directory: every file there would be in both. Give each its own, or
  make them one: [One library with many names](#one-library-with-many-names).
- A second `CMakeLists.txt` inside a target's directory stops configure. Move it out, make
  it a test, or `EXCLUDE` its directory.

### One library with many names

Some projects build many small libraries from the same directories, and join them in a big one that
people also use. Folly has more than two hundred: `Folly::folly`, and others such as `Folly::json`.
With biga, it is simpler to have only the big one.

To keep the old names for who uses them, write them in a `.cmake` file. Each one links the library:

```cmake
# cmake/ParserNames.cmake
foreach(name IN ITEMS ast lexer json)
  if(NOT TARGET Parser::${name})
    add_library(Parser::${name} INTERFACE IMPORTED GLOBAL)
    target_link_libraries(Parser::${name} INTERFACE parser::parser)
  endif()
endforeach()
```

Include it after the targets, for your own code and for a project that has yours inside. Install it
next to the package, where `find_package(parser)` loads it too:

```cmake
add_subdirectory(targets)
include(cmake/ParserNames.cmake)
# ...
install(FILES cmake/ParserNames.cmake DESTINATION ${CMAKE_INSTALL_LIBDIR}/cmake/parser COMPONENT Development)
biga_setup_export()
```

Who used one part now links the whole library. With a static one, the linker takes only the objects
that the program needs.

If people need to choose a part without the dependencies of the rest, make that part a library of its
own, in its own directory.

### Comparing with the old build

biga compiles every source in a target's directory. That can include dead code, files for
another system, or an old copy of a file. To find them:

```sh
biga migrate-check <old build>/compile_commands.json
```

The old build can be of another copy of the project, such as a clone that you keep as it was. Keep
its source files: biga compares them when several have the same name.

It matches the files of both builds, even if they moved, and lists the rest:

- **Only in the new build**: files the old one didn't compile. `EXCLUDE` or delete them.
- **Only in the old build**: files you didn't move, or excluded by mistake.
- **Only the name matches**: files with a common name, such as `main.cpp`. Check them
  yourself.

It ignores sources that the old build generated. In a [unity build](targets.md#unity-builds), it
looks at the files inside each generated one.

It also compares how the files in both builds are compiled: the definitions (`-D`), without those that
biga adds, the C++ standard (`-std`) and the options for the processor (`-mavx2`, `-march=native`):

```
Every C++ source: -std=gnu++17 in the old build, -std=c++17 in the new one
Compiled with other definitions (-D), standard or processor options, by directory:
  targets/core/ (24 sources)
    only in the old build: -msse4.2 (in 1), CORE_MAX=64 (in 2), CORE_THREADS
```

A definition or an option that is missing may turn something off without an error. The rest can be
fine, so this alone doesn't make the command fail.

## Includes and names

Library headers are included as `"<project>/<lib>/<path>"`. While you change them,
`LEGACY_INCLUDES` on the library keeps the old paths working:
[Old include paths](targets.md#old-include-paths).

### Includes your users already write

If you publish the library, its users have `#include <foo/bar.h>` in their code. They can't
change it, so `LEGACY_INCLUDES`, which only works in your build, is not enough.
`INCLUDE_PREFIX` says what goes before the header's path, in the build and once installed:

```cmake
biga_make_lib(core SHARED INCLUDE_PREFIX foo)    # targets/core/bar.h is <foo/bar.h>
```

Many libraries have a header per module above its directory: `<foo/net.hpp>` includes
`<foo/net/socket.hpp>` and the rest. Give both the same shape in the library's directory,
and they come with the same target:

```
targets/net/CMakeLists.txt     biga_make_lib(net SHARED INCLUDE_PREFIX foo)
targets/net/net.hpp            <foo/net.hpp>
targets/net/net/socket.hpp     <foo/net/socket.hpp>
```

If your headers have several directories at the top, or one with nothing before it, write
`INCLUDE_PREFIX .`: each header is included by its path in the library's directory, and is
installed straight in `include/`. Other projects install there too, so check that no name is
a common one, such as `utils.hpp`.

```cmake
biga_make_lib(core SHARED INCLUDE_PREFIX .)    # core/foo.hpp is <foo.hpp>, core/foo/bar.hpp is <foo/bar.hpp>
```

biga's own `export.hpp` stays in `<project>/<lib>/`.

Every header in `BIGA_GENERATED_DIR` that isn't under another library's path is then this one's,
and is installed. The configure log says how many, and the first ones. Name the private ones in `PRIVATE_HEADERS`.

A header can only be in one library. If two of them share all their headers, such as a
compiled and a header-only version, put the headers in a third one that both have in `DEPS`.

**Use it only for this.** It replaces `<project>/<lib>/`, which tells the reader which
library a header is from, and which keeps two libraries from having the same path. New
libraries, and code with no users outside the project, don't need it. biga helps to keep it
rare:

- Configure stops if the library isn't installed (`NO_INSTALL`, `NO_PACKAGE`), or if two
  libraries end with a header in the same path.
- The configure log shows it next to the library, every time.

Library files are named `lib<project>_<name>`. If something finds one by name, such as a
deploy script, change it: [File names](targets.md#file-names-of-other-libraries). A
library that the app loads at run time is a `MODULE`: [Plugins](targets.md#plugins).

Two warnings stay until you fix the code, and you can't turn them off: `LEGACY_INCLUDES`,
and `Q_OBJECT` in a header-only library. After the first time, they are one line.
`--fresh` shows them in full again.

## Dependencies

| Before | With biga |
|---|---|
| Libraries built from source | [`biga_import_dependency`](dependencies.md). |
| System libraries found by `pkg-config`, or by a `Find` module that only sets variables | [`LIBRARY` and `HEADER`](dependencies.md#libraries-without-a-cmake-package). |
| Qt, Boost, OpenSSL, packages from vcpkg or Conan | [`biga_find_dependency`](dependencies.md#system-packages). |
| SDKs that are only binaries | [`biga_import_prebuilt`](dependencies.md#prebuilt-libraries). |
| `add_library(... OBJECT ...)` of a dependency | Its import, as any other: [Libraries made of loose objects](dependencies.md#libraries-made-of-loose-objects). Remove any `$<TARGET_OBJECTS:...>` of it. |
| Files copied next to the app | [`biga_runtime_files`](dependencies.md#files-loaded-at-run-time). |

- The patches of a vcpkg overlay port work unchanged as `PATCH`.
- For `TAG`, use the commit that the old build used. In a vcpkg port, `REF` is often some
  commits after the version's tag.
- Look for the tools a library needs before its import:
  [Tools a dependency needs](dependencies.md#tools-a-dependency-needs).

## Install

Your old install rules don't move over. biga installs every target that isn't
`NO_INSTALL`, and leaves out libraries that only those use. Check the `Export` section of
the configure log, which lists what is installed and what isn't.

- A library for other projects that only an internal tool uses here needs `INSTALL`.
- An app that ships no headers needs `biga_setup_export(NO_PACKAGE)`.
- If the old build installed `pkg-config` files, `biga_setup_export(PKGCONFIG)` makes them:
  [Using it without CMake](install.md#using-it-without-cmake). To keep a name that isn't the library's:
  [A `.pc` file with another name](install.md#a-pc-file-with-another-name).

See [What is installed](install.md#what-is-installed).

## The rest of the repository

No compiler tells you about a path in a script. Search the repository for the old directories
(`git grep "src/"`) and for the options that the old `CMakeLists.txt` had, and check:

| Where | What changes |
|---|---|
| CI | The configure and build commands, the old options (`-DFOO_BUILD_TESTS=ON`), the directories it caches or uploads |
| Scripts, `Makefile`, `justfile` | Paths to sources, and to programs: now `.build/<preset>/bin` |
| Scripts that write code | Where they read and write. Some have a list of sources too |
| Docker, Conan, vcpkg, Nix, Homebrew files | The options, and the names of the installed files |
| `.gitignore`, `.gitattributes`, `CODEOWNERS` | Patterns with the old directories |
| `.clang-format`, `.clang-tidy`, linters, coverage | Lists of directories to check or skip |
| Doxygen and other docs | The input directories, and the steps in `README` and `CONTRIBUTING` |
| IDE files | Presets replace most of them |
| Translations | The paths inside `.ts` and `.po` files. The next update of the strings rewrites them |
| Submodules and copies of dependencies | Remove the ones that `cmake/biga/deps.cmake` has now |

Precompiled headers and unity builds don't move over either. If the old build had them, see
[Precompiled headers](targets.md#precompiled-headers) and [Unity builds](targets.md#unity-builds).

## Defaults that change behaviour

| biga's default | To change it |
|---|---|
| Hidden symbols | `EXPORTS OWN` or `EXPORTS ALL`: [Code with its own way to export](targets.md#code-with-its-own-way-to-export). |
| A shared library or plugin that uses a symbol of a library it doesn't link stops the build. | List that library in `DEPS`. If the symbol is of the program that loads the plugin, `UNDEFINED_OK`: [Plugins](targets.md#plugins). |
| Strict warnings | `set(BIGA_WARNINGS baseline)` before `biga_post_project()`. `biga build --warnings strict` still checks everything. |
| LTO in release and profile. It can show old bugs, such as types defined twice (`-Wodr`). | `LTO OFF` on a target. |
| C++23. The standard is exact, not a minimum: code that says C++11 but uses something newer stops compiling. | `set(BIGA_CXX_STANDARD <n>)` before `biga_post_project()`. |
| Standard C++, without the compiler's extensions (`-std=c++23`, not `-std=gnu++23`). Most code doesn't notice; some gives other results, with no error. | [Compiler extensions](#compiler-extensions). |
| No precompiled headers. Code that needs them fails with missing includes. | `PCH` on the target and `set(BIGA_USE_PCH ON)` before `biga_post_project()`, until you fix the includes. `verify_headers` still reports them. |

### Compiler extensions

GCC and Clang add things of their own to C++, and CMake leaves them on unless a project says
otherwise. biga turns them off for your C++ targets. Your code then means the same in every compiler,
Visual Studio included, and a mistake shows on your machine, not on a user's.

What can change in code written with them on:

- **`__int128` is no longer an integer for the standard library.** `std::is_integral_v<__int128>`,
  `std::integral` and `std::signed_integral` are false. A template that asks takes another path and
  compiles, so the result is wrong with no message. ImHex had this: a function that encodes
  numbers returned other bytes.
- `unix` and `linux` aren't macros. `#ifdef linux` is false, with no message. `__linux__` and
  `__unix__` work.
- `typeof` isn't a keyword, so it fails to compile. `decltype` and `__typeof__` work.

To find these, search for `__int128`, `#if.* linux` and `#if.* unix`, and run your tests against the old build.

The best fix is in the code: ask for `__int128` by name (`std::same_as<T, __int128>`) next to
`std::integral`. If you can't change it, turn extensions on, for one target or for all:

```cmake
set_target_properties(${BIGA_TARGET} PROPERTIES CXX_EXTENSIONS ON)   # after its biga_make_*
set(CMAKE_CXX_EXTENSIONS ON)                                         # in the root, before biga_post_project() or after it
```

If the code is in a header, everything that includes it needs the same setting, so turn them
on for all. Extensions stay on in dependencies, which build as their authors wrote them, and in C.

### Output directories

Executables and DLLs go to `<build>/bin`, and libraries to `<build>/lib`, as when
installed. An app that acts on what is next to it, such as a launcher, now behaves as
installed. If it shouldn't, move that target:
[Output directories](configuration.md#output-directories).

If a program stops without a message, `biga crash <exe>` shows where.

### Build directories

Each preset has one build directory. If you had one per Qt version or compiler, make a
[personal preset](configuration.md#personal-presets) for each. IDEs that open
`CMakePresets.json` (Qt Creator, VS Code, CLion) use the same directories as `biga`.

## A target at a time

A large project doesn't have to move at once. `biga_add_legacy` adds a directory of plain
CMake as it is, next to biga targets:

```cmake
# targets/CMakeLists.txt
biga_add_legacy(old)        # targets/old/CMakeLists.txt, unchanged
add_subdirectory(app)       # biga_make_exe(app NO_INSTALL DEPS myproj::oldcore)
```

`NO_INSTALL` is there because the old directory's libraries aren't installed, so neither can
be what needs them. `INSTALL`, below, changes that.

- Its targets use the same compiler, cache, linker and output directories. They can link
  biga libraries and dependencies.
- biga targets link its libraries as `<project>::<name>`, the same name they will have
  once you convert them.
- Its tests run with `biga test`.
- biga's warnings, sanitizers, hardening, C++ standard and include paths don't apply to
  it.

| Keyword | |
|---|---|
| `INSTALL` | Installs its targets with the project's. Without it, none is installed, and configure stops if an installed target links one. |
| `WRITES_SOURCES` | Lets its CMake write into the source tree. Configure warns each time. |

With `INSTALL`:

- Write its include directories as `$<BUILD_INTERFACE:...>` and
  `$<INSTALL_INTERFACE:include>`. Configure stops otherwise.
- Install its headers in that directory:
  `install(DIRECTORY include/ DESTINATION include)`.
- Remove its own `install(TARGETS)`.

`biga list` and `biga migrate-check` list the targets left, in the best order to convert
them: first those that no other old target uses. For each one, make a directory with its
`biga_make_*`, and remove it from the old one.

The directory must be in your project. Code from another repository is a
[dependency](dependencies.md), or goes in with `add_subdirectory(<dir> <build dir>)`.

A project with `biga_add_legacy` can't be inside another one.
