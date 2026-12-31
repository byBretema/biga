# cmake -D BIGA=<biga> -D TEMPLATE=<dir> -D BIGA_DIR=<dir> -D WORK=<dir> -P tree.cmake
# `biga tree`, one copy of a dep that others fetch too, and the versions they ask
# for, from local git repos.
cmake_minimum_required(VERSION 3.28)
file(REMOVE_RECURSE "${WORK}")
set(src "${WORK}/project")
set(ENV{BIGA_DIR} "${BIGA_DIR}")
set(ENV{BIGA_DEPS_DIR} "${WORK}/deps")
# Not the box drawing characters: the same on every console.
set(ENV{PYTHONIOENCODING} ascii)
find_program(git git REQUIRED)
set(url "file://${WORK}")
if(WIN32)
  set(url "file:///${WORK}")
endif()

function(commit name tag)
  if(NOT EXISTS "${WORK}/${name}/.git")
    execute_process(COMMAND ${git} init -q WORKING_DIRECTORY "${WORK}/${name}" COMMAND_ERROR_IS_FATAL ANY)
  endif()
  foreach(args "add -A" "-c user.name=biga -c user.email=biga@localhost commit -q -m dep" "tag ${tag}")
    separate_arguments(args UNIX_COMMAND "${args}")
    execute_process(COMMAND ${git} ${args} WORKING_DIRECTORY "${WORK}/${name}" COMMAND_ERROR_IS_FATAL ANY)
  endforeach()
endfunction()

# A static lib <name>::<name>, whose function returns `value`; `before` and
# `after` its add_library.
function(lib name version value before after)
  file(WRITE "${WORK}/${name}/${name}.cpp" "int ${name}() { return ${value}; }\n")
  file(WRITE "${WORK}/${name}/include/${name}.hpp" "int ${name}();\n")
  file(WRITE "${WORK}/${name}/CMakeLists.txt" "cmake_minimum_required(VERSION 3.28)
project(${name} VERSION ${version} LANGUAGES CXX)
include(FetchContent)
${before}
add_library(${name} STATIC ${name}.cpp)
add_library(${name}::${name} ALIAS ${name})
target_include_directories(${name} PUBLIC \"\${CMAKE_CURRENT_SOURCE_DIR}/include\")
${after}
")
  commit(${name} v${version})
endfunction()

function(biga expected_rc regex)
  execute_process(COMMAND "${BIGA}" ${ARGN} WORKING_DIRECTORY "${src}"
    OUTPUT_VARIABLE out ERROR_VARIABLE out RESULT_VARIABLE rc)
  string(REGEX REPLACE "[ \r\n]+" " " flat "${out}")
  if(NOT rc EQUAL expected_rc OR NOT flat MATCHES "${regex}")
    message(FATAL_ERROR "biga ${ARGN}: exit ${rc}, expected ${expected_rc} and '${regex}':\n${out}")
  endif()
  set(out "${flat}" PARENT_SCOPE)
endfunction()

# The whole tree, as printed.
function(tree expected)
  execute_process(COMMAND "${BIGA}" tree ${ARGN} WORKING_DIRECTORY "${src}"
    OUTPUT_VARIABLE out ERROR_VARIABLE err RESULT_VARIABLE rc)
  string(REPLACE "\r" "" out "${out}")
  if(rc OR NOT out STREQUAL expected)
    message(FATAL_ERROR "biga tree ${ARGN}: exit ${rc}, expected\n${expected}got\n${out}${err}")
  endif()
endfunction()

# cmake/biga/deps.cmake: these repos (<name>@<tag>), in this order.
function(deps)
  set(text "")
  foreach(dep IN LISTS ARGN)
    string(REPLACE "@" ";" dep "${dep}")
    list(GET dep 0 name)
    list(GET dep 1 tag)
    string(APPEND text "biga_import_dependency(${name}::${name} REPOSITORY \"${url}/${name}\" TAG ${tag})\n")
  endforeach()
  file(WRITE "${src}/cmake/biga/deps.cmake" "${text}")
endfunction()

set(fetch_base "FetchContent_Declare(base # a comment
  GIT_REPOSITORY \"${url}/base\"
  GIT_TAG \${BASE_VERSION})")
lib(base 1.0 11 "file(WRITE \"\${CMAKE_CURRENT_BINARY_DIR}/base_made.h\" \"\")" "")
lib(base 2.0 12 "" "")
# Fetches its own, and uses its sources.
lib(fetcher 1.0 "base()" "set(BASE_VERSION v2.0)
${fetch_base}
FetchContent_MakeAvailable(base)
if(NOT EXISTS \"\${base_SOURCE_DIR}/include/base.hpp\")
  message(FATAL_ERROR \"no sources of base\")
endif()
if(NEEDS_MADE AND NOT EXISTS \"\${base_BINARY_DIR}/base_made.h\")
  message(FATAL_ERROR \"no build dir of base\")
endif()" "target_link_libraries(fetcher PUBLIC base::base)")
file(WRITE "${WORK}/fetcher/fetcher.cpp" "#include \"base.hpp\"\nint fetcher() { return base(); }\n")
commit(fetcher v1.1)
# Takes the one that's there, without a word.
lib(taker 1.0 3 "set(BASE_VERSION v2.0)
if(NOT TARGET base::base)
  ${fetch_base}
  FetchContent_MakeAvailable(base)
endif()" "target_link_libraries(taker PRIVATE base::base)")
# A minimum, below what's used: fine. And a fetch in a dir that isn't built.
lib(easy 1.0 4 "find_package(base 0.5 QUIET)
if(FALSE)
  FetchContent_Declare(taker GIT_REPOSITORY \"${url}/taker\" GIT_TAG v9.0)
endif()" "target_link_libraries(easy PUBLIC base::base)")
# Another library that is called base too.
lib(other 1.0 5 "" "")
file(READ "${WORK}/other/CMakeLists.txt" text)
string(REPLACE "other::other" "other::base" text "${text}")
file(WRITE "${WORK}/other/CMakeLists.txt" "${text}")
commit(other v1.1)
lib(namesake 1.0 6 "FetchContent_Declare(base GIT_REPOSITORY \"${url}/other\" GIT_TAG v1.1)
FetchContent_MakeAvailable(base)" "target_link_libraries(namesake PUBLIC other::base)")
# With CPM, or what matters of it here: it adds the dir of CPM_<name>_SOURCE.
lib(packager 1.0 7 "function(CPMAddPackage)
  if(NOT CPM_base_SOURCE)
    message(FATAL_ERROR \"packager gets its own base\")
  endif()
  FetchContent_Declare(base SOURCE_DIR \"\${CPM_base_SOURCE}\")
  FetchContent_GetProperties(base)
  if(NOT base_POPULATED)
    FetchContent_Populate(base)
  endif()
  add_subdirectory(\"\${base_SOURCE_DIR}\" \"\${base_BINARY_DIR}\")
endfunction()
CPMAddPackage(GIT_REPOSITORY \"${url}/base\" VERSION 2.0)" "target_link_libraries(packager PUBLIC base::base)")
# As before FetchContent_MakeAvailable.
lib(oldest 1.0 8 "FetchContent_Declare(Base GIT_REPOSITORY \"${url}/base\" GIT_TAG v2.0)
FetchContent_GetProperties(Base)
if(NOT base_POPULATED)
  FetchContent_Populate(Base)
  add_subdirectory(\${base_SOURCE_DIR} \${base_BINARY_DIR} EXCLUDE_FROM_ALL)
endif()" "target_link_libraries(oldest PUBLIC base::base)")

# Fetches without looking whether another did; and one that never runs its own.
lib(unchecked 1.0 9 "FetchContent_Declare(base GIT_REPOSITORY \"${url}/base\" GIT_TAG v2.0)
FetchContent_Populate(base)
add_subdirectory(\${base_SOURCE_DIR} \${base_BINARY_DIR})" "target_link_libraries(unchecked PUBLIC base::base)")
lib(guarded 1.0 9 "if(NOT TARGET base::base)
  FetchContent_Declare(base GIT_REPOSITORY \"${url}/base\" GIT_TAG v2.0)
  FetchContent_Populate(base)
  add_subdirectory(\${base_SOURCE_DIR} \${base_BINARY_DIR})
endif()" "target_link_libraries(guarded PUBLIC base::base)")
# Adds its dir also when another dep fetched it.
lib(always 1.0 9 "FetchContent_Declare(base GIT_REPOSITORY \"${url}/base\" GIT_TAG v2.0)
FetchContent_GetProperties(base)
if(NOT base_POPULATED)
  FetchContent_Populate(base)
endif()
add_subdirectory(\${base_SOURCE_DIR} \${base_BINARY_DIR}/always)" "target_link_libraries(always PUBLIC base::base)")

execute_process(COMMAND "${BIGA}" init project WORKING_DIRECTORY "${WORK}" OUTPUT_QUIET COMMAND_ERROR_IS_FATAL ANY)
foreach(args "app" "util;--lib" "util;--test")
  biga(0 "" new ${args})
endforeach()
file(WRITE "${src}/projects/app/main.cpp" "#include <fetcher.hpp>\nint main() { return fetcher(); }\n")
file(GLOB mains "${src}/projects/app/*.cpp")
if(NOT mains STREQUAL "${src}/projects/app/main.cpp")
  message(FATAL_ERROR "biga new app no longer writes main.cpp: ${mains}")
endif()
file(WRITE "${src}/projects/app/CMakeLists.txt" "biga_make_exe(app NO_INSTALL DEPS fetcher::fetcher project::util oldest::oldest)\n")
file(WRITE "${src}/tests/CMakeLists.txt" "biga_make_tests(DEPS project::util)\n")
file(WRITE "${src}/projects/util/CMakeLists.txt"
  "biga_make_lib(util STATIC NO_INSTALL DEPS base::base windows:taker::taker linux:taker::taker macos:taker::taker PRIVATE_DEPS easy::easy)\n")

# Imported before: one copy, the project's, built and run. Each asks for 2.0.
deps(base@v1.0 packager@v1.0 fetcher@v1.1 taker@v1.0 easy@v1.0 oldest@v1.0)
biga(11 "maybe: fetcher::fetcher asks for base::base v2.0, but v1.0 is used, imported by project. To use that one: biga update base::base@v2.0. Who uses it: biga tree --who base::base.*maybe: taker::taker asks for base::base v2.0" run app)
if(NOT out MATCHES "If fetcher::fetcher fetches base, it gets base::base v1.0" OR out MATCHES "easy::easy asks|asks for taker"
    OR NOT out MATCHES "If packager::packager fetches base, it gets" OR NOT out MATCHES "If oldest::oldest fetches Base, it gets")
  message(FATAL_ERROR "expected base shared by its three fetchers, and nothing of easy:\n${out}")
endif()
tree("app
|- fetcher::fetcher v1.1
|  `- base::base v1.0  maybe: v2.0 is asked for
|- oldest::oldest v1.0
|  `- base::base v1.0  maybe: v2.0 is asked for
`- util (static)
   |- base::base v1.0
   |- easy::easy v1.0  PRIVATE_DEPS
   |  `- base::base v1.0
   `- taker::taker v1.0
      `- base::base v1.0  maybe: v2.0 is asked for

Used by no target (biga remove <dependency>):
  packager::packager v1.0
")
tree("base::base v1.0
|- easy::easy v1.0
|  `- util (static)  PRIVATE_DEPS
|     |- app
|     `- test_util (test)
|- fetcher::fetcher v1.1  maybe: asks for v2.0
|  `- app
|- oldest::oldest v1.0  maybe: asks for v2.0
|  `- app
|- packager::packager v1.0  maybe: asks for 2.0
|- taker::taker v1.0  maybe: asks for v2.0
|  `- util (static)  DEPS  (above)
`- util (static)  DEPS  (above)
" --who base)
tree("packager::packager v1.0
   no target uses it: biga remove packager::packager
" --who packager)
tree("taker::taker v1.0\n`- base::base v1.0  maybe: v2.0 is asked for\n" taker)
biga(1 "no target or dependency nope. There are: app, base::base," tree nope)
# For scripts: nothing but JSON on stdout, also when it configures first.
function(json out)
  execute_process(COMMAND "${BIGA}" ${ARGN} --json WORKING_DIRECTORY "${src}" OUTPUT_VARIABLE text COMMAND_ERROR_IS_FATAL ANY)
  string(JSON type ERROR_VARIABLE error TYPE "${text}")
  if(NOT type STREQUAL "OBJECT")
    message(FATAL_ERROR "biga ${ARGN} --json: ${error}\n${text}")
  endif()
  string(REGEX REPLACE "[ \n]+" "" text "${text}")
  set(${out} "${text}" PARENT_SCOPE)
endfunction()
file(TOUCH "${src}/cmake/biga/deps.cmake")
json(all tree)
json(some tree app)
json(who tree --who base::base)
json(list list)
foreach(check
    "all|\"id\":\"base::base\",\"name\":\"base::base\",\"version\":\"v1.0\",\"source\":\"git\""
    "all|\"id\":\"fetcher::fetcher\".*\"uses\":\\[.\"id\":\"base::base\",\"private\":false,\"asks_for\":\"v2.0\",\"sure\":(true|false)"
    "some|\"id\":\"app\",\"name\":\"app\",\"kind\":\"exe\",\"uses\":\\[."
    "who|\"id\":\"app\""
    "list|\"configured\":true,\"executables\":\\[\"app\"")
  string(REGEX MATCH "^([a-z]+)\\|(.*)$" check "${check}")
  if(NOT "${${CMAKE_MATCH_1}}" MATCHES "${CMAKE_MATCH_2}")
    message(FATAL_ERROR "${CMAKE_MATCH_1}: no ${CMAKE_MATCH_2} in ${${CMAKE_MATCH_1}}")
  endif()
endforeach()
# Said once, then a line.
biga(0 "biga warning: maybe: fetcher::fetcher asks for base::base v2.0, v1.0 is used .in full" config)
# In the other order, with what base makes in its build dir: the later one still
# gets base's dirs.
deps(base@v1.0 oldest@v1.0 fetcher@v1.1 taker@v1.0 easy@v1.0)
foreach(order "oldest fetcher taker" "fetcher oldest taker" "taker oldest always fetcher" "packager fetcher taker always oldest"
    "taker packager fetcher oldest" "guarded unchecked fetcher oldest taker")
  separate_arguments(order)
  list(TRANSFORM order APPEND "@v1.0")
  list(TRANSFORM order REPLACE "fetcher@v1.0" "fetcher@v1.1")
  deps(base@v1.0 ${order} easy@v1.0)
  file(READ "${src}/cmake/biga/deps.cmake" text)
  file(WRITE "${src}/cmake/biga/deps.cmake" "set(NEEDS_MADE ON)\n${text}")
  execute_process(COMMAND ${CMAKE_COMMAND} -E rm -rf "${src}/.build")
  biga(11 "" run app)
endforeach()
# Without the import, in the same build dir: the dep's own.
file(READ "${src}/projects/app/CMakeLists.txt" app)
file(READ "${src}/projects/util/CMakeLists.txt" util)
file(WRITE "${src}/projects/app/CMakeLists.txt" "biga_make_exe(app NO_INSTALL DEPS fetcher::fetcher)\n")
file(WRITE "${src}/projects/util/CMakeLists.txt" "biga_make_lib(util STATIC NO_INSTALL)\n")
deps(fetcher@v1.1)
biga(12 "" run app)
file(WRITE "${src}/projects/app/CMakeLists.txt" "${app}")
file(WRITE "${src}/projects/util/CMakeLists.txt" "${util}")
deps(base@v1.0 fetcher@v1.1 oldest@v1.0 taker@v1.0 easy@v1.0)
# One name, two libraries: the first dep only names it, the second fetches it.
file(APPEND "${src}/cmake/biga/deps.cmake" "biga_import_dependency(namesake::namesake REPOSITORY \"${url}/namesake\" TAG v1.0)\n")
biga(1 "maybe: namesake::namesake fetches another library called base, but gets base::base: .*import that library too, before namesake::namesake" config)
deps(base@v1.0 packager@v1.0 fetcher@v1.1 taker@v1.0 easy@v1.0 oldest@v1.0)
biga(0 "" config)
biga(11 "" run app)
biga(0 "" tree project::util)
# What a version gives: nothing more to say.
biga(0 "" update base@v2.0)
biga(12 "" run app)
biga(0 "base::base v2.0" tree)
if(out MATCHES "maybe")
  message(FATAL_ERROR "nobody asks for another version now:\n${out}")
endif()
# Off: CMake's error, as each makes its own.
deps(base@v1.0 fetcher@v1.1 taker@v1.0 easy@v1.0 oldest@v1.0)
execute_process(COMMAND ${CMAKE_COMMAND} --preset debug -D BIGA_DEPS_ONE_COPY=OFF WORKING_DIRECTORY "${src}"
  OUTPUT_VARIABLE out ERROR_VARIABLE out RESULT_VARIABLE rc)
if(NOT rc OR NOT out MATCHES "cannot create target \"base\"")
  message(FATAL_ERROR "BIGA_DEPS_ONE_COPY=OFF: expected both copies' error:\n${out}")
endif()
execute_process(COMMAND ${CMAKE_COMMAND} -E rm -rf "${src}/.build")

# Imported after: said, with what to do.
deps(fetcher@v1.1 base@v1.0 taker@v1.0 easy@v1.0 oldest@v1.0)
biga(1 "bring base::base, one declared in cmake/biga/deps.cmake:2: fetcher::fetcher, imported before, already fetched its own v2.0. Put this import above fetcher::fetcher's, and both use it" tree)
execute_process(COMMAND ${CMAKE_COMMAND} -E rm -rf "${src}/.build")

# Not imported: the dep's own, which the lock doesn't hold. One of the same
# name from another repo is another library.
deps(fetcher@v1.1)
file(WRITE "${src}/projects/app/CMakeLists.txt" "biga_make_exe(app NO_INSTALL DEPS fetcher::fetcher project::util)\n")
file(APPEND "${src}/cmake/biga/deps.cmake" "biga_import_prebuilt(sdk::sdk DIR \"${WORK}/base\")\nfind_package(Threads REQUIRED)\n")
file(WRITE "${src}/projects/util/CMakeLists.txt" "biga_make_lib(util SHARED NO_INSTALL DEPS sdk::sdk PRIVATE_DEPS Threads::Threads)\n")
tree("app
|- fetcher::fetcher v1.1
|  `- base 2.0  fetched by fetcher::fetcher, not in deps.lock
`- util (shared)
   |- sdk::sdk  prebuilt
   `- Threads::Threads  system  PRIVATE_DEPS
")
deps(base@v1.0 namesake@v1.0)
file(WRITE "${src}/projects/app/CMakeLists.txt" "biga_make_exe(app NO_INSTALL DEPS base::base)\n")
file(WRITE "${src}/projects/app/main.cpp" "int main() {}\n")
file(WRITE "${src}/projects/util/CMakeLists.txt" "biga_make_lib(util STATIC NO_INSTALL DEPS namesake::namesake)\n")
tree("app
`- base::base v1.0
util (static)
`- namesake::namesake v1.0
   `- other 1.0  fetched by namesake::namesake, not in deps.lock
")

# A nested biga project's import of another version: who asks for which.
execute_process(COMMAND "${BIGA}" init child WORKING_DIRECTORY "${WORK}" OUTPUT_QUIET COMMAND_ERROR_IS_FATAL ANY)
execute_process(COMMAND "${BIGA}" new core --lib WORKING_DIRECTORY "${WORK}/child" OUTPUT_QUIET COMMAND_ERROR_IS_FATAL ANY)
file(WRITE "${WORK}/child/cmake/biga/deps.cmake" "biga_import_dependency(base::base REPOSITORY \"${url}/base\" TAG v2.0)\n")
file(WRITE "${WORK}/child/projects/core/CMakeLists.txt" "biga_make_lib(core STATIC PRIVATE_DEPS base::base)\n")
commit(child v1.0)
file(WRITE "${src}/cmake/biga/deps.cmake" "biga_import_dependency(base::base REPOSITORY \"${url}/base\" TAG v1.0)
biga_import_dependency(child::core REPOSITORY \"${url}/child\" TAG v1.0)\n")
file(WRITE "${src}/projects/util/CMakeLists.txt" "biga_make_lib(util STATIC NO_INSTALL DEPS child::core)\n")
biga(0 "biga warning: child imports base::base v2.0, but v1.0 is used, imported before by project. To use that one: biga update base::base@v2.0" config)
tree("child::core v1.0\n`- base::base v1.0  v2.0 is asked for\n" core)
message(STATUS "biga tree: checked")
