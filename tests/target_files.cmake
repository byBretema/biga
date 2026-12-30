# cmake -D TEMPLATE=<dir> -D BIGA_DIR=<dir> -D WORK=<dir> -P target_files.cmake
# - ONLY_<system>: files compiled on that system only, in biga_make_lib and
#   biga_make_tests; a glob without files warned; in several, on each;
# - a header named as a test (its Q_OBJECT class) only in that test, the others in all;
# - LAUNCHER: the program that starts a test, before it and its ARGS.
cmake_minimum_required(VERSION 3.28)
file(REMOVE_RECURSE "${WORK}")

function(run expected match)
  execute_process(COMMAND ${ARGN} OUTPUT_VARIABLE out ERROR_VARIABLE out RESULT_VARIABLE rc)
  string(REGEX REPLACE "[ \n]+" " " flat "${out}")
  if((expected STREQUAL "OK" AND rc) OR (expected STREQUAL "FAIL" AND NOT rc) OR NOT flat MATCHES "${match}")
    message(FATAL_ERROR "${ARGN}: exit ${rc}, expected ${expected} and '${match}':\n${out}")
  endif()
  set(out "${out}" PARENT_SCOPE)
  set(flat "${flat}" PARENT_SCOPE)
endfunction()

set(src "${WORK}/proj")
file(COPY "${TEMPLATE}/" DESTINATION "${src}")
file(WRITE "${src}/projects/CMakeLists.txt" "add_subdirectory(os)\n")
# Each file of another system doesn't compile here.
foreach(system windows linux macos)
  string(TOUPPER ${system} upper)
  set(guard_windows "defined(_WIN32)")
  set(guard_linux "defined(__linux__)")
  set(guard_macos "defined(__APPLE__)")
  file(WRITE "${src}/projects/os/${system}/${system}.cpp" "#if !${guard_${system}}\n#error ${system}\n#endif\nint ${system}_only() { return 1; }\n")
endforeach()
file(WRITE "${src}/projects/os/windows/CMakeLists.txt" "# another target's, but on Windows: excluded there\n")
file(WRITE "${src}/projects/os/posix_tty.cpp" "#ifdef _WIN32\n#error posix\n#endif\nint tty() { return 1; }\n")
file(WRITE "${src}/projects/os/desktop.cpp" "int desktop() { return 1; }\n")
file(WRITE "${src}/projects/os/os.cpp" "int os() { return 1; }\n")
file(WRITE "${src}/projects/os/CMakeLists.txt" "biga_make_lib(os STATIC
  ONLY_WINDOWS windows desktop.cpp
  ONLY_LINUX   linux desktop.cpp
  ONLY_MACOS   macos desktop.cpp typo_*.cpp
  ONLY_UNIX    posix_tty.*
  EXCLUDE      windows/CMakeLists.txt)
get_target_property(files \${BIGA_TARGET} SOURCES)
list(FILTER files INCLUDE REGEX \"\\\\.cpp$\")
list(TRANSFORM files REPLACE \".*/\" \"\")
list(SORT files)
message(STATUS \"os: \${files}.\")\n")

file(WRITE "${src}/tests/common/helper.cpp" "int helper() { return 1; }\n")
foreach(name TestOne TestTwo)
  file(WRITE "${src}/tests/${name}.h" "#pragma once\nstruct ${name} { int run(); };\n")
  file(WRITE "${src}/tests/${name}.cpp" "#include \"${name}.h\"\n#include \"shared.h\"\nint ${name}::run() { return SHARED; }\nint main() { return ${name}().run(); }\n")
endforeach()
file(WRITE "${src}/tests/shared.h" "#pragma once\n#define SHARED 0\n")
file(WRITE "${src}/tests/TestGone.h" "#pragma once\n")
file(WRITE "${src}/tests/TestGone.cpp" "#error gone\n")
file(WRITE "${src}/tests/test_started/main.cpp" "#include <cstring>\nint main(int argc, char** argv) { return argc == 2 && std::strcmp(argv[1], \"--mine\") == 0 ? 0 : 1; }\n")
file(WRITE "${src}/tests/test_started/CMakeLists.txt" "biga_make_test(test_started LAUNCHER \${CMAKE_COMMAND} -E env STARTED=1 ARGS --mine DEPS myproj::os)\n")
set(tests "biga_make_tests(DEPS myproj::os ONLY_WINDOWS TestGone.cpp ONLY_LINUX nothing_*.cpp EXCLUDE TestGone.cpp)
add_test(NAME plain COMMAND test_TestOne)
add_subdirectory(test_started)
foreach(target test_TestOne test_TestTwo myproj_tests_common)
  get_target_property(files \${target} SOURCES)
  list(TRANSFORM files REPLACE \".*/\" \"\")
  list(SORT files)
  message(STATUS \"\${target}: \${files}.\")
endforeach()\n")
file(WRITE "${src}/tests/CMakeLists.txt" "${tests}")

set(build "${WORK}/build")
set(configure "${CMAKE_COMMAND}" -S "${src}" -B "${build}" -G Ninja -D CMAKE_BUILD_TYPE=Debug
  -D "BIGA_DIR=${BIGA_DIR}" -D "BIGA_DEPS_DIR=${WORK}/deps" -D BIGA_DEPS_LOCK=)
if(CMAKE_HOST_WIN32)
  set(here "desktop.cpp;os.cpp;windows.cpp")
elseif(CMAKE_HOST_APPLE)
  set(here "desktop.cpp;macos.cpp;os.cpp;posix_tty.cpp")
else()
  set(here "desktop.cpp;linux.cpp;os.cpp;posix_tty.cpp")
endif()
run(OK "" ${configure})
foreach(line "os: ${here}." "test_TestOne: TestOne.cpp;TestOne.h." "test_TestTwo: TestTwo.cpp;TestTwo.h." "myproj_tests_common: helper.cpp;shared.h."
    "ONLY_MACOS typo_*.cpp matches no file" "ONLY_LINUX nothing_*.cpp matches no file")
  string(FIND "${flat}" "${line}" at)
  if(at EQUAL -1)
    message(FATAL_ERROR "no '${line}' in:\n${out}")
  endif()
endforeach()
# tests/common's lib isn't a project's target with an add_test() in its dir.
if(out MATCHES "add_test\\(\\) in tests")
  message(FATAL_ERROR "tests/ warned for its add_test():\n${out}")
endif()
run(OK "" "${CMAKE_COMMAND}" --build "${build}")
run(OK "100% tests passed, 0 tests failed out of 4" "${CMAKE_CTEST_COMMAND}" --test-dir "${build}")
run(OK "env.? .?STARTED=1.? .?[^ ]*test_started[^ ]* .?--mine" "${CMAKE_CTEST_COMMAND}" --test-dir "${build}" -N -V -R test_started)

# Without common/, the shared headers go in each test.
file(REMOVE_RECURSE "${src}/tests/common")
string(REPLACE " myproj_tests_common" "" tests "${tests}")
file(WRITE "${src}/tests/CMakeLists.txt" "${tests}")
run(OK "test_TestOne: TestOne.cpp;TestOne.h;shared.h[.].*test_TestTwo: TestTwo.cpp;TestTwo.h;shared.h[.]" ${configure})

foreach(case "LAUNCHER;LAUNCHER needs the program" "NO_CTEST LAUNCHER wine;LAUNCHER is for biga's add_test")
  list(GET case 0 keywords)
  list(GET case 1 match)
  file(WRITE "${src}/tests/test_started/CMakeLists.txt" "biga_make_test(test_started ${keywords})\n")
  run(FAIL "${match}" ${configure})
endforeach()
file(WRITE "${src}/tests/test_started/CMakeLists.txt" "biga_make_manual_test(started LAUNCHER wine)\n")
run(FAIL "LAUNCHER is for ctest" ${configure})
message(STATUS "ONLY_<system>, headers of tests, LAUNCHER")
