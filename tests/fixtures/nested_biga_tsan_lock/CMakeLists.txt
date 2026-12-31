cmake_minimum_required(VERSION 3.28)
# Laid over the template (tests/prepare.cmake) next to the libs_with_deps
# copy, which it nests.
include(cmake/biga/internal/biga.cmake)

biga_pre_project(BIGA_VERSION 0.1)
project(nest)
biga_post_project()

add_subdirectory(../libs_with_deps lib)
add_subdirectory(projects)
biga_setup_testing()
add_subdirectory(tests)

if(NOT TARGET lib_tool)
  biga_log_fatal("the nested project's exe should be named lib_tool")
endif()
get_target_property(marked lib_tool biga_fixture_marked)
if(NOT marked)
  biga_log_fatal("BIGA_TARGET should name the nested exe lib_tool")
endif()
