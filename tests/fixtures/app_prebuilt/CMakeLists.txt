cmake_minimum_required(VERSION 3.28)

# Laid over the template (tests/prepare.cmake): cmake/biga/biga.cmake is its loader.
include(cmake/biga/biga.cmake)

biga_pre_project(BIGA_VERSION 0.1)
project(myproj VERSION 0.1.0 DESCRIPTION "")
biga_post_project()

biga_log_header("Sub Projects")
add_subdirectory(projects)

# Tests are skipped when used as a subproject.
if(PROJECT_IS_TOP_LEVEL)
  biga_setup_testing()
  add_subdirectory(tests)
endif()

# An app: its libs are its own, so no package, no headers.
biga_setup_export(NO_PACKAGE)

biga_log_header("Done!")
