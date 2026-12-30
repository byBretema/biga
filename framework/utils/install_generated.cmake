# At install: a lib's generated headers, those of BIGA_GENERATED_DIR under its
# include path (__biga_install_headers). Then, as the build may write them.

include(${CMAKE_CURRENT_LIST_DIR}/sources.cmake)


# dir: the headers', dest: of the install. not_ours: dirs in it of other libs.
# globs: PRIVATE_HEADERS, as biga_make_lib reads them in the lib's dir.
function(__biga_install_generated dir dest not_ours globs)
  file(GLOB_RECURSE all "${dir}/*")
  __biga_filter_exts(headers INCLUDE "${__biga_header_exts}" ${all})
  foreach(glob IN LISTS not_ours globs)
    set(pattern "${dir}/${glob}")
    if(IS_DIRECTORY "${pattern}")
      string(APPEND pattern "/*")
    endif()
    file(GLOB_RECURSE private "${pattern}")
    if(private)
      list(REMOVE_ITEM headers ${private})
    endif()
  endforeach()
  cmake_path(ABSOLUTE_PATH dest BASE_DIRECTORY "${CMAKE_INSTALL_PREFIX}")
  foreach(header IN LISTS headers)
    cmake_path(RELATIVE_PATH header BASE_DIRECTORY "${dir}" OUTPUT_VARIABLE rel)
    cmake_path(GET rel PARENT_PATH sub)
    file(INSTALL "${header}" DESTINATION "${dest}/${sub}")
  endforeach()
endfunction()
