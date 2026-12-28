# A project with nothing of its own (dep_reach.cmake, __biga_store_blank): what CMake,
# the compilers and the toolchain file make of its variables, hashed.
cmake_minimum_required(VERSION 3.28)
project(biga_blank LANGUAGES ${BIGA_DEP_LANGUAGES})
include(GNUInstallDirs)
include("${CMAKE_CURRENT_LIST_DIR}/../../dep_reach.cmake")

get_cmake_property(names VARIABLES)
list(FILTER names INCLUDE REGEX "^[A-Za-z][A-Za-z0-9_]*$")
list(SORT names)
set(text "")
if(EXISTS "${CMAKE_BINARY_DIR}/blank.cmake") # its first configure
  include("${CMAKE_BINARY_DIR}/blank.cmake")
  file(READ "${CMAKE_BINARY_DIR}/blank.cmake" text) # some are only there
  string(REPLACE "# end\n" "" text "${text}")
endif()
set(own "")
get_property(only_here GLOBAL PROPERTY __biga_store_only_here)
foreach(name IN LISTS names)
  __biga_store_hashes(hashes "${${name}}")
  set(hashes ${blank_${name}} ${hashes})
  list(REMOVE_DUPLICATES hashes)
  string(APPEND text "set(blank_${name} \"${hashes}\")\n")
  # Nor one that names this build dir, another each time.
  string(FIND "${${name}}" "${CMAKE_BINARY_DIR}" at)
  if(name MATCHES "^CMAKE_" AND NOT name MATCHES "${only_here}" AND at EQUAL -1)
    string(APPEND own "${name} ${hashes}\n")
  endif()
endforeach()
string(SHA1 hash "${own}")
file(WRITE "${CMAKE_BINARY_DIR}/blank.cmake" "${text}set(blank_hash ${hash})\n# end\n")
