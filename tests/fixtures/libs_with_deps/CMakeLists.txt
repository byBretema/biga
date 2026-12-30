cmake_minimum_required(VERSION 3.28)
# Laid over the template (tests/prepare.cmake): cmake/biga/internal/biga.cmake is its loader.
include(cmake/biga/internal/biga.cmake)

biga_pre_project(BIGA_VERSION 0.10)
project(lib VERSION 1.2.3)
biga_post_project()

add_subdirectory(projects)
if(PROJECT_IS_TOP_LEVEL)
  biga_setup_testing()
  add_subdirectory(tests)
endif()

biga_setup_export()
