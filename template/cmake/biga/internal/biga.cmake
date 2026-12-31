# Loads biga, before project(). Owned by biga: `biga upgrade` replaces this directory.
# In order:
#   1. BIGA_DIR (cache or env): a biga checkout's framework/ dir, for biga work;
#   2. an installed biga of this minor (find_package);
#   3. BIGA_GIT_TAG of BIGA_GIT_REPOSITORY, fetched once into the deps dir.
# Nested in another biga project, the parent's biga is reused (cached biga_DIR) and
# only checked against the version requested here.
#
# BIGA_GIT_TAG must be a tag or commit: a fetched copy is never updated.

# git gives its hooks and `rebase --exec` the repo they run for: every git call,
# biga's and the deps', would work on that one, not on the dir it's told.
foreach(__biga_var GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE GIT_OBJECT_DIRECTORY GIT_ALTERNATE_OBJECT_DIRECTORIES GIT_COMMON_DIR GIT_PREFIX GIT_NAMESPACE)
  unset(ENV{${__biga_var}})
endforeach()

# The biga release this project is written for; also the minimum accepted.
set(__biga_version 0.20.0)
if(NOT DEFINED BIGA_GIT_REPOSITORY)
  set(BIGA_GIT_REPOSITORY https://github.com/byBretema/biga.git)
endif()
if(NOT DEFINED BIGA_GIT_TAG)
  set(BIGA_GIT_TAG v${__biga_version})
endif()

# Top level: resolve again each configure, as BIGA_DIR or the tag may change.
if(CMAKE_CURRENT_SOURCE_DIR STREQUAL CMAKE_SOURCE_DIR)
  unset(biga_DIR CACHE)
endif()

set(BIGA_DIR "$ENV{BIGA_DIR}" CACHE PATH "biga framework dir (empty: installed or fetched)")
if(BIGA_DIR)
  find_package(biga ${__biga_version} REQUIRED CONFIG PATHS "${BIGA_DIR}" NO_DEFAULT_PATH)
  return()
endif()
# Only this minor: BIGA_GIT_TAG pins it, so CI and every machine run the same
# biga (a newer installed one may change behaviour, in 0.x).
string(REGEX MATCH "^([0-9]+)\\.([0-9]+)" __biga_minor "${__biga_version}")
set(__biga_major ${CMAKE_MATCH_1})
math(EXPR __biga_next "${CMAKE_MATCH_2} + 1")
find_package(biga ${__biga_version}...<${__biga_major}.${__biga_next} CONFIG QUIET)
if(biga_FOUND)
  return()
endif()

if(BIGA_DEPS_DIR)
  set(__biga_deps "${BIGA_DEPS_DIR}")
elseif(DEFINED ENV{BIGA_DEPS_DIR})
  set(__biga_deps "$ENV{BIGA_DEPS_DIR}")
else()
  set(__biga_deps "${CMAKE_SOURCE_DIR}/.deps")
endif()
set(__biga_src "${__biga_deps}/biga-${BIGA_GIT_TAG}")

# Made here: ignored by git, whatever repo it lands in (a plain parent's).
if(NOT IS_DIRECTORY "${__biga_deps}")
  file(WRITE "${__biga_deps}/.gitignore" "*\n")
endif()
# Build dirs configured at once share the deps dir.
file(LOCK "${__biga_src}.lock" GUARD FILE TIMEOUT 600)
if(NOT EXISTS "${__biga_src}/framework/bigaConfig.cmake")
  if(BIGA_DEPS_OFFLINE)
    message(FATAL_ERROR "biga ${BIGA_GIT_TAG} isn't here, and BIGA_DEPS_OFFLINE (--offline) doesn't let configure fetch it. "
      "Configure once with the network, or with the `biga` command of that release.")
  endif()
  message(STATUS "Fetching biga ${BIGA_GIT_TAG} (${BIGA_GIT_REPOSITORY})")
  # Into a temp dir first: an interrupted fetch leaves no half copy behind.
  set(__biga_tmp "${__biga_src}.tmp")
  file(REMOVE_RECURSE "${__biga_tmp}")
  execute_process(COMMAND git init -q "${__biga_tmp}" COMMAND_ERROR_IS_FATAL ANY)
  # GIT_TERMINAL_PROMPT=0: a wrong URL would ask for credentials, hanging configure.
  execute_process(COMMAND ${CMAKE_COMMAND} -E env GIT_TERMINAL_PROMPT=0
      git -C "${__biga_tmp}" fetch -q --depth 1 "${BIGA_GIT_REPOSITORY}" "${BIGA_GIT_TAG}"
    COMMAND_ERROR_IS_FATAL ANY)
  execute_process(COMMAND git -C "${__biga_tmp}" checkout -q FETCH_HEAD COMMAND_ERROR_IS_FATAL ANY)
  file(REMOVE_RECURSE "${__biga_src}")
  file(RENAME "${__biga_tmp}" "${__biga_src}")
endif()
file(LOCK "${__biga_src}.lock" RELEASE)

find_package(biga ${__biga_version} REQUIRED CONFIG PATHS "${__biga_src}/framework" NO_DEFAULT_PATH)
