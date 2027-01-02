# cmake -D BIGA=<biga> -D WORK=<dir> -P completions.cmake
# What `biga completions` prints, loaded by each shell found here: commands,
# flags, a flag's values, the last configure's targets, deps, nothing after --.
cmake_minimum_required(VERSION 3.28)
file(REMOVE_RECURSE "${WORK}")
set(src "${WORK}/my project")
file(WRITE "${src}/cmake/biga/internal/biga.cmake" "")
file(WRITE "${src}/cmake/biga/deps.cmake" "biga_import_dependency(fmt::fmt\n  GITHUB fmtlib/fmt\n  TAG 1)\n  biga_find_dependency( Qt6::Core )\n")
file(WRITE "${src}/.build/active_preset" "debug\n${src}/.build/debug\n${src}\n")
file(WRITE "${src}/.build/debug/biga_targets.txt" "exe app\nlib util SHARED myproj_util\ntest test_util\nexample hello\nbenchmark speed\n")
file(MAKE_DIRECTORY "${src}/targets/app")

set(cases
  "biga vend|vendor"
  "biga run |app hello speed test_util"
  "biga build |app hello speed test_util util"
  "biga test |test_util"
  "biga build --asa|--asan"
  "biga build --warnings |baseline strict"
  "biga link |app Core fmt util"
  "biga build -- |"
  "biga completions z|zsh")
set(bash "t() { COMP_WORDS=(\"$@\"); COMP_CWORD=$(($#-1)); COMPREPLY=(); _biga; echo \"\${COMPREPLY[*]}\"; }\n")
set(fish "")
set(powershell "")
foreach(case IN LISTS cases)
  string(REGEX REPLACE "\\|.*" "" line "${case}")
  string(REGEX REPLACE " $" " ''" words "${line}")
  string(APPEND bash "t ${words}\n")
  string(APPEND fish "echo (complete -C '${line}')\n")
  string(APPEND powershell "(TabExpansion2 '${line}' '${line}'.Length).CompletionMatches.CompletionText -join ' '\n")
endforeach()

set(checked "")
foreach(shell bash fish pwsh powershell)
  find_program(${shell}_exe ${shell})
  # Windows' bash.exe may be WSL's, another system.
  if(NOT ${shell}_exe OR (WIN32 AND shell STREQUAL "bash" AND ${shell}_exe MATCHES "[Ss]ystem32|WindowsApps"))
    continue()
  endif()
  set(name ${shell})
  set(ext ${shell})
  set(args "")
  if(shell MATCHES "^p")
    set(name powershell)
    set(ext ps1)
    set(args -NoProfile -ExecutionPolicy Bypass -File)
  elseif(shell STREQUAL "fish")
    set(args --no-config)
  endif()
  execute_process(COMMAND "${BIGA}" completions ${name} OUTPUT_VARIABLE script COMMAND_ERROR_IS_FATAL ANY)
  file(WRITE "${WORK}/t.${ext}" "${script}\n${${name}}")
  execute_process(COMMAND "${${shell}_exe}" ${args} "${WORK}/t.${ext}" WORKING_DIRECTORY "${src}/targets/app"
    OUTPUT_VARIABLE out ERROR_VARIABLE err RESULT_VARIABLE rc)
  string(REPLACE "\r" "" out "${out}")
  string(REPLACE "\n" "|" out "${out}")
  foreach(case IN LISTS cases)
    string(REGEX REPLACE ".*\\|" "" expected "${case}")
    string(REGEX REPLACE "^([^|]*)\\|(.*)$" "\\1;\\2" split "${out}")
    list(GET split 0 got)
    list(GET split 1 out)
    # In any order: fish sorts them.
    string(REPLACE " " ";" got "${got}")
    string(REPLACE " " ";" expected "${expected}")
    list(SORT got)
    list(SORT expected)
    if(NOT got STREQUAL expected)
      message(FATAL_ERROR "${shell}: '${case}' completes to '${got}'\nexit ${rc}\n${err}")
    endif()
  endforeach()
  list(APPEND checked ${shell})
endforeach()
if(NOT checked)
  message(FATAL_ERROR "no shell found here to check with")
endif()
message(STATUS "completions: checked in ${checked}")
