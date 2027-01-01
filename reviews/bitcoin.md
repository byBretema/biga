# Review: Bitcoin Core moved to biga

biga 0.20.0 (not released yet), Bitcoin Core `bc8779d` (after version 32, in development). Linux only: GCC 13, and Clang 18 for
fuzzing. Nothing in biga was changed for it. The migrated code is in the private repository `biga-migrations`, `bitcoin/`.

Bitcoin Core is 13 libraries in layers, a node, a wallet, a Qt interface, 10 programs in all, and `bitcoinkernel`, a library for other projects.
It is the most careful of these builds: its own hardening, its own copies of five dependencies inside the repository ("git subtrees"),
and generated code (Cap'n Proto, test data, translations).

**Result**: the same 389 tests in `ctest` and the same functional tests pass: 485, that start real nodes. What is
installed is the same, plus the CMake package and the licenses. Six lines of C++ and Cap'n Proto changed, all of them includes or imports. There is no serious problem,
but one that matters: biga weakened one of the project's security flags without a word (finding 1).

63 CMake files with 5,539 lines became 63 with 3,268. The five dependencies left the repository: 529 files, 151,000 lines.

## After the review

| Finding | Now |
|---|---|
| 1 | Fixed: the project's own flag wins, and the configure log says so |
| 2 | Fixed: nobody needs it, so it isn't refused. The error says through which libraries |
| 3 | The configure log says how many generated headers are installed, and the first ones |
| 4 | Documented: [Tests of a dependency](../docs/targets.md#tests-of-a-dependency) |
| 7 | Documented: when to write `INCLUDE_DIR`, and how to find it |
| 8 | Fixed: files with the same name are paired by their content, so the old build can be of another clone |
| 9 | Documented: [A `.pc` file with another name](../docs/install.md#a-pc-file-with-another-name) |

5 and 6 too: a `.qrc` is compiled like a `.cpp`, and `biga init` says what it adds and changes before it asks.

The rest of this page is the review as it was.

## Findings

### High

None.

### Medium

1. **biga's hardening undoes a stronger one of the project.** Bitcoin compiles with `-fstack-protector-all`, which checks every
   function. With `add_compile_options()` after `biga_post_project()`, biga's `-fstack-protector-strong` goes after it on the command line. The
   compiler takes the last one, which checks fewer functions. No message. `-D_FORTIFY_SOURCE` or `-fcf-protection` with other values would have
   the same problem. The migration puts the project's flags in an INTERFACE library that all targets link, as those go last.
2. **`COMPILE_ONLY` in an installed STATIC library is refused, with a message that doesn't help.** `bitcoinkernel` only needs the headers of `node`:
   `PRIVATE_DEPS $<COMPILE_ONLY:BitcoinCore::node>`. As SHARED it works. As STATIC, the error is "`univalue` is NO_INSTALL, but installed
   targets need it". Nobody needs it: nothing is linked. And it names a library five steps away, not `node` nor who asked for it. It works inside
   `$<BUILD_INTERFACE:...>`, which nothing tells.
3. **With `INCLUDE_PREFIX .`, every generated header is installed.** 75 here: test data, `bitcoin-build-config.h`. The docs say so
   ([Includes your users already write](../docs/migrating.md)), and `PRIVATE_HEADERS` solves it, but nothing in the configure log does. It was seen
   only by comparing both installs. The config header of a program is a bad one to publish.

### Low

4. **The tests of a dependency stay out of `ctest`, and the docs don't say how to put them in.** It is the right default. But secp256k1 is
   Bitcoin's own, and 225 of its 389 tests are there. It took six lines and a CMake property that few know (`TEST_INCLUDE_FILES`).
5. **A `.qrc` in a target's directory is ignored without a word.** `.rc` files are taken. Here the link fails with `undefined symbol: qInitResources_bitcoin()`,
   which says little. A program that doesn't call it would link and have no icons.
6. **`biga init` refuses a directory that has files, which is every migration.** The message says to use `--force`, and that it keeps the
   files: a word that frightens for what is the normal case. It also rewrote the format of an old `CMakePresets.json`.
7. **`INCLUDE_DIR` had to be written for secp256k1.** Its directory is inside a condition that biga doesn't read
   (`$<$<NOT:$<BOOL:...>>:dir>`). The error says what to do, and it was one line.
8. **`biga migrate-check` needs the old build to be of the same directory.** With the original in another clone, every file is
   "only the name matches". Its list of definitions was worth it: it found two lost ones (`BOOST_...`) at the first try.
9. **The name of the `pkg-config` file can't be chosen.** Bitcoin's is `libbitcoinkernel.pc`; biga would write `bitcoinkernel.pc`. The
   migration keeps the original file.

### Out of biga's reach

- **`bitcoinkernel` compiles 65 files of other libraries a second time**, as in the original. Linking those libraries instead
  looks better, and it doesn't work: the linker takes from a static library any file that has a function it needs, and an inline function of
  `std::string` is in nearly all. The first was in the wallet, which brought in the network and the rest: 220 files. The real
  solution is to split Bitcoin's libraries in another way.
- **Its layers need each other's headers** (`crypto` uses `util`, and `util` uses `crypto`). `$<COMPILE_ONLY:...>` says it
  in one word, for seven cases. The libraries keep the old includes, so their code is in `targets/wallet/wallet/`, with
  `LEGACY_INCLUDES`.
- **Not carried**: the coverage scripts (`biga coverage` does the unit tests, not the functional ones).
- The linters, `contrib/`, `ci/` and the docs of the repository still have the old paths: about 70 files.

## What went well

- **`biga vendor` in place of git subtrees.** The five dependencies are public repositories, at the same commit as the copies. `deps.cmake` says which,
  and `biga vendor` writes them in the repository for who needs to build without network: configured with no network, it works. Updating one is a line, and no longer a merge.
- leveldb needed two changes to be used from outside. They are a patch of 10 lines, which says why.
- The hardening, sanitizers, hidden symbols, compiler cache and position-independent code are biga's: about 300 lines of checks not carried. The library exports
  825 symbols, before 2,700, with the same 149 functions of its interface.
- The names of Bitcoin's `SANITIZERS` option become biga's options, and biga stops on the ones that don't go together.
- `biga build verify_headers` found 5 headers of Bitcoin that don't compile alone, such as `util/hash_type.h`, which uses `std::vector`
  without including it.
- No warning in the whole build, with the project's own list of warnings on top of `baseline`.

## Checked

| | Bitcoin's CMake | biga |
|---|---|---|
| Tests in `ctest` (389) | 388 pass, 1 skipped (needs external data) | the same |
| Functional tests | not run whole | 485 pass, 15 skipped, 3 fail for lack of IPv6 in this machine; those 3 fail in the original too |
| Sources, definitions and flags of each one | | the same, and biga's own |
| Installed files | 23 | the same, 4 of the CMake package and 5 licenses |
| A program with the installed `bitcoinkernel` | | builds and runs |
| `bitcoinkernel` as a static library | | builds, and its example runs |
| Without wallet, IPC and ASMap | | configures |
| Fuzzing with Clang 18, address and undefined sanitizers | not run | builds with its 238 targets; four of them run 12 seconds each, no error |
| `verify_headers` | | 5 headers of Bitcoin fail |

## Not checked

Windows, macOS, and `depends/`, which cross-compiles the releases. The `translate` and `deploy` targets. The time of a clean
build: the machine was busy with both.
