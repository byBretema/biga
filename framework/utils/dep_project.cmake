# CMAKE_PROJECT_INCLUDE of a dep (__biga_build_dep): runs in its directory, at its
# project(). At the end of that directory testing goes off, so CMake writes no
# CTestTestfile.cmake there and ctest doesn't get to its tests or its subdirs'.
if(__biga_project_include AND NOT __biga_project_include STREQUAL CMAKE_CURRENT_LIST_FILE)
  include("${__biga_project_include}")
endif()
cmake_language(DEFER CALL set CMAKE_TESTING_ENABLED "")
