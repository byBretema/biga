# cmake -D BIGA=<biga> -D PYTHON=<python> -D TEMPLATE=<dir> -D BIGA_DIR=<dir> -D WORK=<dir> -P update.cmake
# `biga update`, from local git repos.
cmake_minimum_required(VERSION 3.28)
file(REMOVE_RECURSE "${WORK}")
set(src "${WORK}/project")
file(COPY "${TEMPLATE}/" DESTINATION "${src}")
file(WRITE "${WORK}/empty" "")
set(ENV{BIGA_DIR} "${BIGA_DIR}")
set(ENV{BIGA_DEPS_DIR} "${WORK}/deps")
find_program(git git REQUIRED)

function(git repo)
  execute_process(COMMAND ${git} -c user.name=biga -c user.email=biga@localhost ${ARGN} WORKING_DIRECTORY "${WORK}/${repo}"
    OUTPUT_VARIABLE out OUTPUT_STRIP_TRAILING_WHITESPACE ERROR_QUIET COMMAND_ERROR_IS_FATAL ANY)
  set(out "${out}" PARENT_SCOPE)
endfunction()

# A commit of `repo` with two libraries, tagged if given; `line` goes in its CMakeLists.txt.
function(release repo tag line)
  if(NOT EXISTS "${WORK}/${repo}")
    file(MAKE_DIRECTORY "${WORK}/${repo}")
    git(${repo} init -q)
    git(${repo} symbolic-ref HEAD refs/heads/trunk)
  endif()
  file(WRITE "${WORK}/${repo}/CMakeLists.txt" "cmake_minimum_required(VERSION 3.28)
project(${repo} LANGUAGES CXX)
foreach(lib ${repo} extra_${repo})
  add_library(\${lib} INTERFACE)
  target_include_directories(\${lib} INTERFACE \"\${CMAKE_CURRENT_SOURCE_DIR}\")
endforeach()
${line}
")
  file(WRITE "${WORK}/${repo}/${repo}.hpp" "// ${tag} ${line}\n")
  git(${repo} add -A)
  git(${repo} commit -q --allow-empty -m "release ${tag}")
  if(tag)
    git(${repo} tag "${tag}")
  endif()
endfunction()

function(check what expected_rc regex rc out)
  string(REGEX REPLACE "[ \r\n]+" " " out "${out}")
  if(NOT rc EQUAL expected_rc OR NOT out MATCHES "${regex}")
    message(FATAL_ERROR "${what}: exit ${rc}, expected ${expected_rc} and '${regex}':\n${out}")
  endif()
endfunction()

function(biga expected_rc regex)
  execute_process(COMMAND "${BIGA}" ${ARGN} WORKING_DIRECTORY "${src}" INPUT_FILE "${WORK}/empty"
    OUTPUT_VARIABLE out ERROR_VARIABLE out RESULT_VARIABLE rc)
  check("biga ${ARGN}" ${expected_rc} "${regex}" "${rc}" "${out}")
endfunction()

# The build dir's cache holds these lines (NOT <name>: no such entry).
function(expect_cache)
  file(STRINGS "${src}/.build/debug/CMakeCache.txt" lines)
  foreach(entry IN LISTS ARGN)
    if(entry MATCHES "^NOT (.*)")
      set(found "${lines}")
      list(FILTER found INCLUDE REGEX "^${CMAKE_MATCH_1}:")
      if(found)
        message(FATAL_ERROR "still in the cache: ${found}")
      endif()
    elseif(NOT entry IN_LIST lines)
      list(FILTER lines INCLUDE REGEX "^(MAJOR|BROKEN)")
      message(FATAL_ERROR "not in the cache: ${entry}, but ${lines}")
    endif()
  endforeach()
endfunction()

function(expect_deps text)
  file(READ "${src}/cmake/biga/deps.cmake" now)
  if(NOT now STREQUAL text)
    message(FATAL_ERROR "cmake/biga/deps.cmake: expected\n${text}got\n${now}")
  endif()
endfunction()

release(safe v1.9.0 "")
release(safe v1.10.0 "")
release(safe v2.0.0-rc1 "")
# An option whose default changes, as fmt 12's FMT_INSTALL, and one kept.
release(major 1.0 "option(MAJOR_RULES \"\" ON)\noption(MAJOR_MINE \"\" ON)")
release(major 2.0 "option(MAJOR_RULES \"\" OFF)\noption(MAJOR_MINE \"\" ON)")
# Its newer release doesn't configure.
release(broken 1.0 "option(BROKEN_X \"\" OFF)\nset(BROKEN_OLD 1 CACHE STRING \"\")")
release(broken 1.1 "option(BROKEN_X \"\" ON)\noption(BROKEN_NEW \"\" ON)\nmessage(FATAL_ERROR \"needs a thing\")")
release(branch "" "")
set(url "file://${WORK}")
if(NOT WORK MATCHES "^/")
  set(url "file:///${WORK}")
endif()

biga(1 "no fetched dependency" update)
set(deps "# The deps.
biga_import_dependency(safe::safe
  REPOSITORY ${url}/safe
  TAG        v1.9.0  # TAG v1.9.0
)
biga_import_dependency(safe::extra_safe REPOSITORY ${url}/safe TAG v1.9.0)
biga_import_dependency(major::major REPOSITORY ${url}/major TAG \"1.0\")
biga_import_dependency(broken::broken REPOSITORY ${url}/broken TAG 1.0)
biga_import_dependency(branch::branch REPOSITORY ${url}/branch TAG trunk)
biga_find_dependency(Threads::Threads)
if(ON)
  biga_import_dependency(major2::major REPOSITORY ${url}/major/ TAG 1.0 PACKAGE major)
endif()
")
string(REGEX REPLACE "if\\(ON\\).*" "" plain "${deps}")
file(WRITE "${src}/cmake/biga/deps.cmake" "${deps}")

# The list alone, nothing changed.
biga(1 "branch::branch isn't listed, the commit of its branch, trunk, isn't in cmake/biga/deps.lock.*major2::major isn't listed, it's in an if.*There are updates: safe::safe, safe::extra_safe v1.9.0 -> v1.10.0 major::major 1.0 -> 2.0 may break broken::broken 1.0 -> 1.1 biga update" update)
expect_deps("${deps}")
file(WRITE "${src}/cmake/biga/deps.cmake" "${plain}")
set(deps "${plain}")
biga(0 "" config)

biga(1 "no dependency 'saef': did you mean safe::safe" update saef)
biga(1 "Threads::Threads isn't fetched by biga" update threads)
biga(1 "no tag or branch '3.0'" update major@3.0)

# One that fails goes back, its error shown; the others stay. Both imports of
# a repo move; the rest of the file doesn't.
biga(1 "needs a thing.*broken::broken: 1.0 -> 1.1: doesn't configure .above., left at 1.0 safe::safe, safe::extra_safe: v1.9.0 -> v1.10.0" update broken safe)
expect_cache(BROKEN_X:BOOL=OFF "NOT BROKEN_NEW")
string(REPLACE "TAG        v1.9.0  #" "TAG        v1.10.0  #" deps "${deps}")
string(REPLACE "safe TAG v1.9.0" "safe TAG v1.10.0" deps "${deps}")
expect_deps("${deps}")

# A branch: its new commit, in deps.lock and in the sources.
biga(0 "branch::branch: already at trunk" update branch)
release(branch "" "# newer")
git(branch rev-parse HEAD)
biga(0 "branch::branch: trunk [0-9a-f]+ -> [0-9a-f]+, may break The project configures" update branch)
expect_deps("${deps}")
file(READ "${src}/cmake/biga/deps.lock" lock)
if(NOT lock MATCHES "@trunk ${out}\n")
  message(FATAL_ERROR "deps.lock isn't at the branch's ${out}:\n${lock}")
endif()
file(GLOB header "${WORK}/deps/*branch-src/branch.hpp")
file(READ "${header}" header)
if(NOT header MATCHES "newer")
  message(FATAL_ERROR "the branch's sources weren't updated: ${header}")
endif()

# To a version, back too; quotes kept. The build dir gets the new version's
# option defaults, as a clean one would, but one the user set.
expect_cache(MAJOR_RULES:BOOL=ON)
execute_process(COMMAND ${CMAKE_COMMAND} --preset debug -D MAJOR_MINE=OFF WORKING_DIRECTORY "${src}"
  OUTPUT_QUIET COMMAND_ERROR_IS_FATAL ANY)
biga(0 "major::major: 1.0 -> 2.0" update major)
expect_cache(MAJOR_RULES:BOOL=OFF MAJOR_MINE:BOOL=OFF)
string(REPLACE "\"1.0\"" "\"2.0\"" newer "${deps}")
expect_deps("${newer}")
biga(0 "major::major: 2.0 -> 1.0" update major@1.0)
expect_cache(MAJOR_RULES:BOOL=ON MAJOR_MINE:BOOL=OFF)
expect_deps("${deps}")

# The menu: the ones that shouldn't break are marked.
execute_process(COMMAND "${PYTHON}" "${CMAKE_CURRENT_LIST_DIR}/add_ask.py" "${src}" "space down space" -- "${BIGA}" update
  OUTPUT_VARIABLE out ERROR_VARIABLE out RESULT_VARIABLE rc)
check("biga update (menu)" 0 "2 up to date.*Which ones to update.*major::major: 1.0 -> 2.0" "${rc}" "${out}")
expect_deps("${newer}")

# A commit is left alone; no release left.
git(major rev-parse HEAD)
string(REPLACE "TAG \"1.0\"" "TAG ${out}" pinned "${deps}")
file(WRITE "${src}/cmake/biga/deps.cmake" "${pinned}")
biga(1 "major::major: its TAG is a commit. Give the version: biga update major@<version>" update major)
biga(0 "major::major: [0-9a-f]+ -> 2.0" update major@2.0)

# A project that didn't configure before the update: said, nothing changed.
file(READ "${src}/cmake/biga/deps.cmake" deps)
string(APPEND deps "message(FATAL_ERROR \"mine\")\n")
file(WRITE "${src}/cmake/biga/deps.cmake" "${deps}")
biga(1 "mine.*doesn't configure as it is" update major@1.0)
expect_deps("${deps}")
message(STATUS "biga update: checked")
