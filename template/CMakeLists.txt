cmake_minimum_required(VERSION 3.28)

include(cmake/biga/biga.cmake)

biga_pre_project(BIGA_VERSION 0.18)
project(myproj VERSION 0.1.0 DESCRIPTION "")
biga_post_project()

biga_log_header("Sub Projects")
add_subdirectory(projects)

# Tests are skipped when used as a subproject.
if(PROJECT_IS_TOP_LEVEL)
  biga_setup_testing()
  add_subdirectory(tests)
endif()

biga_setup_export()

biga_log_header("Done!")
