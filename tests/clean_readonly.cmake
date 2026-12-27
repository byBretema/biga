# cmake -D PX=<px> -D TEMPLATE=<dir> -D DIR=<dir> -P clean_readonly.cmake
# px clean --deps removes a deps dir holding read-only files, as git's
# objects are (Windows can't delete those as they are).
cmake_minimum_required(VERSION 3.28)
file(REMOVE_RECURSE "${DIR}")
file(COPY "${TEMPLATE}/" DESTINATION "${DIR}")
set(pack "${DIR}/.deps/dep-src/.git/objects/pack/pack-1.pack")
file(WRITE "${pack}" "x")
file(CHMOD "${pack}" PERMISSIONS OWNER_READ GROUP_READ WORLD_READ)
execute_process(COMMAND "${PX}" clean --deps WORKING_DIRECTORY "${DIR}"
  OUTPUT_VARIABLE out ERROR_VARIABLE out RESULT_VARIABLE rc)
if(rc OR EXISTS "${DIR}/.deps")
  message(FATAL_ERROR "px clean --deps left .deps (exit ${rc}):\n${out}")
endif()
message(STATUS "px clean --deps removed read-only files")

# px clean --registry, outside a project too: what clean_registry.cmake deletes
# is in dep_store.cmake.
set(ENV{PX_DEPS_CACHE_DIR} "${DIR}/registry")
set(ENV{PX_DIR} "")
foreach(case "0|${DIR}/..|" "90|${DIR}|used")
  string(REPLACE "|" ";" case "${case}")
  list(GET case 0 days)
  list(GET case 1 dir)
  list(GET case 2 left)
  file(WRITE "${DIR}/registry/pkg/dep-1/used" "")
  file(WRITE "${DIR}/registry/pkg/dep-1/cache.cmake" "# sources dep-1\n")
  execute_process(COMMAND "${PX}" clean --registry --days ${days} WORKING_DIRECTORY "${dir}" OUTPUT_VARIABLE out ERROR_VARIABLE out RESULT_VARIABLE rc)
  file(GLOB there RELATIVE "${DIR}/registry/pkg/dep-1" "${DIR}/registry/pkg/dep-1/used")
  if(rc OR NOT "${there}" STREQUAL "${left}" OR NOT IS_DIRECTORY "${DIR}/projects")
    message(FATAL_ERROR "px clean --registry --days ${days} in ${dir}: ${rc}, left '${there}'\n${out}")
  endif()
endforeach()
execute_process(COMMAND "${PX}" clean --days 3 WORKING_DIRECTORY "${DIR}" OUTPUT_VARIABLE out ERROR_VARIABLE out RESULT_VARIABLE rc)
if(NOT rc OR NOT out MATCHES "with --registry" OR NOT IS_DIRECTORY "${DIR}/projects")
  message(FATAL_ERROR "px clean --days without --registry: ${rc}\n${out}")
endif()
message(STATUS "px clean --registry: checked")
