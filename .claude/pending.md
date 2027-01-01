# Pending

What is agreed but not started, and what was decided against. Not a queue to work
through: start one only when the user asks, and with a plan first. Remove an entry when it's
done (the CHANGELOG has it then).

## Next
- **API/ABI break check**: tell when a new version of a library breaks who uses it. The user
  has a cross-platform script to start from: ask for it before planning.
- **Real projects**: moving the user's own projects to biga. What fails there goes before new features.

## To decide with what moving DuckDB finds
- **The same code as two libraries** (STATIC and SHARED, or a MODULE): `CODE_OF <lib>`. Reusing a STATIC one's
  objects exports nothing with biga's macro (it is empty there): those are compiled again, with an `export.hpp` of
  their own. With `EXPORTS OWN|ALL` the objects can be reused.
- **A dep that installs a program of its own** through its own macro (expat's `xmlwf`): `biga install` fails with "file
  INSTALL cannot find". Seen by `__biga_installed_names` it is built and installed, but then needs an RPATH to
  the installed libraries. Without programs, packages that name theirs (protobuf's `protoc`) fail.

## Later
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
- Hidden commands, flags or aliases: what exists is in the help and the docs.
