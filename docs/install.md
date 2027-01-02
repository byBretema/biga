# Install and package

How to install what you built, make an archive of it, and use your libraries from
another CMake project.

```sh
biga install --release      # into .install/release/
biga package --release      # .tar.gz (.zip on Windows) in .build/release/packages/
```

The install tree has your executables, your libraries and their public headers.
It also has the dependencies your installed libraries expose, built with the same
patches and options as in your build. If there are libraries, it includes a CMake
package.

## Using it from another project

```cmake
find_package(myproj REQUIRED)    # with CMAKE_PREFIX_PATH pointing at the install tree
target_link_libraries(app PRIVATE myproj::util)
```

`find_package(myproj 1.2)` accepts 1.2 and later versions of the same major. To
change that rule:

```cmake
biga_setup_export(COMPATIBILITY SameMinorVersion)
```

It takes CMake's modes: `SameMajorVersion` (the default), `SameMinorVersion`,
`AnyNewerVersion` and `ExactVersion`.

Each library is also a component. `find_package(myproj REQUIRED COMPONENTS util)` stops if
the package has no `util`, and lists the ones it has. It searches only for the dependencies of
the libraries that you name, and of those they use: without `COMPONENTS`, for all of them. So
name every library that you link.

## Using it without CMake

Other build systems find libraries with `pkg-config`. This installs a `.pc` file for each
of your libraries, in `lib/pkgconfig/`:

```cmake
biga_setup_export(PKGCONFIG)
```

```sh
export PKG_CONFIG_PATH=<install tree>/lib/pkgconfig
c++ main.cpp $(pkg-config --cflags --libs myproj_util)
```

- Each one is named like the library's file, without `lib` and the extension.
- It lists all the user must link, with the libraries the package bundles. `--static` isn't
  needed.
- The install tree can be moved.
- With `SHARED` libraries in a directory where the system doesn't look, the program also needs
  their path to start: `LD_LIBRARY_PATH`, or `-Wl,-rpath,<install tree>/lib` when it is linked.
- A definition with quotes or spaces, such as `NAME="a b"`, comes escaped. Makefiles and Meson
  read it right. In a shell, `$(pkg-config ...)` doesn't: use `eval`.
- System packages found with `biga_find_dependency()` are written as they were on your
  machine. Build the package on a system like the user's.

### A `.pc` file with another name

If your users already ask `pkg-config` for a name that isn't the library's, keep your own file.
Leave out `PKGCONFIG`, and write the file with `@VARIABLES@` where CMake has to fill something in:

```
# libfoo.pc.in
prefix=${pcfiledir}/../..
libdir=${prefix}/@CMAKE_INSTALL_LIBDIR@
includedir=${prefix}/@CMAKE_INSTALL_INCLUDEDIR@

Name: foo
Description: @PROJECT_DESCRIPTION@
Version: @PROJECT_VERSION@
Libs: -L${libdir} -lmyproj_util
Cflags: -I${includedir}
```

Then two lines of plain CMake, in the library's `CMakeLists.txt`:

```cmake
configure_file(${PROJECT_SOURCE_DIR}/libfoo.pc.in libfoo.pc @ONLY)
install(FILES ${CMAKE_CURRENT_BINARY_DIR}/libfoo.pc DESTINATION ${CMAKE_INSTALL_LIBDIR}/pkgconfig)
```

If the library is `STATIC`, add what it links to `Libs`: biga can't do it in your file.

## Installing somewhere else

`biga install` and `cmake --install` use the preset's `installDir`, `.install/<preset>/`.
To install in another place once, give it then:

```sh
cmake --install .build/release --prefix /opt/myproj
```

To always use another one, write it in a preset of yours, in `CMakePresets.json`:

```json
"configurePresets": [
  {"name": "package", "inherits": "release", "installDir": "/usr"}
]
```

Don't use `-D CMAKE_INSTALL_PREFIX=/usr`: `installDir` puts its own back the next time the
preset configures. You need the preset if your code has the path in it, through
`CMAKE_INSTALL_FULL_DATADIR` or the like, because `--prefix` comes too late for that.

## What is installed

Every executable and library in `targets/`, with two exceptions:

- Targets marked `NO_INSTALL`: internal tools, benchmarks.
- Libraries that only `NO_INSTALL` targets link. Nothing installed uses them, so
  they are left out too. `INSTALL` keeps one.

```cmake
biga_make_exe(keygen NO_INSTALL DEPS myproj::crypto)  # internal tool
biga_make_lib(crypto STATIC)                          # only keygen links it: not installed
biga_make_lib(codec SHARED INSTALL)                   # only a NO_INSTALL benchmark links it: kept
```

For a library:

| Linked by | Installed |
|---|---|
| Nothing, or only tests | Yes: it is what the project ships. |
| An installed executable or library, directly or through others | Yes |
| Only `NO_INSTALL` targets, or libraries left out by this rule | No, unless `INSTALL` |

`MODULE` libraries are installed unless they are `NO_INSTALL`.

The `Export` section of the configure log lists what is installed and what isn't,
and why. Configure stops if an installed target needs a `NO_INSTALL` one, and says
which libraries lead to it. One that only gives its headers (`PRIVATE_DEPS $<COMPILE_ONLY:myproj::x>`) isn't needed.

## Runtime and development files

A plain install has everything. Each file is also in one of two CMake install
components, to install or package them apart:

| Component | |
|---|---|
| `Runtime` | What runs: executables, SHARED and `MODULE` libraries, [runtime files](dependencies.md#files-loaded-at-run-time). |
| `Development` | What building against your libraries needs too: headers, static and import libraries, the `libmyproj_util.so` link, the CMake package. |

```sh
cmake --install .build/release --component Runtime --prefix <dir>
```

One package each (`myproj-runtime` and `myproj-development`), before
`biga_setup_export()`:

```cmake
set(CPACK_GENERATOR DEB)
set(CPACK_PACKAGE_CONTACT "me@example.com")   # DEB requires it
set(CPACK_DEB_COMPONENT_INSTALL ON)   # CPACK_RPM_..., CPACK_ARCHIVE_... for others
```

The `Development` DEB then depends on the `Runtime` one.

A dependency goes whole into one: `Runtime`, headers included, if your targets load
a SHARED library of it, else `Development`. Your own `install()` calls need their
`COMPONENT`, or they go in a third one, `Unspecified`.

## Apps: no package

An app whose libraries are only for itself doesn't need to ship headers or a CMake
package:

```cmake
biga_setup_export(NO_PACKAGE)
```

The install then has only what runs: executables, `MODULE` and SHARED libraries,
[runtime files](dependencies.md#files-loaded-at-run-time) and SHARED dependencies.
A SHARED dependency installs through its own rules, which may add its headers.

A project with only executables gets no package even without `NO_PACKAGE`.

## Dependencies in the package

- A dependency is installed with its own rules, without its man pages.
- The package finds the dependencies it bundles before others on the system.
- If the consumer already loaded another version of a compiled dependency,
  configure stops and names both versions.
- Packages found with [`biga_find_dependency()`](dependencies.md#system-packages)
  aren't bundled. The package looks for them again on the consumer's machine. If you found
  one with a `Find<name>.cmake` of your own, in `CMAKE_MODULE_PATH`, it goes in the package.
- A dependency that your dependencies use, and you don't, is bundled too.
- `-D <project>_INSTALL_DEPS=OFF` bundles none: the package looks for them on the consumer's
  machine.
- For packages you found with a plain `find_package()`, say so:
  `biga_setup_export(PACKAGES Qt6)`.

### Licenses of the dependencies

Most licenses ask you to ship their text with the binaries. biga installs the ones of
the dependencies whose code is in what you install, which the package then has too:

```
share/licenses/fmt/LICENSE
share/licenses/zlib/LICENSE
```

- It takes the `LICENSE`, `COPYING`, `NOTICE` and similar files at the root of each
  dependency's sources, or of a [prebuilt library](dependencies.md#prebuilt-libraries)'s
  `DIR`. Third-party code that a library keeps in its own directories isn't looked at.
- Those of dependencies you don't ship, such as the ones only your tests use, aren't
  there. Neither are those of system packages, nor of what you copied into `vendor/`.
- Configure warns when a dependency has none, for you to look for its terms.

`-D BIGA_INSTALL_LICENSES=OFF` turns it off.

The rest of what a dependency puts in `share/doc/` (manuals, PDFs) isn't installed, nor its
man pages. A license there stays: biga knows it by its file's name.

### "requires target ... that is not in any export set"

CMake prints this when a dependency of an installed library has no install rules.
Many libraries turn them off when they are built inside another project. If biga can tell why,
it warns before, with the dependency's name, the condition in its CMake that isn't met, and the
option that would change it. It reads the dependency's CMake files without running them, so it can be
wrong. To fix it, do one of these:

- Turn the rules on with the dependency's own switch, for example
  `OPTIONS FMT_INSTALL=ON`. `biga link` finds it and adds it for you, when it is what
  puts the dependency in `DEPS`.
- Move the dependency to `PRIVATE_DEPS` of a SHARED library, so consumers don't
  need it.

Header-only dependencies don't have this problem: biga installs their headers itself.
Neither do those that install their libraries without a CMake package, such as Brotli.

### A dependency without a CMake package

If a dependency installs its libraries but no package, `find_package` can't find them. biga
puts them in your project's package, and says so in the `Export` section. Whoever uses your
library needs nothing else.

A library can be in one package only. If two biga projects, one inside the other, install
libraries that use that dependency, configure stops: give it a package with `PATCH` in its
import, or have it in `PRIVATE_DEPS` of a SHARED library in one of them.

### A dependency that needs its components named

Some packages don't create their targets unless `find_package` names them. Your project
builds, and whoever uses its package gets an error. With only zlib's static library:

```
Target ZLIB::ZLIB not created [...] specify COMPONENTS static
```

Give them in the import, and your package asks for them:

```cmake
biga_import_dependency(ZLIB::ZLIBSTATIC GITHUB madler/zlib TAG v1.4
  OPTIONS ZLIB_BUILD_SHARED=OFF
  COMPONENTS static)
```

## CMake functions for your users

If your library comes with CMake functions, install their file next to the package.
`find_package(myproj)` loads it, after your targets:

```cmake
install(FILES cmake/MyprojTools.cmake
  DESTINATION ${CMAKE_INSTALL_LIBDIR}/cmake/myproj COMPONENT Development)
```

Every `.cmake` file there is loaded, except find modules (`Find<name>.cmake`) and other packages'
(`<name>Config.cmake`). Install in a subdirectory one that your users have to `include()`
themselves.

## Inside another project

A project that has yours with `add_subdirectory()` installs only what its executables load.
With `<project>_INSTALL` it installs yours whole:
[Installing it with the parent](subprojects.md#installing-it-with-the-parent).

If your project had an option for this with another name, keep it:

```cmake
set(myproj_INSTALL ${MYPROJ_INSTALL})   # before biga_setup_export()
```

## Moving, signing and sanitizers

- The install tree can be moved: executables find the shared libraries by relative
  path.
- Installing changes that path inside each binary, so installed files differ from
  the built ones. Sign or hash them after `biga install`, not after the build.
- Don't ship a build with a sanitizer on. It installs, with a warning, but its
  libraries bring the sanitizer to whatever links them. That is useful only to
  test a consumer.

## Changing the archive

`CPACK_*` variables work as usual. Set them before `biga_setup_export()`:

```cmake
set(CPACK_GENERATOR ZIP)
```

### DEB, RPM and a Windows installer

`biga package` makes what `CPACK_GENERATOR` says. This has what each one needs:

```cmake
set(CPACK_PACKAGE_VENDOR "My Company")
set(CPACK_PACKAGE_CONTACT "me@example.com")
set(CPACK_RESOURCE_FILE_LICENSE "${PROJECT_SOURCE_DIR}/LICENSE")     # the installer shows it

if(WIN32)
  set(CPACK_GENERATOR NSIS)
  set(CPACK_PACKAGE_INSTALL_DIRECTORY "My App")                      # in Program Files
  set(CPACK_PACKAGE_EXECUTABLES app "My App")                        # target, name in the Start menu
  set(CPACK_NSIS_ENABLE_UNINSTALL_BEFORE_INSTALL ON)                 # offers to remove the old version
elseif(NOT APPLE)
  set(CPACK_GENERATOR DEB RPM)
  set(CPACK_DEBIAN_FILE_NAME DEB-DEFAULT)                            # myproj_0.1.0_amd64.deb
  set(CPACK_DEBIAN_PACKAGE_SHLIBDEPS ON)                             # finds the system packages it needs
  set(CPACK_RPM_FILE_NAME RPM-DEFAULT)
  set(CPACK_RPM_PACKAGE_LICENSE "MIT")
endif()

biga_setup_export()
```

| Package | Tools to have installed |
|---|---|
| DEB | `dpkg-dev` |
| RPM | `rpm-build` (`rpm` on Debian and Ubuntu). It lists the libraries it needs by itself |
| NSIS | [NSIS](https://nsis.sourceforge.io) |

- Build a DEB or RPM on the oldest system you support: it asks for the versions of the libraries
  on the machine where you build it.
- The description is `project()`'s `DESCRIPTION`.
- [CPack's documentation](https://cmake.org/cmake/help/latest/manual/cpack-generators.7.html) has the
  rest of the variables. biga doesn't change any that you set.
