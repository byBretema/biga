# cmake -D BIGA=<biga> -D TEMPLATE=<dir> -D BIGA_DIR=<dir> -D WORK=<dir> -P run_only_exe.cmake
# `biga run` without a name runs the only exe, names them when there are several
# (one made since the last configure too), and says so with none. A build of
# one target after a preset switch updates the root compile_commands.json.
# `biga build --timings` lists the files, links and targets built, those of a
# deleted target not, and again when there is nothing to build.
cmake_minimum_required(VERSION 3.28)
file(REMOVE_RECURSE "${WORK}")
file(COPY "${TEMPLATE}/" DESTINATION "${WORK}")
set(ENV{BIGA_DIR} "${BIGA_DIR}")
set(ENV{BIGA_DEPS_DIR} "${WORK}/deps")

function(biga expected_rc regex)
  execute_process(COMMAND "${BIGA}" ${ARGN} WORKING_DIRECTORY "${WORK}"
    OUTPUT_VARIABLE out ERROR_VARIABLE out RESULT_VARIABLE rc)
  if(NOT rc EQUAL expected_rc OR NOT out MATCHES "${regex}")
    message(FATAL_ERROR "biga ${ARGN}: exit ${rc}, expected ${expected_rc} and '${regex}':\n${out}")
  endif()
endfunction()

function(compile_commands_of preset)
  file(READ "${WORK}/compile_commands.json" json)
  if(NOT json MATCHES "\\.build[/\\\\]+${preset}")
    message(FATAL_ERROR "the root compile_commands.json isn't ${preset}'s:\n${json}")
  endif()
endfunction()

biga(1 "no executable to run" run)
biga(0 "" new one)
biga(0 "RUN" run)
compile_commands_of(debug)
biga(0 "RUN" run one --release)
compile_commands_of(release)
biga(0 "RUN" run --preset debug)
compile_commands_of(debug)
biga(0 "" new two)
biga(1 "several executables, biga run <name>: one, two" run)
biga(0 "RUN" run two)
biga(1 "there's no program 'three', only: one, two" run three)
biga(0 "" new three)
biga(0 "RUN" run three)
foreach(again RANGE 1)
  biga(0 "Slowest files:.* s  projects/three/main.cpp\n.*Slowest targets[^\n]*:.* s  three  \\(1 file\\)" build --timings)
  biga(0 " s  bin/three[^\n]*  \\(link\\)" build --timings)
endforeach()
# A name that CMake reads as false.
biga(0 "" new n)
biga(0 "Slowest targets[^\n]*:.* s  n  \\(1 file\\)" build --timings)
file(REMOVE_RECURSE "${WORK}/projects/n")
file(REMOVE_RECURSE "${WORK}/projects/two" "${WORK}/projects/three")
file(WRITE "${WORK}/projects/CMakeLists.txt" "add_subdirectory(one)\n")
biga(0 "RUN" run)
message(STATUS "biga run without a name: checked")
