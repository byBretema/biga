# Review: KeePassXC moved to biga

biga 0.19.0 (`d3680e8`, in development), KeePassXC `9e0f57a` (2.8.0-beta1). Linux only: GCC 13, Qt 6.4.2, Botan 2.19.
Nothing in biga was changed for it. The migrated code is in the private repository `biga-migrations`, `keepassxc/`.

**Result**: it builds, installs the same 71 files as the original and passes the same tests, the ones that open its
windows too. Its code didn't change, only its includes. Its 2,300 lines of CMake for the build are now 740, a third of them its Windows
and macOS installers, which stay as they were. biga stopped it once, with tests that use Qt (finding 1), and that has a way out of one line.
What it has for Windows and macOS was moved, but never run.

## After the review

What changed in biga for it, in 0.19.0 too, checked on KeePassXC itself:

| Finding | Now |
|---|---|
| 1 | Fixed: a header with the name of a test goes only with that test. The `EXCLUDE` is gone |
| 2 | Fixed: `LIBRARY` and `HEADER` in `biga_find_dependency`, and `biga add --system` writes them. Five of the eight find modules are gone. Botan, PCSC and Readline keep theirs: the versions they check, and where each system puts them |
| 3 | Fixed |
| 4 | `LAUNCHER` in `biga_make_test`. The D-Bus test is one call, without `NO_CTEST` |
| 5 | `ONLY_WINDOWS`, `ONLY_LINUX`, `ONLY_BSD`, `ONLY_MACOS` and `ONLY_UNIX`, with the files of each. What depends on an option (`WITH_X11`) is still an `if()` |
| 6 | Documented: a preset of yours with its `installDir` |

About 100 lines of CMake less, the same 816 files compiled and the same 71 installed. biga's files are in `cmake/biga/` now,
apart from KeePassXC's own in `cmake/`. The first migration left out what the original also
compiles on BSD (`nixutils`, auto-type, the YubiKey library over USB); `ONLY_BSD` and `bsd:` put it back. Not built on BSD.

The rest of this page is the review as it was.

## Findings

### High

1. **`biga_make_tests` breaks with Qt tests.** Each test has a class with `Q_OBJECT` in its header: `TestCli.h` beside
   `TestCli.cpp`, as Qt's own examples do. biga gives every header of `tests/` to every test and to `tests/common/`, so
   Qt's moc writes the code of `TestCli` in all of them, and none links: hundreds of `undefined reference to
   TestBase32::testDecode()`. Nothing in the message points to the cause. Undone with `EXCLUDE Test*.h`: moc finds the
   header beside each `.cpp` by itself. biga could do the same: a header with the name of a test belongs to that test.

### Medium

2. **A find module that only sets variables gets a wrong error.** `biga_find_dependency(Botan::Botan)` says
   `Botan 2.19.1+ found (), but it has no Botan::Botan. Its targets: Git::Git. Missing COMPONENTS?`. `Git::Git` has
   nothing to do with Botan, the version is empty, and components aren't the problem: `FindBotan.cmake` sets
   `BOTAN_LIBRARIES` and `BOTAN_INCLUDE_DIRS`, and makes no target. Many older projects have modules like that. Here
   they are four (Botan, Minizip, PCSC, QREncode), and each got six more lines to make its target. Three libraries
   that the original looked for with `find_library()` needed a whole module.
3. **`add_test()` in `tests/` warns when there is a `tests/common/`.** KeePassXC has three tests that are CMake scripts,
   with no program, so they need `add_test()`. The warning says `biga tests go in tests/`, and that's where they are.
   biga takes the library it makes of `tests/common/` for one of the project's.

### Low

4. A test that needs another program to start it has no place. The one of the Secret Service runs with
   `dbus-run-session`, and needs `NO_CTEST`, its own directory and its own `add_test()`. The original has one word for
   it, `LAUNCHER`. `xvfb-run`, `mpirun` and `valgrind` are the same case.
5. Libraries by system take many lines. In `gui`, more than half of its 67 lines say which files to leave out: `macutils` outside
   macOS, `winutils` outside Windows, `nixutils`... `DEPS` has `windows:` and `linux:`, and `EXCLUDE` doesn't.
6. `cmake --preset release -D CMAKE_INSTALL_PREFIX=/usr` lasts until the next `cmake --preset release`, which puts
   biga's `.install/release` back. That's how CMake's presets work, but KeePassXC compiles that path into the program,
   to find its data. Checks (`--asan`) do stay, so it's easy to expect the same.

### What biga did well

- **Libraries that use each other.** `gui` uses `autotype`, `browser`, `fdosecrets`, `keeshare` and `sshagent`, and
  all of them use `gui`. The original doesn't say so anywhere: it links because of the order. Listing each one in the
  other's `DEPS` works as it is.
- **Hidden dependencies come out.** `core` opens files with `QDesktopServices`, from Qt Gui, and the original doesn't
  link it. In biga it didn't compile until its `DEPS` said it.
- Qt's modules listed one by one, D-Bus code, `.ui`, `.qrc` and translations work without
  anything special.
- `BIGA_ENABLE_HARDENING` gives everything the original asks for by hand (PIE, RELRO, stack protector, fortify), and adds
  stack clash and control flow protection.
- `biga migrate-check` finds the same 385 sources in both builds.

### Out of biga's reach

KeePassXC's own, found by moving it. Its code is as the original's in all of them:

- **`Database` reads a member it never sets.** `m_ignoreFileChangesUntilSaved` has no value until someone calls
  `setIgnoreFileChangesUntilSaved()`, and `Database::saveAs()` reads it to decide whether to check that another program changed
  the file. With a random value, that check can be skipped. UBSan stops there (`Database.cpp:288`).
- `BrowserPasskeys::buildSignature()` leaks the private key each time: `load_key(...).release()`, with no `delete`.
- `TestAutoType` is a program without a window, and uses `qApp` as if it had one: UBSan stops at `AutoType.cpp:243`.
- `ykcore_backend.h` uses `size_t` without including anything: `verify_headers` says so, and it's right.
- It compiles everything with `-fopenmp`, and has no OpenMP code.
- Two tests fail as root, or without `xclip`.

## The earlier projects' findings, again?

| Finding | In KeePassXC |
|---|---|
| Public include paths | It has none: it's a program. Its includes are now `"KeePassXC/core/Entry.h"`, in 491 files |
| Files of a test | None installed |
| Find modules that give `/usr/include` | None is blamed for the C library's headers |
| Installed dependencies | All are the system's: biga fetches nothing here |

## What was checked

- Release: `ctest`, 51 tests, against the original's 51 on the same machine. `testcli` fails in both as root, and
  passes with another user. The window tests ran in a virtual screen (Xvfb). The program opens and asks for the password.
- ASan and UBSan: only what is under "Out of biga's reach" comes up, and leaks of the windows and of auto-type in KeePassXC's
  own code. The command line's test stops at the first of them, so the rest of it didn't run.
- `KPXC_MINIMAL=ON` without network or X11: it builds, and its tests pass but the command line's, which wasn't run.
- Not checked: Windows, macOS, their installers, Clang, Botan 3 and hardware keys.
