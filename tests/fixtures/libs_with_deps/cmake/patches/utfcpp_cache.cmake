# Second PATCH of utfcpp (a list, applied in order; checked by tests/test_patch).
# Its CMake also forces a compile flag into the cache, as libwebm does: biga
# must undo it, or every target would get it (test_patch #errors on it). An
# empty new CMAKE_DEBUG_POSTFIX (assimp's) is removed without a warning, and
# its option(BUILD_SHARED_LIBS ON) (assimp's, SVT-AV1's) reaches no later dep.
# Its configure's warning is hidden (no BIGA_DEPS_WARNINGS): libs_*_configure.
if(DEFINED biga_fixture_first_patch)
  message(FATAL_ERROR "the first PATCH script's variable reached the second")
endif()
file(APPEND "${BIGA_DEP_SOURCE_DIR}/source/utf8.h" "\n#define BIGA_PATCHED_UTFCPP_SECOND 1\n")
file(APPEND "${BIGA_DEP_SOURCE_DIR}/CMakeLists.txt"
  "\nset(CMAKE_CXX_FLAGS \"\${CMAKE_CXX_FLAGS} -DBIGA_DEP_CACHE_LEAK\" CACHE STRING \"\" FORCE)\n"
  "set(CMAKE_DEBUG_POSTFIX \"\" CACHE STRING \"\")\n"
  "option(BUILD_SHARED_LIBS \"\" ON)\n"
  "message(WARNING \"biga fixture: a dep's configure warning\")\n")
