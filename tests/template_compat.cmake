# cmake -D OUT=<dir> -D REPO=<biga checkout> -D DEPS=<deps dir> -D BIGA=<biga CLI>
#       -P template_compat.cmake
# A project made from the latest released template this biga must keep working
# with (same major; same minor while 0.x), upgraded by `biga upgrade` (the
# checkout's CLI, so the checkout's template) and then driven by it against
# the checkout's framework/: what a project upgrading biga runs into. Before
# the first such release (with cmake/biga/), the project comes from `biga init`,
# its cmake/biga/ marked older so the upgrade still runs.
cmake_minimum_required(VERSION 3.28)

include("${REPO}/framework/version.cmake")
string(REPLACE "." ";" parts "${BIGA_VERSION}")
list(GET parts 0 major)
list(GET parts 1 minor)
set(prefix "v${major}\\.")
if(major EQUAL 0)
  string(APPEND prefix "${minor}\\.")
endif()

# Where this checkout came from.
execute_process(COMMAND git remote get-url origin WORKING_DIRECTORY "${REPO}"
  OUTPUT_VARIABLE upstream OUTPUT_STRIP_TRAILING_WHITESPACE ERROR_QUIET RESULT_VARIABLE rc)
if(rc)
  set(upstream https://github.com/byBretema/biga.git)
endif()
execute_process(COMMAND ${CMAKE_COMMAND} -E env GIT_TERMINAL_PROMPT=0 git ls-remote --tags --refs "${upstream}" "v*"
  OUTPUT_VARIABLE refs COMMAND_ERROR_IS_FATAL ANY)
string(REGEX MATCHALL "refs/tags/${prefix}[0-9]+\n" tags "${refs}")
# Not BIGA_VERSION itself: on its own release tag there'd be nothing to upgrade.
set(latest "")
foreach(tag IN LISTS tags)
  string(REGEX REPLACE "refs/tags/v|\n" "" version "${tag}")
  if(version VERSION_GREATER latest AND version VERSION_LESS BIGA_VERSION)
    set(latest ${version})
  endif()
endforeach()

function(run)
  message("template_compat: ${ARGN}")
  execute_process(COMMAND ${ARGN} WORKING_DIRECTORY "${dir}" COMMAND_ERROR_IS_FATAL ANY)
endfunction()

set(dir "${OUT}/compat")
set(made_from "")
file(REMOVE_RECURSE "${dir}")
if(latest)
  set(release "${OUT}/compat_release")
  file(REMOVE_RECURSE "${release}")
  execute_process(COMMAND ${CMAKE_COMMAND} -E env GIT_TERMINAL_PROMPT=0
      git clone -q --depth 1 --branch v${latest} "${upstream}" "${release}"
    COMMAND_ERROR_IS_FATAL ANY)
  if(EXISTS "${release}/template/cmake/biga/biga.cmake")
    file(COPY "${release}/template/" DESTINATION "${dir}")
    set(made_from v${latest})
  endif()
  file(REMOVE_RECURSE "${release}")
endif()
if(NOT made_from)
  execute_process(COMMAND "${BIGA}" init compat WORKING_DIRECTORY "${OUT}" COMMAND_ERROR_IS_FATAL ANY)
  file(READ "${dir}/cmake/biga/biga.cmake" loader)
  string(REGEX REPLACE "\nset\\(__biga_version [^)]*\\)" "\nset(__biga_version ${major}.0.0)" loader "${loader}")
  file(WRITE "${dir}/cmake/biga/biga.cmake" "${loader}")
  set(made_from "this checkout, marked ${major}.0.0")
endif()
message("template_compat: project from the template of ${made_from}")

set(ENV{BIGA_DIR} "${REPO}/framework")
set(ENV{BIGA_DEPS_DIR} "${DEPS}")
file(STRINGS "${dir}/cmake/biga/biga.cmake" old_line REGEX "^set\\(__biga_version ")
string(REGEX REPLACE "^set\\(__biga_version ([^)]*)\\)$" "\\1" old_version "${old_line}")
run("${BIGA}" upgrade)
file(STRINGS "${dir}/cmake/biga/biga.cmake" line REGEX "^set\\(__biga_version ")
if(NOT line STREQUAL "set(__biga_version ${BIGA_VERSION})")
  message(FATAL_ERROR "biga upgrade left cmake/biga/biga.cmake at '${line}', not ${BIGA_VERSION}")
endif()
# The replaced cmake/biga/ is kept as it was, in cmake/biga_<old>.bak/.
file(STRINGS "${dir}/cmake/biga_${old_version}.bak/biga.cmake" bak_line REGEX "^set\\(__biga_version ")
if(NOT bak_line STREQUAL old_line)
  message(FATAL_ERROR "biga upgrade kept no cmake/biga_${old_version}.bak/biga.cmake of '${old_line}' (got '${bak_line}')")
endif()
# The format check: template_compat_format, as CI's compiler jobs lack the pinned clang-format.
foreach(args "new util --static" "new app" "new geo --test" "build" "run app" "build --strict" "test" "list")
  separate_arguments(args)
  run("${BIGA}" ${args})
endforeach()
