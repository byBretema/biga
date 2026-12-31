# Summary: five projects moved to biga

spdlog, SFML, Drogon, KeePassXC and ImHex, moved whole. The five build with biga and give the same test results as
with their own CMake. What was checked, and what wasn't, is at the end of each review. All of it is Linux.

| Project | What it tried | Findings | Now |
|---|---|---|---|
| [spdlog](spdlog.md) | A library that others install and use | 9 | 8 solved, 1 is spdlog's |
| [SFML](sfml.md) | Several libraries, a package with dependencies inside | 13 | 11 solved, 1 warned, 1 left as it is |
| [Drogon](drogon.md) | Databases, generated code, its own CMake functions | 12 | 12 solved or documented |
| [KeePassXC](keepassxc.md) | Qt, system libraries, a big program | 6 | 6 solved or documented |
| [ImHex](imhex.md) | Plugins, 14 submodules, a kit for plugins | 10 | Open, to be decided |

## What comes up again and again

1. **Silence is the worst.** The findings that cost most weren't the errors, but what biga did without a word: symbols hidden
   (spdlog, Drogon), a header check that checked nothing (spdlog), another C++ standard (spdlog), objects not linked
   and the compiler's extensions off (ImHex). Most were seen only by comparing with the original.
2. **Installing is harder than building.** Half of the high ones of the first three projects are about the package. Since
   those were fixed, KeePassXC and ImHex found nothing high there, and ImHex's kit for plugins works on it.
3. **biga's defaults are for new projects.** Include paths, visibility, C++ extensions, one test per program: a project
   that moves needs to know each one, and how to undo it. `docs/migrating.md` is the place.
4. **Dependencies are the best part.** ImHex's submodules, Drogon's libraries installed by hand and KeePassXC's find
   modules became one line each. What is left is in odd ones: no CMake, no install rules, loose objects.
5. **It is getting better.** The first four had 11 high findings between them, KeePassXC one of those, and ImHex has 2 more.

## Not tried by any

Windows and macOS, run for real. A project with cross-compiling, or with CUDA. More than one biga project inside another.
