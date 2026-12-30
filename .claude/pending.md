# Pending

What is agreed but not started, and what was decided against. Not a queue to work
through: start one only when the user asks, and with a plan first. Remove an entry when it's
done (the CHANGELOG has it then).

## Next
- **API/ABI break check**: tell when a new version of a library breaks who uses it. The user
  has a cross-platform script to start from: ask for it before planning.
- **Real projects**: moving the user's own projects to biga. What fails there goes before new features.

- **biga's files in `cmake/biga/`**: `deps.cmake`, `deps.lock`, `doxygen.cmake`, `patches/` and
  `presets/users/` have plain names a project may have already (Daxa has its own
  `cmake/deps.cmake`, which `biga_post_project()` would include and `biga add` would edit).
  Decided: they move to `cmake/biga/` (the project's), and `biga.cmake` and `presets.json` to
  a dir in it (biga's, what `biga upgrade` replaces; its name is still open: `internal`,
  `core`, `.biga`). It breaks, as 0.x can: the old
  places aren't read, looked for nor moved by `biga upgrade`. In 0.19, after KeePassXC's review
  and before ImHex's.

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
- `cmake/deps.lock` as JSON: it stays plain text.
- Code or rules for one library in particular: fixes are generic.
- Hidden commands, flags or aliases: what exists is in the help and the docs.
