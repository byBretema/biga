# cmake -D WORK=<build>/biga_doc -D GENERATOR=<g> -D MAKE_PROGRAM=<path> -P run.cmake
# Runs Doxygen on what configure left in WORK (utils/doc.cmake): the web, and
# <build>/doc/missing.txt, a line per class, function... without a comment. The web's
# warnings, and biga's, go to <build>/doc/warnings.txt. The console says how many.
cmake_minimum_required(VERSION 3.28)
include("${WORK}/settings.cmake")
set(dir "${WORK}/run")
set(warnings "${BIGA_DOC_BUILD}/doc/warnings.txt")
set(missing "${BIGA_DOC_BUILD}/doc/missing.txt")
file(REMOVE "${warnings}" "${missing}" "${dir}/web.log" "${dir}/missing.log")

# CMake's FindDoxygen writes the Doxyfiles, and only in a project.
execute_process(COMMAND "${CMAKE_COMMAND}" -S "${CMAKE_CURRENT_LIST_DIR}" -B "${dir}" -G "${GENERATOR}"
    "-DCMAKE_MAKE_PROGRAM=${MAKE_PROGRAM}" "-DWORK=${WORK}" --no-warn-unused-cli
  OUTPUT_VARIABLE out RESULT_VARIABLE rc)
if(rc)
  message(FATAL_ERROR "Doxygen's options couldn't be written:\n${out}")
endif()
file(READ "${dir}/doxygen.txt" doxygen)
if(NOT doxygen)
  message(FATAL_ERROR "Doxygen isn't installed: `sudo apt install doxygen`, `brew install doxygen`, "
    "`winget install DimitriVanHeesch.Doxygen`, or https://www.doxygen.nl/download.html")
endif()

# Doxygen leaves the pages of what is gone. In the build dir only: elsewhere it may not be all its.
cmake_path(IS_PREFIX BIGA_DOC_BUILD "${BIGA_DOC_HTML}" NORMALIZE inside)
if(inside)
  file(REMOVE_RECURSE "${BIGA_DOC_HTML}")
endif()
# Both at once: two COMMANDs are a pipe. The web is the last, whose output is seen;
# the other one is quiet, and Doxygen doesn't read its input.
execute_process(COMMAND "${doxygen}" "${dir}/Doxyfile.missing" COMMAND "${doxygen}" "${dir}/Doxyfile.web"
  WORKING_DIRECTORY "${BIGA_DOC_ROOT}" RESULTS_VARIABLE results)

# Graphviz's diagrams, with biga's look.
if(EXISTS "${BIGA_DOC_HTML}/biga.css")
  file(READ "${dir}/graph.css" css)
  file(GLOB_RECURSE diagrams "${BIGA_DOC_HTML}/*.svg")
  foreach(file IN LISTS diagrams)
    file(READ "${file}" text)
    string(FIND "${text}" "class=\"graph\"" graph)
    string(FIND "${text}" "<svg" at)
    if(graph EQUAL -1 OR at EQUAL -1)
      continue()
    endif()
    string(SUBSTRING "${text}" 0 ${at} before)
    string(SUBSTRING "${text}" ${at} -1 text)
    string(FIND "${text}" ">" at)
    math(EXPR at "${at} + 1")
    string(SUBSTRING "${text}" 0 ${at} tag)
    string(SUBSTRING "${text}" ${at} -1 text)
    file(WRITE "${file}" "${before}${tag}\n<style>\n${css}</style>${text}")
  endforeach()
endif()

# report(<file> <text> <count> <one> <many>): nothing when there's nothing to say.
function(report file text count one many)
  if(count EQUAL 0)
    return()
  endif()
  file(WRITE "${file}" "${text}")
  if(count EQUAL 1)
    set(many "${one}")
  endif()
  message("${count} ${many}: ${file}")
endfunction()

file(READ "${dir}/notes.txt" text)
if(EXISTS "${dir}/web.log")
  file(READ "${dir}/web.log" more)
  string(APPEND text "${more}")
endif()
string(REPLACE "${BIGA_DOC_ROOT}/" "" text "${text}")
# Some take several lines.
string(REGEX MATCHALL "(warning|error): " found "${text}")
list(LENGTH found count)
report("${warnings}" "${text}" ${count} warning warnings)

set(lines "")
set(count 0)
if(EXISTS "${dir}/missing.log")
  file(READ "${dir}/missing.log" text)
  # A list would split at the ; and [ of a declaration.
  string(REPLACE ";" "," text "${text}")
  string(REPLACE "[" "<:" text "${text}")
  string(REPLACE "]" ":>" text "${text}")
  string(REGEX MATCHALL "[^\n]+ is not documented\\.[\r\n]" found "${text}")
  list(SORT found COMPARE NATURAL)
  list(LENGTH found count)
  foreach(line IN LISTS found)
    string(STRIP "${line}" line)
    string(REPLACE "${BIGA_DOC_ROOT}/" "" line "${line}")
    string(REGEX REPLACE "^(.*:[0-9]+: )(warning: )?(Compound |Member )?(.*) is not documented\\.$" "\\1\\4" line "${line}")
    string(REPLACE "<:" "[" line "${line}")
    string(REPLACE ":>" "]" line "${line}")
    string(APPEND lines "${line}\n")
  endforeach()
endif()
report("${missing}" "${lines}" ${count} "without documentation" "without documentation")

foreach(rc IN LISTS results)
  if(rc)
    message(FATAL_ERROR "Doxygen failed (${rc})")
  endif()
endforeach()
