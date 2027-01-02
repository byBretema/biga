# cmake -D NAME=<name> -D TYPE=<EXE|SHARED|STATIC|HEADER_ONLY|MODULE|TEST|EXAMPLE|BENCHMARK> -P <biga>/utils/new_target.cmake
# Scaffolds targets/<NAME> and adds it to targets/CMakeLists.txt; a TEST
# is one file, tests/test_<NAME>.cpp (the test_ prefix added if missing), a
# test of its own through tests/CMakeLists.txt's biga_make_tests() (added there
# when missing). An EXAMPLE is one file too, examples/<NAME>.cpp, with
# biga_make_examples() in examples/CMakeLists.txt and that dir in the root's; a
# BENCHMARK the same in benchmarks/.

cmake_minimum_required(VERSION 3.28)

# Run from the project root: script mode sets CMAKE_SOURCE_DIR to the working directory.
set(root "${CMAKE_SOURCE_DIR}")
set(parent "${root}/targets")
set(one_file OFF)
if(TYPE MATCHES "^(TEST|EXAMPLE|BENCHMARK)$")
  set(one_file ON)
  string(TOLOWER "${TYPE}s" parent)
  set(parent "${root}/${parent}")
endif()
if(TYPE STREQUAL "TEST" AND NOT NAME MATCHES "^test_")
  set(NAME "test_${NAME}")
endif()
set(dir "${parent}/${NAME}")

# Also the libs' C++ namespace.
if(NOT NAME MATCHES "^[A-Za-z_][A-Za-z0-9_]*$")
  message(FATAL_ERROR "invalid name: '${NAME}' (use [A-Za-z_][A-Za-z0-9_]*)")
endif()
if(NOT TYPE MATCHES "^(EXE|SHARED|STATIC|HEADER_ONLY|MODULE|TEST|EXAMPLE|BENCHMARK)$")
  message(FATAL_ERROR "invalid type: '${TYPE}' (use EXE, SHARED, STATIC, HEADER_ONLY, MODULE, TEST, EXAMPLE or BENCHMARK)")
endif()
if(EXISTS "${dir}" OR (one_file AND EXISTS "${dir}.cpp"))
  message(FATAL_ERROR "already exists: ${dir}")
endif()

# write_list(<file> <content>): in the line endings it has (file(READ) drops CRs).
function(write_list file content)
  set(style LF)
  if(EXISTS "${file}")
    file(READ "${file}" hex HEX)
    string(REGEX REPLACE "(..)" "\\1 " hex "${hex}")
    if(hex MATCHES "0d 0a")
      set(style CRLF)
    endif()
  endif()
  set(at "@") # its own @s aren't ours to replace
  string(REPLACE "@" "@at@" content "${content}")
  file(CONFIGURE OUTPUT "${file}" CONTENT "${content}" @ONLY NEWLINE_STYLE ${style})
endfunction()

if(TYPE MATCHES "^(EXE|EXAMPLE|BENCHMARK)$" AND NAME MATCHES "^(all|clean|help|install|package|package_source|test|edit_cache|rebuild_cache|coverage|compile_commands)$")
  message(FATAL_ERROR "'${NAME}' is a target of CMake's or biga's: another name")
endif()

# Libs are included as "<project>/<lib>/...", the project as named in project().
file(READ "${root}/CMakeLists.txt" root_list)
if(NOT root_list MATCHES "(^|\n)[ \t]*project\\([ \t\n]*\"?([^ \t\n)\"]+)")
  message(FATAL_ERROR "no project(<name>) in ${root}/CMakeLists.txt")
endif()
set(project "${CMAKE_MATCH_2}")
if(project MATCHES "\\$" AND EXISTS "${root}/.build/active_preset")
  # project(${name}): as the last configure had it.
  file(STRINGS "${root}/.build/active_preset" active)
  list(GET active 1 build_dir)
  file(STRINGS "${build_dir}/CMakeCache.txt" project REGEX "^CMAKE_PROJECT_NAME:")
  string(REGEX REPLACE "^[^=]*=" "" project "${project}")
endif()
set(prefix "${project}/${NAME}")
string(MAKE_C_IDENTIFIER "${project}_${NAME}" id)
string(TOUPPER "${id}" id)

# One file, and the call that makes a program of each in its dir's CMakeLists.txt.
if(one_file)
  string(TOLOWER "${TYPE}" kind)
  set(call "biga_make_${kind}s")
  set(main "int main() {\n    return 0;\n}\n")
  set(what "Each source file here is a program of its own, linking DEPS; never installed.")
  if(TYPE STREQUAL "TEST")
    string(PREPEND main "// Exit code 0 passes; anything else (or a crash) fails.\n")
    set(what "Each source file here is a test of its own, linking DEPS.")
  endif()
  file(WRITE "${dir}.cpp" "${main}")
  set(content "")
  if(EXISTS "${parent}/CMakeLists.txt")
    file(READ "${parent}/CMakeLists.txt" content)
  endif()
  if(NOT content MATCHES "(^|\n)[ \t]*${call}\\(")
    if(content AND NOT content MATCHES "\n$")
      string(APPEND content "\n")
    endif()
    write_list("${parent}/CMakeLists.txt" "${content}# ${what}\n${call}()\n")
  endif()
  message(STATUS "created ${kind}: ${NAME} (${kind}s/${NAME}.cpp; its deps: ${call}(DEPS ...) in ${kind}s/CMakeLists.txt)")
  # The template has tests/.
  if(NOT TYPE STREQUAL "TEST" AND NOT root_list MATCHES "(^|\n)[ \t]*add_subdirectory\\([ \t]*${kind}s[ \t]*\\)")
    # Beside tests/, which a parent project doesn't build either.
    string(REGEX MATCH "\n[ \t]*add_subdirectory\\(tests\\)[^\n]*" at "${root_list}")
    if(at)
      string(REGEX REPLACE "^\n([ \t]*).*" "\\1" indent "${at}")
      string(REPLACE "${at}" "${at}\n${indent}add_subdirectory(${kind}s)" root_list "${root_list}")
      write_list("${root}/CMakeLists.txt" "${root_list}")
      message(STATUS "added to CMakeLists.txt: add_subdirectory(${kind}s)")
    else()
      message(STATUS "now add add_subdirectory(${kind}s) to CMakeLists.txt, inside if(PROJECT_IS_TOP_LEVEL)")
    endif()
  endif()
  return()
elseif(TYPE STREQUAL "EXE")
  file(WRITE "${dir}/CMakeLists.txt" "biga_make_exe(${NAME})\n")
  file(WRITE "${dir}/main.cpp" "#include <cstdio>\n\nint main() {\n    std::puts(\"Hello from ${NAME}\");\n    return 0;\n}\n")
else()
  file(WRITE "${dir}/CMakeLists.txt" "biga_make_lib(${NAME} ${TYPE})\n")
  if(TYPE STREQUAL "MODULE")
    # Loaded, never included: no header.
    file(WRITE "${dir}/${NAME}.cpp" "// ${id}_API marks what its loader looks up (dlsym, GetProcAddress).\n#include \"${prefix}/export.hpp\"\n")
  elseif(TYPE STREQUAL "HEADER_ONLY")
    file(WRITE "${dir}/${NAME}.hpp" "#pragma once\n\nnamespace ${NAME} {}\n")
  else()
    # ${id}_API marks what the lib exports (biga_make_lib generates the header). One from
    # the start: MSVC makes no .lib for a DLL without any, and what links it fails (LNK1104).
    file(WRITE "${dir}/${NAME}.hpp" "#pragma once\n\n#include \"${prefix}/export.hpp\"\n\nnamespace ${NAME} {\n\n// ${id}_API: other targets can call it.\n${id}_API const char* name();\n\n} // namespace ${NAME}\n")
    file(WRITE "${dir}/${NAME}.cpp" "#include \"${NAME}.hpp\"\n\nnamespace ${NAME} {\n\nconst char* name() {\n    return \"${NAME}\";\n}\n\n} // namespace ${NAME}\n")
  endif()
endif()

set(list_file "${parent}/CMakeLists.txt")
set(entry "add_subdirectory(${NAME})")
set(content "")
if(EXISTS "${list_file}")
  file(READ "${list_file}" content)
endif()
string(REGEX MATCH "(^|\n)add_subdirectory\\(${NAME}\\)(\n|$)" found "${content}")
if(NOT found)
  if(content AND NOT content MATCHES "\n$")
    set(entry "\n${entry}")
  endif()
  write_list("${list_file}" "${content}${entry}\n")
endif()

string(TOLOWER "${TYPE}" kind)
string(REPLACE "_" "-" kind "${kind}")
file(RELATIVE_PATH rel "${root}" "${dir}")
message(STATUS "created ${kind}: ${NAME} (${rel})")
