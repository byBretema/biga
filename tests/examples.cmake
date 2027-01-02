# cmake -D BIGA=<biga> -D TEMPLATE=<dir> -D BIGA_DIR=<dir> -D WORK=<dir> [-D KIND=benchmark] -P examples.cmake
# `biga new --example` and biga_make_examples: a program per file, linking DEPS,
# that `biga run <name>` runs, `biga list` and `biga tree` name, `biga link`
# links and nothing installs; `biga run` alone still runs the project's own. A
# parent project doesn't build them. KIND=benchmark: the same of `biga new --benchmark`
# and biga_make_benchmarks, and `biga run` says so when one is a debug build.
cmake_minimum_required(VERSION 3.28)
file(REMOVE_RECURSE "${WORK}")
set(src "${WORK}/ex")
if(NOT KIND)
  set(KIND example)
endif()
set(title Examples)
if(KIND STREQUAL "benchmark")
  set(title Benchmarks)
endif()
file(COPY "${TEMPLATE}/" DESTINATION "${src}")
set(ENV{BIGA_DIR} "${BIGA_DIR}")
set(ENV{BIGA_DEPS_DIR} "${WORK}/deps")

function(biga expected_rc regex)
  execute_process(COMMAND "${BIGA}" ${ARGN} WORKING_DIRECTORY "${src}"
    OUTPUT_VARIABLE out ERROR_VARIABLE out RESULT_VARIABLE rc)
  if(NOT rc EQUAL expected_rc OR NOT out MATCHES "${regex}")
    message(FATAL_ERROR "biga ${ARGN}: exit ${rc}, expected ${expected_rc} and '${regex}':\n${out}")
  endif()
  set(out "${out}" PARENT_SCOPE)
endfunction()

biga(0 "" new app)
biga(0 "" new util --lib)
file(WRITE "${src}/targets/util/util.hpp" "#pragma once\n#include \"myproj/util/export.hpp\"\nMYPROJ_UTIL_API int util();\n")
file(WRITE "${src}/targets/util/util.cpp" "#include \"util.hpp\"\nint util() { return 7; }\n")
biga(0 "created ${KIND}: hello \\(${KIND}s/hello.cpp.*added to CMakeLists.txt: add_subdirectory\\(${KIND}s\\)" new hello --${KIND})
biga(0 "${title} \\(biga run <name>\\):\n +hello\n" list) # from the files, before any configure
biga(1 "already exists" new hello --${KIND})
biga(0 "created ${KIND}: second" new second --${KIND})
if(out MATCHES "add_subdirectory")
  message(FATAL_ERROR "${KIND}s/ added twice:\n${out}")
endif()
file(READ "${src}/CMakeLists.txt" root)
if(NOT root MATCHES "\n  add_subdirectory\\(tests\\)\n  add_subdirectory\\(${KIND}s\\)\nendif")
  message(FATAL_ERROR "the root CMakeLists.txt:\n${root}")
endif()
biga(0 "RUN" run) # the only executable: app
biga(0 "" link util ${KIND}s)
file(READ "${src}/${KIND}s/CMakeLists.txt" list)
if(NOT list MATCHES "\nbiga_make_${KIND}s\\(DEPS myproj::util\\)")
  message(FATAL_ERROR "biga link util ${KIND}s:\n${list}")
endif()
file(WRITE "${src}/${KIND}s/shared.hpp" "#pragma once\n#include \"myproj/util/util.hpp\"\n")
file(WRITE "${src}/${KIND}s/hello.cpp" "#include \"shared.hpp\"\nint main() { return util(); }\n")
biga(7 "RUN" run hello)
biga(0 "RUN" run second)
if(KIND STREQUAL "benchmark")
  biga(0 "second is a benchmark in a debug build.*biga run --preset release second.*RUN" run second)
  biga(0 "\"benchmarks\": \\[\n +\"hello\",\n +\"second\"" list --json)
endif()
biga(0 "Executables \\(biga run <name>\\):\n +app\n\n.*${title} \\(biga run <name>\\):\n +hello\n +second\n\n" list)
biga(0 "hello \\(${KIND}\\).*util" tree)
biga(0 "" install)
file(GLOB_RECURSE installed "${src}/.install/*")
if(NOT installed MATCHES "/app" OR installed MATCHES "/(hello|second)")
  message(FATAL_ERROR "installed: ${installed}")
endif()

# A name taken by another target.
file(WRITE "${src}/${KIND}s/app.cpp" "int main() {}\n")
# Messages are wrapped at any space.
biga(1 "makes[ \n]+the[ \n]+program[ \n]+app" config)
file(REMOVE "${src}/${KIND}s/app.cpp")

# In a parent.
file(WRITE "${WORK}/parent/CMakeLists.txt" "cmake_minimum_required(VERSION 3.28)\nproject(parent LANGUAGES CXX)
add_subdirectory(\"${src}\" ex)\nif(TARGET hello)\n  message(FATAL_ERROR \"built in the parent\")\nendif()\n")
execute_process(COMMAND "${CMAKE_COMMAND}" -S "${WORK}/parent" -B "${WORK}/parent/build" -G Ninja
  OUTPUT_VARIABLE out ERROR_VARIABLE out RESULT_VARIABLE rc)
if(rc)
  message(FATAL_ERROR "the parent:\n${out}")
endif()

# A project without the tests/ line: said, not guessed.
string(REPLACE "  add_subdirectory(${KIND}s)\n" "" root "${root}")
string(REPLACE "  add_subdirectory(tests)\n" "" root "${root}")
file(WRITE "${src}/CMakeLists.txt" "${root}")
biga(0 "now add add_subdirectory\\(${KIND}s\\) to CMakeLists.txt" new third --${KIND})
message(STATUS "${KIND}s: checked")
