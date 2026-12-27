# Contributing to biga

For people who change biga itself. To use biga, start with [Project](docs/project.md).

| Directory | |
|---|---|
| `framework/` | The CMake code. |
| `cli/` | The `biga` command. It only starts CMake, CTest and other tools: the logic is in `framework/`. |
| `template/` | What `biga init` copies into a new project. |
| `tests/` | The test suite and its fixtures. |

## Set up

You need what biga needs ([Requirements](docs/project.md#requirements)), and
[uv](https://docs.astral.sh/uv/) and [just](https://just.systems) for the commands below.

Install the `biga` command from your checkout. It follows your changes:

```sh
uv tool install -e .
```

## Running the tests

From the repository's root:

```sh
just test                                  # all
just test libs_msan                        # the tests whose name starts like this
just asan=true ubsan=true test             # with other checks in template_example_project
```

Without `just`:

```sh
cmake -S tests -B .build/tests
ctest --test-dir .build/tests -j 4
```

`-D BIGA_TEST_PRESET=<preset>` and `-D "BIGA_TEST_CHECKS=-DBIGA_ENABLE_ASAN=ON;..."` do
what `preset=` and `asan=true` do in `just`.

Some tests are left out when a tool is missing: those of the `biga` command and of new
projects need uv, coverage needs the compiler's coverage tool, and MSan needs Clang.

## Real libraries

The suite uses small made-up libraries, so it is quick and needs no network. Popular ones
do things nobody makes up, so also try these before a release, and after a change to how
dependencies are fetched, linked or installed:

```sh
just test_real                             # all, some minutes
just test_real fmt curl                    # some
just test_real fmt@11.0.2                  # a version, instead of the latest release
just test_real --cache fmt                 # deps built once, from an empty cache
python3 tests/real_libs.py --no-skip       # one that isn't installed fails, instead of skipped
```

Without `just`: `python3 tests/real_libs.py`. It needs the network, and CI doesn't run it.
To run it on Linux, Windows and macOS, start its workflow (GitHub only knows it once it
is on `main`):

```sh
gh workflow run real-libs.yml --ref <branch>                       # all
gh workflow run real-libs.yml --ref <branch> -f names="fmt curl"   # some
gh workflow run real-libs.yml --ref <branch> -f names="boost-conan qt-system"
```

If a system fails, the others go on, and its logs are in the run's artifacts.

For each library it does what a user does:

1. `biga init`, `biga add` and `biga link`, in a library that includes it in its header.
2. `biga install`.
3. A plain CMake project finds that package, builds a program with it and runs it.

They are fmt, spdlog, nlohmann_json, Eigen, glm, zlib, libpng, curl, Mbed TLS, Abseil,
yaml-cpp, pugixml, SDL, CLI11 and stb. The installed OpenSSL, Boost, GLFW and Qt too,
through `biga add --system`: without them, it says they were skipped. And with `conan` in
the `PATH`, fmt (static and shared), OpenSSL and Boost from Conan Center.

Each one's project and `log.txt` stay in `.build/real/<name>/`, to look into a failure.

- **To add a library**, add a line to `LIBS` in `tests/real_libs.py`: what `biga add`
  takes, its target, a header, an expression that is 0 when it works, and the `OPTIONS` it
  doesn't configure without. `biga link` finds those that turn on its install rules.
- **When one fails**, fix what it does in general, never with code for that library. Then
  add a test to the suite with a small library that does the same.

## Working in a fixture

A fixture is a small project in `tests/fixtures/`. Those with a `projects/` directory
are laid over a copy of the template, in `.build/tests/<name>/`. You can work in the copy
as in any biga project:

```sh
just prepare libs_with_deps                  # or: just prepare ALL
export BIGA_DIR=$PWD/framework               # use this checkout's framework
cd .build/tests/libs_with_deps
biga test --asan
```

The changes you make in the copy are lost when it is prepared again. Make the lasting
ones in `tests/fixtures/`.

Some fixtures have bugs on purpose. Each is a test that passes when the right check
reports it:

| Test | Found by |
|---|---|
| `test_leak` | LSan, alone or with ASan (Linux) |
| `test_hardened` | Hardening (Linux) |
| `test_uninit` | MSan |
| `test_race`, in `nested_biga_tsan_lock` | TSan |

## What the tests cover

`tests/CMakeLists.txt` defines them all. A test's name starts with the setup it belongs
to. The main ones build whole projects:

| Tests | What they check |
|---|---|
| `template_example_project` | A typical project, with the preset and checks you choose. |
| `libs_release_lto_asan` | Shared, static and header-only libraries with patched dependencies, in Release with LTO, ASan and UBSan. |
| `libs_multi_config` | The same libraries with Ninja Multi-Config. |
| `consume_*` | The installed libraries, used from another project with `find_package`. |
| `libs_msan`, `libs_coverage` | The same libraries with MSan, and with coverage. |
| `nested_biga_tsan_lock` | A biga project inside another, with TSan and a lock file. |
| `header_visibility` | Which headers and symbols a target can use. |
| `app_prebuilt` | An app with prebuilt libraries and runtime files, built and installed. |
| `legacy_*` | Plain CMake directories added with `biga_add_legacy`. |
| `biga_cli_*` | The `biga` command of this checkout. |
| `biga_cli_from_px` | A project of px, biga's old name, moved by `biga upgrade`. |
| `new_project_*` | A project from `biga init`, from its creation to its build. |
| `template_compat` | A project from the last compatible release, upgraded to this checkout. |

The rest check one thing each, and most only configure:

| Tests | What they check |
|---|---|
| `api_misuse_*` | Errors and warnings for wrong arguments. |
| `dep_*`, `deps_*`, `lock_*` | Fetching, mirrors, submodules and the lock file. |
| `biga_version_*`, `compat_*` | Which biga versions a project accepts. |
| `warnings_*`, `options_*` | How options get their values. |
| `linker_*`, `compiler_cache_*` | How the linker and the compiler cache are chosen. |

On Windows, only part of the suite runs. It adds `libs_debug_release_deps`, a Debug
project with Release dependencies.

## CI

| Workflow | What it runs | When |
|---|---|---|
| `ci.yml` | The suite on Linux, and the format check | Pull requests, `main`, release tags |
| `ci.yml` | Windows, with MSVC and clang-cl | `main` and release tags |
| `macos.yml` | The suite on macOS | `main` and release tags |
| `release.yml` | `just publish_tag`, then CI on the new tag | By hand |
| `real-libs.yml` | [Real libraries](#real-libraries) on Linux, Windows and macOS | By hand |
| `generators.yml` | The multi-config tests with Visual Studio's and Xcode's generators | By hand |
| `windows-user.yml` | A Windows user folder with accents | By hand |

- Changes only to `.md` files or `.claude/` don't start CI.
- To run any but `release.yml` on a branch: `gh workflow run <file> --ref <branch>`.
- macOS doesn't block a release, because its runners are often unavailable. Look at its
  result yourself.

## Changing behaviour

**While biga is 0.x**, a minor release can break projects. Change the behaviour directly,
and list it in the CHANGELOG under "Breaking".

**From 1.0**, a project keeps the behaviour of the biga version it declares in
`biga_pre_project(BIGA_VERSION x.y)`. When you change what existing projects get, such as
a default, a log format or a check that now fails, keep the old behaviour for them:

```cmake
__biga_compat_before(1.1 old)   # ON for a project written for a biga before 1.1
if(old)
  # what 1.0 did
else()
  # what 1.1 does
endif()
```

The version is the release that makes the change. For each one, add:

- a `compat_*` test of both sides;
- a CHANGELOG line with the `BIGA_VERSION` that adopts it.

New functions, keywords and options don't need this, because old projects don't use
them.

### Starting a new minor

1. Raise the version in the files listed in [Releasing](#releasing) when the work starts.
   The tests can't declare a biga newer than the framework.
2. In `framework/version.cmake`, set `BIGA_COMPAT_OLDEST` to the minor before it. This is
   the oldest version a project can declare while biga is 0.x.
3. Remove the `__biga_compat_before` checks for versions that are no longer accepted.

## Releasing

1. Add the version's section to `CHANGELOG.md`: `## X.Y.Z`.
2. Run `just publish_tag X.Y.Z`. It commits everything in the working tree as `vX.Y.Z`,
   tags it, and pushes the branch and the tag.

   Without a computer, push the CHANGELOG to `main`, then on GitHub open Actions, Release,
   Run workflow, and type the version. It runs the same command on `main`.
3. Wait for CI on the tag. When every job passes, it publishes a GitHub release with the
   CHANGELOG section, `install.sh` and `install.ps1`.

`just publish_tag` sets the version in these files:

- `framework/version.cmake`
- `pyproject.toml`
- `template/cmake/biga/biga.cmake`
- `template/CMakeLists.txt`, where `biga_pre_project` has only `X.Y`

It also works if they already have that version.

