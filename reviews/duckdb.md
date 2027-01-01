# Review: DuckDB moved to biga

biga 0.20.0 (not released yet), DuckDB `093c3df` (2.1.0, in development). Linux only: GCC 13, Clang 18. Nothing in biga
was changed for it. The migrated code is in the private repository `biga-migrations`, `duckdb/`.

DuckDB is one engine of 1,700 sources, made into a shared and a static library. Around it: 24 libraries inside the
repository (most are changed copies of others), 7 extensions, a shell, and the tests, which are extensions too. It has no
external dependency: this review is about biga's targets, not its imports.

**Result**: the same 11,188 SQL and C++ tests pass and the same 76 are skipped. Old programs that use the installed package
build and run unchanged. No source of the engine was changed: only some paths and includes in the tests, `tpch` and the
benchmarks. There is no serious problem.

250 `CMakeLists.txt` with 7,286 lines, and 1,403 more in `.cmake` files, became 73 files with about 950 lines.

## After the review

What changed in biga for it, in 0.20.0 too.

| Finding | Now |
|---|---|
| 1 | No new keyword: biga could do it already, in a better way, and now the docs say how. The plugin has one file, with what the program calls to load it, and the static library in `DEPS`. Done here in `json`, `parquet`, `core_functions` and the tests' `debug_fs`: each exports 1 symbol, where they had 26, 40, 59 and 122. `icu`, `tpch`, `tpcds` and `demo_capi` were right already: they use DuckDB in another way as plugins, so their own file is compiled twice, and the code under it once |
| 2 | No new keyword. The docs say how to let who builds choose the kind, and that shipping both takes two builds. DuckDB keeps the objects by hand, as its own CMake did, to compile its engine once |
| 3 | Fixed: `biga migrate-check` looks inside unity files. Here it counts 2,781 sources in each build. Unity builds are in the docs |
| 4 | Fixed: the error says what to use instead |
| 5 | Fixed: a line for each library, and long lists are cut |
| 6 | Solved by 1 in those four. In others, no change: they are copies of templates that the compiler makes, and GCC's library declares its namespace visible |
| 7 | Fixed: `biga init` doesn't add its CI where there are workflows |

The rest of this page is the review as it was.

## Findings

### High

None.

### Medium

1. **The same code as a library and as a plugin takes two targets, one of them without sources.** Each extension is a static
   library, to put it in the program, and a file that DuckDB loads. biga makes one target per directory, so there is
   `targets/json_extension/`, with the code, and `targets/json/`, with only a `CMakeLists.txt` that takes the objects of the
   other by hand (`target_sources(... $<TARGET_OBJECTS:...>)`). That's 7 directories and a helper function here. Any program
   with plugins that can also be built in has this: Qt, GStreamer, OBS, game engines.
2. **A shared and a static library of the same code, the same.** `duckdb` and `duckdb_static` are both installed. In biga, a
   SHARED library that lists a static one in `DEPS` uses it, but hides it: nothing of the engine is exported. Again
   the objects go by hand. The docs don't say how to do it. If the SHARED one has no source of its own, CMake stops with "No SOURCES given
   to target"; with one, as here, it links without a word and its users find nothing in it.
3. **Unity builds: nothing in the docs, and `biga migrate-check` doesn't see inside them.** CMake's `UNITY_BUILD` works on a
   biga target, and DuckDB has it on by default. But `migrate-check` compared 583 sources of
   about 2,700, and gave as lost ones that are compiled inside a unity file. A script of 50 lines that reads those files was
   needed to be sure.
4. **`biga_add_legacy` takes only directories of the project.** With one outside, such as an extension of another repository,
   the error is CMake's own: "add_subdirectory not given a binary directory". It doesn't say what to do. The
   migration uses `add_subdirectory` with its second argument.

### Low

5. **The warning of static libraries copied into several shared ones can't be read when there are many.** It is one line of
   6,575 characters, with 21 libraries and where each one is. Here each plugin has its own engine on purpose, and
   silencing it takes `DUPLICATE_OK` in 35 targets.
6. **A MODULE library exports some functions of the C++ standard library.** `json.duckdb_extension` has 26 symbols, and only
   one is its own. With DuckDB's CMake, which gives the linker a list, it is only that one. biga hides the code and the static
   libraries, but GCC marks `std::` templates as visible. No harm seen.
7. **`biga init` adds `.github/workflows/ci.yml` to a project that has its own workflows.** Deleted by hand. 0.20.0 did the same
   change for `.clang-format`.

Seen again, and already decided in the POCO review (finding 6): a library that isn't installed can keep its old includes only
with `LEGACY_INCLUDES`. Here they are four, of tests and benchmarks.

### Out of biga's reach

- **Not carried**: WebAssembly, building from a binary already made, `NATIVE_LTO`, universal binaries for macOS, and the build of an
  extension alone (`EXTENSION_CONFIG_BUILD`).
- The scripts, the `Makefile` and the CI of the repository still have the old paths: 63 files. They make single-file sources,
  generated code and releases.
- Two tests of `test_capi_v2_virtual_file_system.cpp` fail at random, in the original too. The one that failed with Clang, run 120
  times in each: 6 fail in the original, 3 in biga with GCC and 5 with Clang.
- Extensions of other repositories build as they are, with `duckdb_extension_load()`, unless they use paths inside DuckDB that
  no longer exist.

## What went well

- The engine, whole: `biga_make_lib(duckdb_static STATIC ...)` and a list of what not to put in unity files, in place of 150
  `CMakeLists.txt` that list each source.
- **`biga build verify_headers` found 96 headers of DuckDB that don't compile alone.** 78 of them include `fmt`, `utf8proc` or other libraries whose
  headers DuckDB doesn't install, so no user can include them. It's so in the original too.
- Static libraries that need each other (`mbedtls` calls the engine) work with each one in the other's `DEPS`.
- The package loads a `.cmake` file with the old names, so `find_package(DuckDB)` with `duckdb`, `DuckDB_LIBRARIES` and
  `DuckDB_INCLUDE_DIRS` is as before. `DuckDB::duckdb` works too.
- Hidden by default: `libduckdb.so` no longer exports the copies of `fmt`, `mbedtls` or `httplib` it has inside. 53,755 symbols,
  before 60,748.
- The sanitizers, LTO, linker, compiler cache, clang-tidy and coverage options are biga's: no line for them was carried.

## Checked

| | DuckDB's CMake | biga |
|---|---|---|
| Tests, default options (11,264) | 11,188 pass, 76 skipped | the same |
| Names of the tests | | the same |
| Sources compiled, definitions of each one | | the same |
| Installed headers | 1,773 | the same, and 7 more that they include |
| Old program with the installed package, shared and static | runs | runs |
| `fts`, an extension of another repository | not run | builds inside DuckDB and to load; its 21 tests pass |
| DuckDB with `add_subdirectory` in a plain CMake project | not run | builds, runs and installs |
| Clean build of the engine, no cache | 594 s | 554 s (each measured once) |
| Clang 18, everything | not run | builds; 11,187 pass, 76 skipped, 1 fails at random (below) |
| `test/sql/aggregate`, the slow ones too | 323 pass, 1 fails, 1 skipped | the same, and the same one fails (`test_string_agg_overflow`) |
| `verify_headers` | | 96 headers of DuckDB fail |

## Not checked

Windows and macOS. The other slow tests, which need hours. Sanitizers. Strict warnings: DuckDB isn't ready for them, so it uses
`baseline`.

Only Clang found one mistake of the migration. A plugin of the tests needs `libatomic` there; the original checks for it, and the check
was left behind. It linked, and failed when it was loaded: it has `UNDEFINED_OK`, as it uses the program's symbols, so
nothing says that one is missing.
