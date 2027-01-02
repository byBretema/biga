# Targets

How to make executables, libraries, plugins and tests, and say what they use.

Each directory under `targets/` is one target. `biga new` creates it:

```sh
biga new app              # an executable
biga new util --lib       # a shared library (--static, --header and --module: other kinds)
biga new util --test      # a test, tests/test_util.cpp
biga new hello --example  # a program that shows how to use it, examples/hello.cpp
biga new speed --benchmark # a program that measures it, benchmarks/speed.cpp
```

Its `CMakeLists.txt` is usually one line. Every source file in the directory is
compiled, so there are no file lists to keep up to date:

```cmake
biga_make_exe(app DEPS myproj::util fmt::fmt)
biga_make_lib(util STATIC DEPS glm::glm PRIVATE_DEPS fmt::fmt)
biga_make_lib(net SHARED PRIVATE_DEPS asio::asio)
biga_make_lib(math HEADER_ONLY DEPS glm::glm)
biga_make_lib(encoder MODULE DEPS svt::svt)
biga_make_test(test_util DEPS myproj::util)
```

If you create a directory by hand, add it to `targets/CMakeLists.txt`:
`add_subdirectory(<name>)`.

## Kinds of library

| Kind | |
|---|---|
| `SHARED` | A `.so`, `.dylib` or `.dll`. |
| `STATIC` | An archive, linked into what uses it. |
| `HEADER_ONLY` | Only headers, nothing to compile. |
| `MODULE` | A plugin, loaded at run time: see [Plugins](#plugins). |

### Static or shared

A target is one kind of library in each build. To let who builds it choose, as many projects do:

```cmake
set(kind STATIC)
if(BUILD_SHARED_LIBS)
  set(kind SHARED)
endif()
biga_make_lib(core ${kind})
```

To ship both, build twice, with `-D BUILD_SHARED_LIBS=ON` and `OFF`, each in its own build
directory, and install each in its own prefix: the package of one would replace the other's.

A `SHARED` library with a `STATIC` one in its `DEPS` uses it, but doesn't export what it has.
So a `SHARED` library can have a small API of its own, in its own files, over a `STATIC`
one with the rest. For a plugin, see [this](#a-plugin-that-programs-can-also-have-inside).

## Keywords

| Keyword | For | |
|---|---|---|
| `DEPS` | all | What the target uses: [Linking](#linking). |
| `PRIVATE_DEPS` | `SHARED`, `STATIC` | What only the `.cpp` files use: [Linking](#linking). |
| `EXCLUDE` | all | Files or directories to leave out: [Which files are compiled](#which-files-are-compiled). |
| `ONLY_WINDOWS`, `ONLY_LINUX`, `ONLY_BSD`, `ONLY_MACOS`, `ONLY_UNIX` | all | Files of one system: [Files of one system](#files-of-one-system). |
| `LTO ON` or `LTO OFF` | compiled targets | Link-time optimization of this target: [LTO](#lto). |
| `PCH` | compiled targets | Precompiled headers: [Precompiled headers](#precompiled-headers). |
| `GUI` | executables | A desktop app: [Desktop apps](#desktop-apps). |
| `NO_INSTALL` | executables, libraries | Built, but not installed: [What is installed](install.md#what-is-installed). |
| `INSTALL` | libraries | Installed even if only `NO_INSTALL` targets use it. |
| `UNDEFINED_OK` | `MODULE` | It uses symbols of the program that loads it: [Plugins](#plugins). |
| `VERSION <x.y.z>`, `VERSION OFF` | `SHARED`, `STATIC` | Its own version, or none: [Version of SHARED libraries](#version-of-shared-libraries). |
| `DUPLICATE_OK` | `STATIC` | No warning about its copies: [One copy per shared lib](#one-copy-per-shared-lib). |
| `EXPORTS OWN`, `EXPORTS ALL` | `SHARED`, `STATIC` | The code has its own export macro, or none: [Code with its own way to export](#code-with-its-own-way-to-export). |
| `PRIVATE_HEADERS` | `SHARED`, `STATIC` | Headers that aren't for the library's users: [Private headers](#private-headers). |
| `LEGACY_INCLUDES` | libraries, not `MODULE` | Old include paths keep working: [Old include paths](#old-include-paths). |
| `INCLUDE_PREFIX` | installed libraries | Only for a published library you move to biga: [Includes your users already write](migrating.md#includes-your-users-already-write). |
| `ARGS` | `biga_make_test` | The test program's arguments: [Tests](#tests). |
| `LAUNCHER` | `biga_make_test` | The program that starts the test: [Tests](#tests). |
| `NO_CTEST` | `biga_make_test` | You add its tests to `ctest` yourself: [Tests](#tests). |
| `INTERNALS_OF` | `biga_make_test` | A library's unexported code: [Testing unexported code](#testing-unexported-code). |

## Linking

A target sees only what it lists. Nothing reaches it by accident.
[`biga link`](dependencies.md#biga-link-and-biga-unlink) edits these lists for you.

- `DEPS` is what the target uses. On a library, put here what its public headers
  use, because the library's users get it too.
- `PRIVATE_DEPS` is what only the library's `.cpp` files use. Its users don't see
  it. For a SHARED library, it isn't in the installed package either, except its own file
  when it is a shared library, which yours needs to start.

Link your own targets as `<project>::<name>` (`myproj::util`), not as `util`.
That name also works wherever CMake takes a target, such as the `COMMAND` of a
custom command or `$<TARGET_FILE:myproj::app>`.

### System libraries

Libraries without a CMake target go in by name. A prefix links one on that system
only:

```cmake
biga_make_lib(audio SHARED PRIVATE_DEPS windows:winmm macos:"-framework Cocoa" linux:${CMAKE_DL_LIBS})
```

The prefixes are `windows:`, `linux:`, `bsd:`, `macos:` and `unix:`, which is all but
Windows: [What each system word means](#what-each-system-word-means). `linux:${CMAKE_DL_LIBS}` is what code using `dlopen` needs on older
Linux systems.

For packages with CMake support, such as Qt or OpenSSL, see
[System packages](dependencies.md#system-packages).

### Only headers, or only linking

`$<COMPILE_ONLY:fmt::fmt>` gives a target the headers and definitions of a
dependency without linking it. `$<LINK_ONLY:fmt::fmt>` does the opposite. A plugin
that uses its host's interface needs the first one.

### Changing a target further

After a `biga_make_*` call, `${BIGA_TARGET}` is the target's real name. Use it for
plain CMake calls:

```cmake
biga_make_exe(app)
target_compile_definitions(${BIGA_TARGET} PRIVATE APP_NAME="demo")
```

Don't write the name by hand. A library's is `<project>_<name>`, and an
executable's changes when the project is inside another one.

### A shared library with missing symbols

A SHARED library that uses a symbol it doesn't link fails its own link, not the
program's. Usually a library is missing in its `DEPS` or `PRIVATE_DEPS`.

If it is on purpose (an `LD_PRELOAD` hook, a callback the app defines), allow it on
Linux with:

```cmake
target_link_options(${BIGA_TARGET} PRIVATE LINKER:-z,undefs)
```

## Including a library's headers

Include a library's headers as `<project>/<library>/<path in its directory>`:

```cpp
#include "myproj/util/geo/vec.hpp"   // targets/util/geo/vec.hpp
```

The path is the same once installed. You don't create the `myproj/util/`
directories: biga makes these paths work. Two libraries can both have a `types.hpp`
without conflict.

Inside the library, relative includes (`"vec.hpp"`) and includes from its own
directory (`"geo/vec.hpp"`) work too.

### Private headers

Every header of a library is installed, and must compile on its own. Say which ones are
only for the library's own code:

```cmake
biga_make_lib(util SHARED PRIVATE_HEADERS detail *Impl.hpp)
```

It takes the same patterns as `EXCLUDE`: files, or a directory. They also apply to the
library's [generated headers](#generated-headers). Your project's targets can
still include them, but they aren't installed, `biga doc` leaves them out, and
[`verify_headers`](#checking-includes) doesn't compile them. It fails if a public header
includes one, because users of the installed library don't have it.

## Exporting symbols

A SHARED library exports only what you mark with its macro,
`<PROJECT>_<NAME>_API`. biga generates the header that defines it:

```cpp
#include "myproj/util/export.hpp"

MYPROJ_UTIL_API int add(int a, int b);
```

`biga new <name> --lib` writes the include for you. In a STATIC library the macro is
empty, so changing the kind needs no code change.

An `undefined reference` to one of your own functions usually means it isn't
marked.

### Code with its own way to export

In a new library, use biga's macro. Existing code may already have an answer, and `EXPORTS`
keeps it. With either value biga doesn't generate `export.hpp`, so your library can have a
header with that name.

| | Use it when | What is exported |
|---|---|---|
| `EXPORTS OWN` | The code has its own export macro. | What that macro marks. |
| `EXPORTS ALL` | The code has no macro, such as code written only for Linux. | Everything. |

```cmake
biga_make_lib(Audio SHARED EXPORTS OWN)
set_target_properties(${BIGA_TARGET} PROPERTIES DEFINE_SYMBOL AUDIO_EXPORTS)
```

`DEFINE_SYMBOL` is what the code's macro looks for while the library itself is built. If
the macro needs another definition in a STATIC library, add it with
`target_compile_definitions(${BIGA_TARGET} PUBLIC AUDIO_STATIC)`.

**`undefined reference to typeinfo for ...`**, or to a function, when something links the
library: the code's macro is missing there. Code written on Linux often forgets it, as
nothing is hidden by default and it links anyway; exceptions are the usual ones. Either:

- Add the macro to that class or function. Windows needs it too.
- Or keep everything visible on Linux and macOS, as before:

  ```cmake
  set_target_properties(${BIGA_TARGET} PROPERTIES CXX_VISIBILITY_PRESET default VISIBILITY_INLINES_HIDDEN OFF)
  ```

  For C code, `C_VISIBILITY_PRESET default`.

With `EXPORTS ALL`, Windows DLLs export all functions, but not global variables: those
still need a macro.

### Singletons in headers

A static variable inside an inline function has one copy in each SHARED library
that calls it:

```cpp
static T& instance() { static T t; return t; }   // a different T in each library
```

For a single object, define the function in one library's `.cpp` and mark it with
the macro.

## One copy per shared lib

When two or more SHARED or MODULE libraries link the same static library, each gets
its own copy of it, globals included. A registry, a singleton or a logger's
settings are then different objects in each one. Configure warns, with the name of
the library and where it is copied.

- If it has state to share, make it SHARED. For your own library, use
  `biga_make_lib(<name> SHARED)`. For a dependency, use
  `OPTIONS BUILD_SHARED_LIBS=ON`.
- If each one can have its own copy, mark it `DUPLICATE_OK` in its `biga_make_lib` or
  `biga_import_dependency`. That is so for a library with nothing to share (fmt, for
  example), or if what each one keeps in it is its own business.

The mark is for that library, whoever links it: your targets, or another dependency. For
a dependency, it is also for what the library uses of its own repository, but not for the
rest of that repository, nor for other libraries it uses. With `DUPLICATE_OK` in
`absl::strings`, biga still warns about `absl::flags`, which keeps the program's options.

The other side of this: a SHARED library keeps the symbols of the static libraries
it links to itself, so they can't conflict with another copy in the program.

## Which files are compiled

| Files | Extensions |
|---|---|
| Sources | `.cpp .cc .cxx .c` |
| Headers | `.hpp .hh .hxx .h` |
| Inline code that headers include | `.inl .ipp .tpp .tcc` |
| C++20 modules | `.cppm .ixx .ccm .cxxm`: see [C++20 modules](#c20-modules) |
| Objective-C++ and Objective-C, on macOS only | `.mm .m` |
| Assembly, if the project enables it | `.S .s`: see [Assembly](#assembly) |
| Windows resources, on Windows only | `.rc` (icon, version info) |
| Qt resources, if the project finds Qt | `.qrc`: see [Qt](#qml-resources-and-shaders) |

Adding or removing a file reconfigures at the next build.

`EXCLUDE` leaves out files, headers too. It takes patterns relative to the target's
directory. A directory leaves out everything in it:

```cmake
biga_make_lib(osc STATIC EXCLUDE samples *_test.cpp)
```

A second `CMakeLists.txt` inside a target's directory is an error, unless its
directory is excluded.

### Assembly

`.S` and `.s` files are compiled like a `.cpp` if the project enables the language:

```cmake
project(myproj VERSION 0.1.0 LANGUAGES C CXX ASM)
```

Without `ASM` there, CMake ignores them. biga warns, with their names.

An assembly file is for one processor, and often for one system. Leave out the others with
`EXCLUDE`, or put `#if defined(__x86_64__)` or the like around their content, as a `.S` goes
through the preprocessor.

Visual Studio's compiler doesn't understand `.S`. biga leaves them out there, and says so. Nor does
it compile `.asm` files, on any system: they can be for MASM or for NASM. Enable yours
and add them:

```cmake
enable_language(ASM_MASM)
target_sources(${BIGA_TARGET} PRIVATE fast.asm)   # after biga_make_*
```

### Files of one system

`ONLY_WINDOWS`, `ONLY_LINUX`, `ONLY_BSD`, `ONLY_MACOS` and `ONLY_UNIX` name the files that only
that system compiles. They take the same patterns as `EXCLUDE`:

```cmake
biga_make_lib(gui STATIC
  ONLY_WINDOWS  osutils/windows quickunlock/WindowsHello.*
  ONLY_MACOS    osutils/macos quickunlock/TouchID.*
  ONLY_LINUX    osutils/linux
  DEPS          myproj::core)
```

- A file that isn't in any of them is compiled on every system.
- They are for headers too. On the other systems, a header isn't installed, and
  [`verify_headers`](#checking-includes) doesn't check it.
- For two systems, put the file in both. For Linux and BSD but not macOS, which CMake projects write
  as `if(UNIX AND NOT APPLE)`, that is `ONLY_LINUX` and `ONLY_BSD`.
- A pattern without files gives a warning, on every system.
- For what depends on an option of your project, use `if()` and `EXCLUDE`.

### What each system word means

The same for files and for [the prefixes in `DEPS`](#system-libraries). `UNIX` is what CMake means
by it: it includes the others.

| Files | `DEPS` | Linux | BSD | macOS | Windows |
|---|---|---|---|---|---|
| `ONLY_LINUX` | `linux:` | yes | | | |
| `ONLY_BSD` | `bsd:` | | yes | | |
| `ONLY_MACOS` | `macos:` | | | yes | |
| `ONLY_UNIX` | `unix:` | yes | yes | yes | |
| `ONLY_WINDOWS` | `windows:` | | | | yes |

BSD is FreeBSD, OpenBSD, NetBSD and DragonFly. biga itself isn't tested there.

### Sources shared by two programs

A directory is one target, so code that two programs use goes in a library, which both
list in `DEPS`. When it can't (it is compiled differently in each, or registers itself in a
global object and a static library would drop it), keep it in one program's directory and
add it to the other:

```cmake
# targets/tool_bootstrap/CMakeLists.txt; the files are in targets/tool/
biga_make_exe(tool_bootstrap)
target_sources(${BIGA_TARGET} PRIVATE ../tool/parse.cpp ../tool/emit.cpp)
```

### Globbing other files

`biga_glob` lists files that biga doesn't pick up itself, for the commands that take
them:

```cmake
biga_make_exe(app GUI DEPS Qt6::Quick)
biga_glob(qml *.qml qml/**/*.qml EXCLUDE qml/drafts)
qt_add_qml_module(${BIGA_TARGET} URI MyProj.App QML_FILES ${qml})
```

- Patterns and results are relative to the current directory.
- `*` and `?` stay inside one directory. `**` goes through all of them.
- `EXCLUDE` takes the same patterns, or a directory.
- `DIRS` lists directories instead of files.
- biga warns if a pattern matches nothing. New files reconfigure at the next build.

## Tests

Each source file directly in `tests/` is a test. It passes if it exits with 0.
`biga new geo --test` writes `tests/test_geo.cpp`.

```sh
biga test          # all of them
biga test geo      # one
```

`tests/CMakeLists.txt` lists what they all link:

```cmake
biga_make_tests(DEPS myproj::util myproj::geo)
```

Every test links all of them, and loads the shared ones when it starts. If one library is
slow to load or changes how tests behave, give its tests their own directory (below).

`geo.cpp` and `test_geo.cpp` both make a test named `test_geo`.

A test program that needs arguments gets them with `ARGS`, in its own directory (below):
`biga_make_test(test_net ARGS --port 8080 DEPS myproj::net)`.

A test that another program must start, such as one that needs its own D-Bus session, takes
that program and its arguments with `LAUNCHER`:

```cmake
biga_make_test(test_bus LAUNCHER dbus-run-session -- DEPS myproj::bus)
```

`biga test` and `ctest` run `dbus-run-session -- test_bus`. `biga run test_bus` runs the test
alone. For a script of yours, write its whole path: `${CMAKE_CURRENT_SOURCE_DIR}/run.sh`.

**Each test case on its own.** biga runs a test program once, as one test. Catch2 and
GoogleTest can list every case of the program instead. Use `NO_CTEST`, so that biga doesn't
add the program too:

```cmake
biga_make_test(test_net NO_CTEST DEPS myproj::net Catch2::Catch2WithMain)

biga_dep_source_dir(Catch2::Catch2WithMain catch2)
include(${catch2}/extras/Catch.cmake)
catch_discover_tests(test_net)
```

`biga test test_net` runs its cases. With GoogleTest, it is `include(GoogleTest)` and
`gtest_discover_tests(test_net)`. Configure warns if nothing adds tests.

**Tests that can't run on their own.** Some need a server, a database or somebody looking.
In a directory of `tests/`:

```cmake
biga_make_manual_test(db_test DEPS myproj::db)
```

It builds with the rest, so it can't go out of date unnoticed, but `biga test` and `ctest`
don't run it, and it is never installed. `biga list` shows it among the manual tests. You run
it when what it needs is there: `biga run db_test`, with its arguments after `--`:
`biga run db_test -- --host localhost`.

**Headers in `tests/`** are for all the tests. One with the name of a test, `geo.h` beside
`geo.cpp`, is only that test's. So Qt tests with their class in a header work as they are.

**Shared code** goes in `tests/common/`. It is compiled once, linked by each test,
and included as `"common/<file>"`.

**A test with its own files or dependencies** gets a directory,
`tests/test_<name>/`. Give it a `CMakeLists.txt` and add it to
`tests/CMakeLists.txt` with `add_subdirectory(test_<name>)`:

```cmake
biga_make_test(test_net DEPS myproj::net myproj::tests_common)
```

`myproj::tests_common` is what `tests/common/` holds. If several directories call
`biga_make_tests`, it is the first one's.

Tests go in `tests/`. An `add_test()` in a directory under `targets/` runs too, but
configure warns.

### Tests of a dependency

The tests of your dependencies aren't built and don't run: their authors run them. If a dependency
is your own code in another repository, you may want them in `biga test`. It takes two steps, both
plain CMake:

1. Turn them on with the dependency's own option:

   ```cmake
   # cmake/biga/deps.cmake
   biga_import_dependency(mylib::mylib GITHUB me/mylib TAG v1.0 OPTIONS MYLIB_BUILD_TESTS=ON)
   ```

2. In `tests/CMakeLists.txt`, build its test programs and add its list of tests to yours:

   ```cmake
   add_custom_target(mylib_tests ALL DEPENDS test_a test_b)     # the names of its test targets
   get_target_property(dir test_a BINARY_DIR)
   set_property(DIRECTORY APPEND PROPERTY TEST_INCLUDE_FILES ${dir}/CTestTestfile.cmake)
   ```

`TEST_INCLUDE_FILES` is a CMake property: `ctest` reads those files too. Every `add_test()` in the
directory of `test_a` and below then runs with yours. This needs the dependency built with your
project, so it doesn't work with [`BIGA_DEPS_CACHE`](dependencies.md).

## Examples

Each source file directly in `examples/` is a program that shows how to use your code, or
that you try things with. `biga new hello --example` writes `examples/hello.cpp`.

```sh
biga run hello
```

They build with the rest of the project, so they can't go out of date unnoticed, but they are
never installed, and a parent project doesn't build them. `biga run` without a name still
runs the project's own executable.

`examples/CMakeLists.txt` lists what they all link (`biga link util examples`):

```cmake
biga_make_examples(DEPS myproj::util)
```

A header there is for all of them. An example with more files gets a directory,
`examples/<name>/`, with `biga_make_exe(<name> NO_INSTALL ...)` in its `CMakeLists.txt`, and an
`add_subdirectory(<name>)` in `examples/CMakeLists.txt`.

## Benchmarks

Programs that measure your code go in `benchmarks/`. They work as the
[examples](#examples) do: one program for each source file, which is never installed.

```sh
biga new speed --benchmark        # benchmarks/speed.cpp
biga link util benchmarks         # what they all link
biga run --preset release speed
```

```cmake
biga_make_benchmarks(DEPS myproj::util benchmark::benchmark)
```

`biga run` says so when a benchmark is a debug build, as its times say little. If you use a
library such as Google Benchmark, `biga add google/benchmark --dev` adds it: a parent project
doesn't fetch it.

## Testing unexported code

Test a library through its public API by default. It is what its users call, and
those tests survive a refactor. For code that is hard to reach that way, there are
two options.

**Split the library.** A test can't link what a SHARED library doesn't export, but a
STATIC one has no such limit. Put the code there, and link it from both:

```cmake
biga_make_lib(util_core STATIC)                                  # targets/util_core/
biga_make_lib(util SHARED PRIVATE_DEPS myproj::util_core)        # targets/util/
biga_make_test(test_util_core DEPS myproj::util_core)            # tests/test_util_core/
```

A test that links both libraries has two copies of the core's static variables, so
link only one of them.

**Use `INTERNALS_OF`** when you can't split it. The test gets all the library's
code, already compiled, instead of linking the library:

```cmake
biga_make_test(test_util INTERNALS_OF myproj::util)
```

The test includes the library's headers as usual (`"myproj/util/detail.hpp"`) and
can call anything in them. Two limits:

- It works only with your project's SHARED libraries.
- The test can't also link the library, directly or through another one. Configure
  stops if it does.

Keep it as an exception. Such a test passes even when a public function lacks its
export macro, so keep another test with the library in `DEPS`.

## Checking includes

```sh
biga build verify_headers
```

It isn't part of a normal build. The template's CI runs it. It fails on:

- A public header that doesn't compile on its own. It is missing an include, or it is for another
  system: then list it in [`ONLY_WINDOWS` or the like](#files-of-one-system).
- A public header that includes one of the library's [private headers](#private-headers).
- A `../` include that leaves the target's directory, such as
  `"../util/detail.hpp"` in `targets/app/`. It skips `DEPS`, so nothing gets
  linked. List the library and include `"myproj/util/detail.hpp"`. In tests, share
  files through `tests/common/`.

At the end it says how many public headers of each library it checked. It also says which
ones it can't check: those in an include directory you added with
`target_include_directories`.

It also says, without failing, when a dependency of a shared or static library is in the
wrong list:

- In `DEPS`, but no public header includes it. If only the `.cpp` files use it,
  `biga link fmt util --private` moves it to `PRIVATE_DEPS`. Users of your library then
  don't need it.
- In `PRIVATE_DEPS`, but a public header includes it. That header doesn't compile for
  users of your library: `biga link fmt util` moves it to `DEPS`.

Headers with inline code aren't compiled on their own, as another header includes them: `.inl`,
`.ipp`, `.tpp` and `.tcc`, and those whose name ends in `-inl.h`.

When biga can't be sure, the line starts with `maybe:` and gives the reason: a header
includes a macro, imports a module, or includes the library inside an `#if`. Also for a header of
`PRIVATE_HEADERS` inside an `#if`: it may be for another system. It is said
once, not at every run, so you can ignore it if it's fine.

Headers in the directories that the compiler always searches, such as `/usr/include`, don't
count as a dependency's: `stdio.h` is there too.

A `../` that stays inside the target is fine, and so is a commented-out include. One
under `#if 0` still counts.

## What every target gets

| | How to change it |
|---|---|
| C++23, exactly | `set(BIGA_CXX_STANDARD 20)` before `biga_post_project()` |
| Strict warnings | `biga build --warnings baseline`, or [`BIGA_EXTRA_WARNINGS`](configuration.md#customizing) |
| Hardening against memory bugs | `biga build --no-hardening`: [Hardening](configuration.md#hardening) |
| LTO in release and profile builds, except in STATIC libraries | `biga build --no-lto`, or `LTO OFF` |
| Hidden symbols | [Exporting symbols](#exporting-symbols) |
| Position-independent code | |

Sanitizers, warnings as errors and clang-tidy are off until you ask for them: see
[Configuration](configuration.md#presets-and-checks).

These settings are for your targets only. Dependencies share the compiler cache, the
linker, position-independent code and the output directories, and nothing else.
Users of your installed libraries only get the C++ standard.

## Plugins

A `MODULE` is a library the app loads at run time, with `dlopen` or Qt's
`QPluginLoader`. No target links it.

```cmake
biga_make_lib(encoder MODULE DEPS svt::svt)
```

```cpp
#include "myproj/encoder/export.hpp"

extern "C" MYPROJ_ENCODER_API int encoder_init();
```

- Its file has no project prefix (`libencoder.so`, `encoder.dll`), so you can load
  it by name. Two plugins with the same name stop configure.
- It is built next to the executables and installed in `bin/`.
- It takes `DEPS`, not `PRIVATE_DEPS`.
- A symbol that none of its `DEPS` has stops the link, as in a `SHARED` library. Without
  that, the error would come when the app loads it. If the symbol is of the program that
  loads the plugin, as in a Python or Node extension, add `UNDEFINED_OK`. On Windows it
  changes nothing: a DLL always needs all its symbols.

To put it in a subdirectory, both built and installed:

```cmake
set_target_properties(${BIGA_TARGET} PROPERTIES
  LIBRARY_OUTPUT_DIRECTORY ${CMAKE_RUNTIME_OUTPUT_DIRECTORY}/plugins)
```

If the app loads a library and other plugins link it too, make it `SHARED`, with the same
line. It is installed in that subdirectory, and everything that links it finds it there.
Any other `SHARED` library is installed in `lib/` (its DLL, in `bin/`). On Windows, set
`RUNTIME_OUTPUT_DIRECTORY` too, and don't link it from an executable: Windows doesn't look
for DLLs in subdirectories, and configure warns.

On macOS, each `GUI` app's bundle also gets a copy of a `MODULE`, in `Contents/PlugIns/` with the
same subdirectory. The app must look there: `<exe dir>/../PlugIns/plugins`. Qt does
it for you. biga doesn't sign bundles, so sign the installed one.

### A plugin that programs can also have inside

Put the code in a `STATIC` library, and in the plugin only what the app calls to load it:

```cmake
biga_make_lib(json_core STATIC)                         # targets/json_core/: all the code
biga_make_lib(json MODULE DEPS myproj::json_core)       # targets/json/: one file
biga_make_exe(app DEPS myproj::json_core)               # has it inside
```

```cpp
// targets/json/json.cpp
#include "myproj/json/export.hpp"
#include "myproj/json_core/json_core.hpp"

extern "C" MYPROJ_JSON_API int json_init() { return json_core_init(); }
```

The code is compiled once, and the plugin exports only `json_init`. Don't leave that function in the
library: a plugin doesn't export what it takes from a static one, so the app wouldn't find it.

### File names of other libraries

Other libraries are named `lib<project>_<name>` (`libmyproj_util.so`). If something
loads one by name, rename it:

```cmake
set_target_properties(${BIGA_TARGET} PROPERTIES OUTPUT_NAME util)
```

### Version of SHARED libraries

With `project(myproj VERSION 1.4.2)`, a SHARED library is built as
`libmyproj_util.so.1.4.2`, with `libmyproj_util.so.1` and `libmyproj_util.so`
linking to it (`libmyproj_util.1.dylib` on macOS; a DLL's name doesn't change).
Programs load `libmyproj_util.so.1`, so version 2 can be installed next to it and is
never loaded in its place.

While the major is 0, a new minor counts as incompatible too: `libmyproj_util.so.0.4`.
Raise the version when you break the ABI.

A library can have its own version, or none:

```cmake
biga_make_lib(util SHARED VERSION 5.0.1)   # libmyproj_util.so.5
biga_make_lib(util SHARED VERSION OFF)     # just libmyproj_util.so
```

It does nothing in a STATIC library, so you can write it once if the kind is an option of your
project.

## Desktop apps

```cmake
biga_make_exe(app GUI DEPS Qt6::Widgets)
```

- **Windows**: no console window opens. `main()` is still the entry point, and what
  it prints goes nowhere.
- **macOS**: the app is an `.app` bundle. `biga run` and `biga install` handle it.
- **Linux**: nothing changes.

### Icon

| System | |
|---|---|
| Windows | A `.rc` file in the target's directory that names the `.ico`: `1 ICON "app.ico"`. |
| macOS | An `.icns` file in the target's directory. If there are several, the app's is `<name>.icns`, or the one in `MACOSX_BUNDLE_ICON_FILE`, set before `biga_make_exe`. |
| Linux | A `.desktop` file and an image in `share/icons/`. biga doesn't install them: add `install(FILES ...)` rules. |

The icon of a running window is set by your toolkit, for example with
`QGuiApplication::setWindowIcon`.

### Info.plist on macOS

CMake writes the bundle's `Info.plist`, with the executable's name and the
project's version. Set the identifier yourself, because signing needs it:

```cmake
set_target_properties(${BIGA_TARGET} PROPERTIES MACOSX_BUNDLE_GUI_IDENTIFIER com.acme.app)
```

For keys CMake doesn't have, such as `NSCameraUsageDescription`, put your own
`Info.plist` in the target's directory. It can use CMake's variables, such as
`${MACOSX_BUNDLE_ICON_FILE}`.

## LTO

Link-time optimization is on in release and profile builds, for every target
except STATIC libraries. `LTO OFF` turns it off for one target, and
`biga build --no-lto` for all of them.

You can turn it on for a STATIC library that isn't installed:

```cmake
biga_make_lib(mathcore STATIC NO_INSTALL LTO ON)
```

This helps when many small functions are called across files. It also makes every
link slower, because each executable and test optimizes the library again.

- An installed STATIC library can't have it: its archive would only link with the
  same compiler. Configure stops.
- Targets that link it shouldn't be `LTO OFF`. With Clang, their link fails with
  most linkers. Configure warns. The same goes for an `LTO OFF` test with
  `INTERNALS_OF`.
- Don't set `CMAKE_INTERPROCEDURAL_OPTIMIZATION`: biga targets ignore it, and
  configure warns.

With Clang and GCC 15 or 16, the build directory keeps what each link optimized, so
the next one only redoes what changed. This doesn't work under a path with spaces.

## Precompiled headers

```cmake
biga_make_exe(app PCH pch.hpp <vector>)
```

They are used only with `biga build --pch` or `BIGA_USE_PCH`. By default they are off:
ccache already makes most rebuilds fast, and a build without them shows that each
file includes what it uses. They help in builds from scratch, such as CI.

Users of a library don't get its precompiled headers. `verify_headers` and
clang-tidy never use them.

## Unity builds

A unity build compiles several `.cpp` files as if they were one, which can be much faster from
scratch. It is a property of CMake's:

```cmake
biga_make_lib(core STATIC)
set_target_properties(${BIGA_TARGET} PROPERTIES UNITY_BUILD ON)
```

For all your targets, and not your dependencies, `set(CMAKE_UNITY_BUILD ON)` after
`biga_post_project()`.

Files that are fine on their own may not compile together: two with a static function of the same
name, or a macro that one of them leaves defined. Leave those out:

```cmake
set_source_files_properties(parser.cpp PROPERTIES SKIP_UNITY_BUILD_INCLUSION ON)
```

A change in one file compiles again all those with it, so it is better for CI than for daily work.

## Generated headers

Write them to `${BIGA_GENERATED_DIR}`. Every target includes that directory:

```cmake
configure_file(version.hpp.in "${BIGA_GENERATED_DIR}/myproj/version.hpp")
```

```cpp
#include "myproj/version.hpp"
```

Those under a library's include path are its headers, as the ones in its directory: they are
installed, unless `PRIVATE_HEADERS` names them. The others aren't installed (with
[`INCLUDE_PREFIX .`](migrating.md#includes-your-users-already-write), all are that library's).

```cmake
biga_make_lib(util SHARED PRIVATE_HEADERS config.hpp)
configure_file(version.hpp.in "${BIGA_GENERATED_DIR}/myproj/util/version.hpp")   # installed
configure_file(config.hpp.in "${BIGA_GENERATED_DIR}/myproj/util/config.hpp")     # not installed
```

If several libraries have `INCLUDE_PREFIX .`, biga can't tell whose a header is, and each installs it.
Add it to its library's sources, and it goes with that one alone:

```cmake
configure_file(config.h.in "${BIGA_GENERATED_DIR}/config.h")
target_sources(${BIGA_TARGET} PRIVATE "${BIGA_GENERATED_DIR}/config.h")
```

The install takes what is in that directory. If you rename a generated header, the old one is
there until you delete the build directory.

If an installed header includes a generated one that isn't, such as `myproj/version.hpp` above,
write it under the library's path, or install it yourself.

You can't write into the source tree after `biga_post_project()`: CMake stops.

## Code copied into vendor/

Import a library if you can: [Dependencies](dependencies.md). To have the sources of your
imports in your repository, use [`biga vendor`](dependencies.md#biga-vendor), which writes
`cmake/biga/vendor/`. `vendor/` is another thing: a directory you make for third-party code
that has no repository to import, such as a header generated for your project or a file you
found and changed.

If the directory exists, it is the target `<project>::vendor`. List it where you use it:

```cmake
biga_make_lib(util SHARED PRIVATE_DEPS myproj::vendor)
```

Its headers give no warnings. They aren't installed either, so an installed library
must have it in `PRIVATE_DEPS`. Configure stops otherwise.

## Old include paths

`LEGACY_INCLUDES` helps while you move existing code to biga. A library's headers can
then also be included as `"util/<path>"` and `"<path>"`:

```cmake
biga_make_lib(util STATIC LEGACY_INCLUDES)              # from its directory
biga_make_lib(util STATIC LEGACY_INCLUDES detail geo)   # also from these subdirectories
biga_make_lib(util STATIC LEGACY_INCLUDES **)           # from every one with a header
```

Another library's header with the same name can hide one of these, so configure
warns until you remove the keyword. It works only in the build, not for users of
the installed library.

## C++20 modules

Module files (`.cppm .ixx .ccm .cxxm`) in a target's directory are compiled into it.
Implementation units (`module myproj.math;`) go in normal `.cpp` files.

```cpp
// targets/mathm/math.cppm
module;
#include "myproj/mathm/export.hpp"
export module myproj.math;
export import :ops;   // the partition in ops.cppm
export MYPROJ_MATHM_API int add(int a, int b);
```

You need:

- C++20 or later (`BIGA_CXX_STANDARD`).
- Clang 16+ with `clang-scan-deps`, GCC 14+ or MSVC 19.34+. clang-cl needs a newer
  CMake than 3.28. Apple's Clang doesn't work yet.
- Ninja 1.11+ or Visual Studio 17.4+.

Configure stops and says why if something is missing.

Good to know:

- A HEADER_ONLY library can't have modules.
- Name modules after the target, `<project>.<name>`, so they are unique.
- Modules for tests go in `tests/common/`, not directly in `tests/`.
- clang-tidy skips targets that use modules.
- `import std;` isn't set up.

**Installing** a library that exports modules needs CMake 3.29+, and so does using
it. Its users compile the modules again, so they need the same C++ standard and
`set(CMAKE_CXX_EXTENSIONS OFF)`.

## Qt

Find Qt in `cmake/biga/deps.cmake`, one line per module:

```cmake
biga_find_dependency(Qt6::Widgets VERSION 6.5 COMPONENTS Widgets)
```

Then call `qt_standard_project_setup()` after `biga_post_project()` in the root
`CMakeLists.txt`. It turns on `AUTOMOC` and `AUTOUIC`.

### Q_OBJECT in a library's headers

Put classes with `Q_OBJECT` in a SHARED library. A HEADER_ONLY one doesn't run moc,
so the class has no meta-object, and configure warns. A STATIC one would be copied
into each shared library that links it, and signals and `qobject_cast` fail between
copies.

If a header-only library must stay so for now, one consumer can list its headers:
`target_sources(${BIGA_TARGET} PRIVATE ...)`. This is safe only while a single
target does it. Configure still warns.

### QML, resources and shaders

A `.qrc` in a target's directory is compiled into it, like a `.cpp`. Two cases need something more:

- In a STATIC library, the linker drops the resources if no code names them. Write
  `Q_INIT_RESOURCE(icons);`, for `icons.qrc`, in a function outside any namespace, and call it
  from the program.
- If a `.qrc` lists a file that isn't there, biga leaves it out and says so. When the build makes that
  file, such as a `.qm` translation, `EXCLUDE` the `.qrc` and pass it to `qt_add_resources()`
  after `biga_make_*`.

biga doesn't compile QML or shaders. List those files, or find them with
[`biga_glob`](#globbing-other-files), and pass them to Qt's commands after
`biga_make_*`:

```cmake
biga_make_lib(ui SHARED DEPS Qt6::Quick)
qt_add_qml_module(${BIGA_TARGET} URI MyProj.Ui QML_FILES Main.qml)
```

- Don't pass `SOURCES`: the target already has its C++ files.
- A library's real name is `<project>_<name>`, so its QML plugin target is
  `<project>_<name>plugin`.
- For Qt Creator and other tools to find your QML modules, give them one root, after
  `qt_standard_project_setup()`:
  `set(QT_QML_OUTPUT_DIRECTORY ${CMAKE_BINARY_DIR}/qml)`.
- biga doesn't install Qt's QML plugin targets. A library the app links doesn't need
  its plugin. For others, use `qt_generate_deploy_qml_app_script()`.

### Shipping Qt

On Windows, the build copies the Qt DLLs you link next to each executable, so you
can remove your own copy step. Plugins and QML modules aren't linked, so they aren't
copied. Qt's `qt_generate_deploy_app_script()` installs all of it.
