# cmake -D BIGA=<biga> -D TEMPLATE=<dir> -D BIGA_DIR=<dir> -D WORK=<dir> -P examples.cmake
# `biga new --example` and biga_make_examples: a program per file, linking DEPS,
# that `biga run <name>` runs, `biga list` and `biga tree` name, `biga link`
# links and nothing installs; `biga run` alone still runs the project's own. A
# parent project doesn't build them.
cmake_minimum_required(VERSION 3.28)
file(REMOVE_RECURSE "${WORK}")
set(src "${WORK}/ex")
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
file(WRITE "${src}/projects/util/util.hpp" "#pragma once\n#include \"myproj/util/export.hpp\"\nMYPROJ_UTIL_API int util();\n")
file(WRITE "${src}/projects/util/util.cpp" "#include \"util.hpp\"\nint util() { return 7; }\n")
biga(0 "created example: hello \\(examples/hello.cpp.*added to CMakeLists.txt: add_subdirectory\\(examples\\)" new hello --example)
biga(0 "Examples \\(biga run <name>\\):\n +hello\n" list) # from the files, before any configure
biga(1 "already exists" new hello --example)
biga(0 "created example: second" new second --example)
if(out MATCHES "add_subdirectory")
  message(FATAL_ERROR "examples/ added twice:\n${out}")
endif()
file(READ "${src}/CMakeLists.txt" root)
if(NOT root MATCHES "\n  add_subdirectory\\(tests\\)\n  add_subdirectory\\(examples\\)\nendif")
  message(FATAL_ERROR "the root CMakeLists.txt:\n${root}")
endif()
biga(0 "RUN" run) # the only executable: app
biga(0 "" link util examples)
file(READ "${src}/examples/CMakeLists.txt" list)
if(NOT list MATCHES "\nbiga_make_examples\\(DEPS myproj::util\\)")
  message(FATAL_ERROR "biga link util examples:\n${list}")
endif()
file(WRITE "${src}/examples/shared.hpp" "#pragma once\n#include \"myproj/util/util.hpp\"\n")
file(WRITE "${src}/examples/hello.cpp" "#include \"shared.hpp\"\nint main() { return util(); }\n")
biga(7 "RUN" run hello)
biga(0 "RUN" run second)
biga(0 "Executables \\(biga run <name>\\):\n +app\n\n.*Examples \\(biga run <name>\\):\n +hello\n +second\n\n" list)
biga(0 "hello \\(example\\).*util" tree)
biga(0 "" install)
file(GLOB_RECURSE installed "${src}/.install/*")
if(NOT installed MATCHES "/app" OR installed MATCHES "/(hello|second)")
  message(FATAL_ERROR "installed: ${installed}")
endif()

# A name taken by another target.
file(WRITE "${src}/examples/app.cpp" "int main() {}\n")
# Messages are wrapped at any space.
biga(1 "makes[ \n]+the[ \n]+program[ \n]+app" config)
file(REMOVE "${src}/examples/app.cpp")

# In a parent.
file(WRITE "${WORK}/parent/CMakeLists.txt" "cmake_minimum_required(VERSION 3.28)\nproject(parent LANGUAGES CXX)
add_subdirectory(\"${src}\" ex)\nif(TARGET hello)\n  message(FATAL_ERROR \"built in the parent\")\nendif()\n")
execute_process(COMMAND "${CMAKE_COMMAND}" -S "${WORK}/parent" -B "${WORK}/parent/build" -G Ninja
  OUTPUT_VARIABLE out ERROR_VARIABLE out RESULT_VARIABLE rc)
if(rc)
  message(FATAL_ERROR "the parent:\n${out}")
endif()

# A project without the tests/ line: said, not guessed.
string(REPLACE "  add_subdirectory(examples)\n" "" root "${root}")
string(REPLACE "  add_subdirectory(tests)\n" "" root "${root}")
file(WRITE "${src}/CMakeLists.txt" "${root}")
biga(0 "now add add_subdirectory\\(examples\\) to CMakeLists.txt" new third --example)
message(STATUS "examples: checked")
