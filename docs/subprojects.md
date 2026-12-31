# Monorepo, subprojects, biga inside biga

How a biga project grows, and what changes when another project includes it.

## Many targets in one project

A biga project can hold one executable or many apps and libraries: one directory
each under `projects/`. Each target lists only what it uses. Dependencies are
fetched and built once, and shared by all of them.

## Under any CMake project

Any CMake project can add a biga project and link its libraries:

```cmake
add_subdirectory(myproj)
target_link_libraries(app PRIVATE myproj::util)
```

The biga project then leaves the top level to its parent:

- Its dependencies are fetched into `.deps/` in the parent's root, shared by every
  biga project in it. git ignores that directory without touching the parent's
  `.gitignore`: biga puts one inside when it creates it. `BIGA_DEPS_DIR` moves it. Those
  [built once per machine](dependencies.md#build-dependencies-once) aren't there.
- Those only for its tests ([`DEV`](dependencies.md#only-for-tests)) aren't fetched.
- It registers no tests and writes no `compile_commands.json`.
- A dependency that the parent has already is used, not fetched again.
  See [below](#dependencies-the-parent-has).
- It installs only what the parent's executables load: its SHARED and MODULE
  libraries, and the SHARED dependencies they link. All of them, as biga can't see which ones a
  program loads by itself. Mark `NO_INSTALL` those that aren't for others. The parent can
  [ask for the rest](#installing-it-with-the-parent).

### Installing it with the parent

If the parent is a library whose users also need yours, turn on `<project>_INSTALL`
before adding it:

```cmake
set(myproj_INSTALL ON)
add_subdirectory(myproj)
```

`cmake --install` then puts in the parent's prefix all that `myproj` installs by itself:
libraries, headers, executables, its CMake package, and the dependencies the package
needs. `find_package(myproj)` works from there. Only CPack is left to the parent.

Its executables keep their names. If the parent has a program with the same name, or
another project it adds has one, configure says so: set the `OUTPUT_NAME` of one.

To install `myproj` without its dependencies:

```cmake
set(myproj_INSTALL ON)
set(myproj_INSTALL_DEPS OFF)
add_subdirectory(myproj)
```

`myproj`'s package then looks for them with `find_dependency()`, so whoever uses it must
have them. `-D myproj_INSTALL_DEPS=OFF` does the same, also when `myproj` is the
top-level project: for a Linux distribution's package, for example.

### Dependencies the parent has

If the parent has a dependency of `myproj` when it adds it, from `add_subdirectory()`,
`FetchContent` or `find_package()`, `myproj` uses that one:

```cmake
add_subdirectory(fmt)       # before myproj
add_subdirectory(myproj)    # its import of fmt::fmt takes the parent's
```

The configure log says so, with both versions:

```
Parent's copy -> fmt::fmt 11.0.2 (app has it, and myproj's import is 12.1.0)
```

A `biga_find_dependency` also takes the parent's, when the library isn't in the system.

The `TAG`, `OPTIONS` and `PATCH` of the import don't apply to it. Installing it is the
parent's job:

| The parent | `myproj_INSTALL_DEPS` | fmt |
|---|---|---|
| Has fmt | Any | The parent's. `myproj` doesn't install it. |
| Doesn't have it | `ON` (default) | `myproj` fetches it and installs it. |
| Doesn't have it | `OFF` | `myproj` fetches it to build, and doesn't install it. |

Many libraries turn off their install rules inside another project. If `myproj` is
installed and the parent has fmt, the parent needs `set(FMT_INSTALL ON)` before adding
fmt, or its users need a fmt of their own.

## biga inside biga

When the parent is a biga project too, both share one biga and one copy of each
dependency:

- **biga**: the child uses the parent's. Configure stops if the child doesn't
  accept that version.
- **Dependencies**: the first import of a dependency wins. If the child asks for another
  version, configure [says so](dependencies.md#two-versions-of-one-dependency).
- **Installing**: if the `DEPS` of an installed library have one of the child's, the
  child's package goes along, with the libraries needed and their headers. Who uses
  yours needs nothing else.
- **Executables**: the child's get its project name as a prefix (`child_app`), so
  names don't collide.
- **Options**: the parent's `BIGA_*` options apply to the whole tree. A default the
  child sets for itself isn't applied, and the configure log says so if it
  differs.
- **C++ standard**: each project sets its own with
  [`BIGA_CXX_STANDARD`](configuration.md#customizing). One that doesn't takes the
  parent's: set it if your code needs a newer one.
