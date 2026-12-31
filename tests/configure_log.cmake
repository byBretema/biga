# cmake -D TEMPLATE=<dir> -D BIGA_DIR=<dir> -D WORK=<dir> -P configure_log.cmake
# What a configure prints: what isn't the default, no title without lines, no empty lines
# after CMake's own; everything with --log-level=VERBOSE. A biga dependency's log is hidden,
# its titles too.
cmake_minimum_required(VERSION 3.28)
file(REMOVE_RECURSE "${WORK}")
set(ENV{BIGA_DIR} "${BIGA_DIR}")
foreach(var BIGA_DEPS_DIR BIGA_DEPS_MIRROR BIGA_DEPS_CACHE BIGA_COMPILER_CACHE BIGA_LINKER)
  unset(ENV{${var}})
endforeach()

# configure(<project> <arg>...): out, from biga's first line, a line as "stdout" and
# "stderr" write it: together, as a terminal has it.
function(configure src)
  execute_process(COMMAND "${CMAKE_COMMAND}" --preset debug ${ARGN} WORKING_DIRECTORY "${src}"
    OUTPUT_VARIABLE out ERROR_VARIABLE out RESULT_VARIABLE rc)
  if(rc)
    message(FATAL_ERROR "configure failed:\n${out}")
  endif()
  string(REGEX REPLACE "^.*\n(-- biga +->)" "\\1" out "${out}")
  set(out "${out}" PARENT_SCOPE)
endfunction()
function(has regex)
  if(NOT out MATCHES "${regex}")
    message(FATAL_ERROR "no '${regex}' in:\n${out}")
  endif()
endfunction()
function(hasnt regex)
  if(out MATCHES "${regex}")
    message(FATAL_ERROR "'${regex}' in:\n${out}")
  endif()
endfunction()

set(defaults "C\\+\\+ standard|Sanitizers|Warnings|Hardening|Output dirs|Build type of deps|No targets registered")

# The template alone: who, with what, and nothing else.
file(COPY "${TEMPLATE}/" DESTINATION "${WORK}/bare")
configure("${WORK}/bare")
has("^-- biga +-> [^\n]*\n-- Project +-> myproj\n-- Preset +-> debug [^\n]*\n")
has("\\[ Toolchain \\]\n")
has("-- Compiler +-> [^\n]*\n")
hasnt("Options|${defaults}|Found Git|\n\n|\\[ (Dependencies|Sub Projects|Tests|Export|Libraries) \\]")
configure("${WORK}/bare" --log-level=VERBOSE)
foreach(name "C\\+\\+ standard +-> 23" "Sanitizers +-> none" "Warnings +-> strict" "Hardening +-> on" "Output dirs"
    "\\[ Dependencies \\]\n-- Warnings and messages of deps -> hidden" "Build type of deps" "\\[ Export \\]\n-- No targets registered")
  has("${name}")
endforeach()

# What isn't the default is there; a title when it has lines; a biga dependency's no.
file(COPY "${TEMPLATE}/" DESTINATION "${WORK}/dep")
file(READ "${WORK}/dep/CMakeLists.txt" text)
string(REPLACE "project(myproj" "project(other" text "${text}")
file(WRITE "${WORK}/dep/CMakeLists.txt" "${text}")
file(WRITE "${WORK}/dep/projects/CMakeLists.txt" "add_subdirectory(theirs)\n")
file(WRITE "${WORK}/dep/projects/theirs/CMakeLists.txt" "biga_make_lib(theirs HEADER_ONLY)\n")
file(WRITE "${WORK}/dep/projects/theirs/theirs.hpp" "#pragma once\n")
file(WRITE "${WORK}/dep/LICENSE" "Any use.\n")
foreach(args "init;-q" "add;-A" "commit;-qm;1" "tag;v1")
  execute_process(COMMAND git -c user.name=me -c user.email=me@localhost ${args}
    WORKING_DIRECTORY "${WORK}/dep" COMMAND_ERROR_IS_FATAL ANY OUTPUT_QUIET)
endforeach()
file(COPY "${TEMPLATE}/" DESTINATION "${WORK}/full")
file(READ "${WORK}/full/CMakeLists.txt" text)
string(REPLACE "biga_post_project()" "set(BIGA_CXX_STANDARD 20)\nbiga_post_project()" text "${text}")
file(WRITE "${WORK}/full/CMakeLists.txt" "${text}")
file(WRITE "${WORK}/full/cmake/biga/deps.cmake" "biga_import_dependency(other::theirs REPOSITORY \"file://${WORK}/dep\" TAG v1)\n")
file(WRITE "${WORK}/full/projects/CMakeLists.txt" "add_subdirectory(core)\n")
file(WRITE "${WORK}/full/projects/core/CMakeLists.txt" "biga_make_lib(core HEADER_ONLY DEPS other::theirs)\n")
file(WRITE "${WORK}/full/projects/core/core.hpp" "#pragma once\n")
configure("${WORK}/full") # writes cmake/biga/deps.lock
configure("${WORK}/full" -D BIGA_WARNINGS=baseline -D BIGA_ENABLE_HARDENING=OFF -D BIGA_USE_LTO=0 -D BIGA_DEPS_LOCKED=yes
  -D "BIGA_DEPS_MIRROR=https://none.invalid/=https://me:secret@none.invalid/")
has("C\\+\\+ standard +-> 20\n")
has("Warnings +-> baseline\n")
has("Hardening +-> off\n")
has("\n\\[ Dependencies \\]\n[^[]*-> other::theirs")
has("\n\\[ Export \\]\n-- ")
has("Options +-> BIGA_USE_LTO=OFF, BIGA_DEPS_LOCKED=ON, BIGA_DEPS_MIRROR\n")
hasnt("secret|Sanitizers|Output dirs|Project +-> other|\n\n")
string(REGEX MATCHALL "\n\\[ [A-Za-z ]+ \\]" titles "${out}")
set(once ${titles})
list(REMOVE_DUPLICATES once)
if(NOT titles STREQUAL once)
  message(FATAL_ERROR "a title twice:\n${out}")
endif()
# What a build dir keeps is said each time, until it's off.
configure("${WORK}/bare" -D BIGA_ENABLE_ASAN=ON -D BIGA_WARNINGS_AS_ERRORS=ON -D BIGA_DEPS_CACHE=ON)
configure("${WORK}/bare")
has("Sanitizers +-> asan\n.*Warnings +-> strict, as errors[^\n]*\n.*Options +-> BIGA_DEPS_CACHE=ON\n")
configure("${WORK}/bare" -D BIGA_ENABLE_ASAN=OFF -D BIGA_WARNINGS_AS_ERRORS=OFF -D BIGA_DEPS_CACHE=OFF)
hasnt("Options|Sanitizers|Warnings")
message(STATUS "configure log: checked")
