# cmake -D BIGA=<biga> -D DIR=<dir> -P init_existing.cmake
# biga init --force over a plain CMake project: its .gitignore gets biga's lines,
# its CMakePresets.json includes biga's, its CMakeLists.txt stays its own (no
# "Next: biga run", which would fail).
cmake_minimum_required(VERSION 3.28)
file(REMOVE_RECURSE "${DIR}")
file(WRITE "${DIR}/.gitignore" "build/\n*.o\n.cache")
file(WRITE "${DIR}/CMakePresets.json"
  "{\"version\": 3, \"configurePresets\": [{\"name\": \"mine\", \"generator\": \"Ninja\", \"binaryDir\": \"b\"}]}\n")
file(WRITE "${DIR}/CMakeLists.txt" "cmake_minimum_required(VERSION 3.28)\nproject(old)\n")
execute_process(COMMAND "${BIGA}" init --force WORKING_DIRECTORY "${DIR}"
  OUTPUT_VARIABLE out ERROR_VARIABLE out RESULT_VARIABLE rc)
if(rc OR NOT out MATCHES "Added biga v[^\n]*Its CMakeLists.txt is its own" OR out MATCHES "biga run|kept the dir's own CMakeLists")
  message(FATAL_ERROR "biga init --force:\n${out}")
endif()
file(READ "${DIR}/.gitignore" ignore)
# Its own .cache (no slash) counts: not added again.
if(NOT ignore MATCHES "^build/\n\\*\\.o\n\\.cache\n\n# biga \\(biga init\\)\n\\.build/\n\\.install/\n\\.deps/\n/compile_commands")
  message(FATAL_ERROR ".gitignore:\n${ignore}")
endif()
execute_process(COMMAND "${CMAKE_COMMAND}" --list-presets WORKING_DIRECTORY "${DIR}" OUTPUT_VARIABLE presets)
if(NOT presets MATCHES "\"mine\"" OR NOT presets MATCHES "\"debug\"")
  message(FATAL_ERROR "presets:\n${presets}")
endif()
# Again: nothing more to add.
execute_process(COMMAND "${BIGA}" init --force WORKING_DIRECTORY "${DIR}" OUTPUT_VARIABLE out ERROR_VARIABLE out)
if(out MATCHES "added to .gitignore|includes cmake/biga")
  message(FATAL_ERROR "second biga init --force changed them again:\n${out}")
endif()
message(STATUS "biga init --force merged an existing project")
