# Pending

What is agreed but not started, and what was decided against. Not a queue to work
through: start one only when the user asks, and with a plan first. Remove an entry when it's
done (the CHANGELOG has it then).

## Next
- **API/ABI break check**: tell when a new version of a library breaks who uses it. The user
  has a cross-platform script to start from: ask for it before planning.
- **Real projects**: moving the user's own projects to biga. What fails there goes before new features.

## Later
- **Less reading of dependencies' CMake**: about 970 lines of regexes read their `install()`, `find_package()`,
  `option()` and variables, as CMake has no way to ask for them while it configures. Slow it isn't (Folly: 3% of a first
  configure, 5% of the next), but fragile. Not in the middle of the migrations (the user). Ideas: drop the evaluation of
  `if()` (`__biga_track_if`, `__biga_ifs_off`), which only helps a message; a rule, names yes, logic no; try taking the
  `install()` calls as they run. And `__biga_cxx_modules` walks every target's links when no target has modules: 28% of
  Folly's second configure.
- **Deploy**: biga runs the steps after the build that each system needs, as an orchestrator: `windeployqt`,
  Inno Setup, signing of binaries, and the macOS app (copy its libraries, sign it). The user's idea: plan first.
- **Emscripten**: three of eight projects (POCO, ImHex, DuckDB) build for the web. Nothing in biga covers it.
- **Other architectures, Android, iOS, macOS frameworks**: start with ARM Linux.
- **`biga publish`**: after everything else.
- **Build times chart**: an idea, on top of `biga build --timings`.
- **1.0**: parked until biga has been used in real projects. From then on, changes to what
  existing projects get are gated (`CONTRIBUTING.md` "Changing behaviour").
- **Protect `main`** on GitHub: the user's to turn on.

## Known, left as is
- A nested project inherits the parent's C++ standard: documented, no change planned.
- GitHub's macOS runners are often unavailable: a cancelled `macos.yml` job with no steps had
  no machine, it isn't a failure.

## Decided against
Don't propose these again unless the user brings them up.
- `CODE_OF <lib>`, a SHARED or MODULE made of a STATIC one's objects (DuckDB): other rules for each system (on Windows a
  dllexport in the objects reaches all that links the STATIC one), and one project of seven makes both. A plugin has its
  entry point in a file of its own and the STATIC lib in `DEPS`; a library is one kind for each build.
- A `check` command, `proof`, `audit`, styles, `biga add <name>` without its owner.
- `biga_topping()`, and pizza words (topping, menu, kitchen, slices, pantry) as names in the CLI or API.
- `biga doc --missing`; renaming `--tidy` to `vet`.
- `cmake/biga/deps.lock` as JSON: it stays plain text.
- Code or rules for one library in particular: fixes are generic.
- `INCLUDE_PREFIX` with `NO_INSTALL`: it's for published libraries; `LEGACY_INCLUDES` covers the rest.
- `EXPORTS` in a `MODULE`: the code's own macro works without it.
- A keyword for headers that `verify_headers` skips: `ONLY_<SYSTEM>` and `EXCLUDE` do it.
- `src/` or `sources/` for `targets/`: read as a src + include layout, which biga hasn't.
- Making a target from a find module's variables by guessing their names: each module names them its
  own way. `LIBRARY` and `HEADER` instead.
- From the migrations: a package for each library (`PocoFoundation`; components do it), a version check in
  `LIBRARY`/`HEADER` (a find module is right for it), a keyword for files of a project option (an `if()`), a name
  for the `.pc` file and reading `INCLUDE_DIR` out of conditions (both documented), DuckDB's special builds.
- Hidden commands, flags or aliases: what exists is in the help and the docs.
