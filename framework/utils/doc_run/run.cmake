# cmake -D WORK=<build>/biga_doc -D GENERATOR=<g> -D MAKE_PROGRAM=<path> [-D UNDOCUMENTED=ON] -P run.cmake
# Runs Doxygen on what configure left in WORK (utils/doc.cmake). UNDOCUMENTED:
# <build>/doc/undocumented.txt, a line per class, function... without a comment.
cmake_minimum_required(VERSION 3.28)
include("${WORK}/settings.cmake")
set(kind web)
if(UNDOCUMENTED)
  set(kind undocumented)
endif()
set(dir "${WORK}/${kind}") # one each: both may run at once

# CMake's FindDoxygen writes the Doxyfile, and only in a project.
execute_process(COMMAND "${CMAKE_COMMAND}" -S "${CMAKE_CURRENT_LIST_DIR}" -B "${dir}" -G "${GENERATOR}"
    "-DCMAKE_MAKE_PROGRAM=${MAKE_PROGRAM}" "-DWORK=${WORK}" "-DUNDOCUMENTED=${UNDOCUMENTED}" --no-warn-unused-cli
  OUTPUT_VARIABLE out RESULT_VARIABLE rc)
if(rc)
  message(FATAL_ERROR "Doxygen's options couldn't be written:\n${out}")
endif()
file(READ "${dir}/doxygen.txt" doxygen)
if(NOT doxygen)
  message(FATAL_ERROR "Doxygen isn't installed: `sudo apt install doxygen`, `brew install doxygen`, "
    "`winget install DimitriVanHeesch.Doxygen`, or https://www.doxygen.nl/download.html")
endif()

if(UNDOCUMENTED)
  set(log "${dir}/warnings.log")
  file(REMOVE "${log}")
else()
  # Doxygen leaves the pages of what is gone. In the build dir only: elsewhere it may not be all its.
  cmake_path(IS_PREFIX BIGA_DOC_BUILD "${BIGA_DOC_HTML}" NORMALIZE inside)
  if(inside)
    file(REMOVE_RECURSE "${BIGA_DOC_HTML}")
  endif()
endif()
execute_process(COMMAND "${doxygen}" "${dir}/Doxyfile.doc" WORKING_DIRECTORY "${BIGA_DOC_ROOT}" RESULT_VARIABLE rc)
if(rc)
  message(FATAL_ERROR "Doxygen failed (${rc})")
endif()
if(NOT UNDOCUMENTED)
  return()
endif()

set(lines "")
if(EXISTS "${log}")
  file(READ "${log}" text)
  # A list would split at the ; and [ of a declaration.
  string(REPLACE ";" "," text "${text}")
  string(REPLACE "[" "<:" text "${text}")
  string(REPLACE "]" ":>" text "${text}")
  string(REGEX MATCHALL "[^\n]+ is not documented\\.[\r\n]" found "${text}")
  list(SORT found COMPARE NATURAL)
  foreach(line IN LISTS found)
    string(STRIP "${line}" line)
    string(REPLACE "${BIGA_DOC_ROOT}/" "" line "${line}")
    string(REGEX REPLACE "^(.*:[0-9]+: )(warning: )?(Compound |Member )?(.*) is not documented\\.$" "\\1\\4" line "${line}")
    string(REPLACE "<:" "[" line "${line}")
    string(REPLACE ":>" "]" line "${line}")
    string(APPEND lines "${line}\n")
  endforeach()
endif()
set(list "${BIGA_DOC_BUILD}/doc/undocumented.txt")
file(WRITE "${list}" "${lines}")
string(REGEX MATCHALL "\n" count "${lines}")
list(LENGTH count count)
if(count EQUAL 0)
  message("Everything is documented")
else()
  message("${count} without documentation: ${list}")
endif()
