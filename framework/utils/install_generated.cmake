# At install: a lib's generated headers, those of BIGA_GENERATED_DIR under its
# include path (__biga_install_headers). Then, as the build may write them.

include(${CMAKE_CURRENT_LIST_DIR}/sources.cmake)


# The generated headers in `dir` to install, relative to it. not_ours: dirs in it of
# other libs. globs: PRIVATE_HEADERS, as biga_make_lib reads them in the lib's dir.
function(__biga_generated_headers out dir not_ours globs)
  file(GLOB_RECURSE all "${dir}/*")
  __biga_filter_exts(headers INCLUDE "${__biga_header_exts}" ${all})
  foreach(glob IN LISTS not_ours globs)
    __biga_glob_pattern(pattern "${dir}" "${glob}")
    file(GLOB_RECURSE private "${pattern}")
    if(private)
      list(REMOVE_ITEM headers ${private})
    endif()
  endforeach()
  set(relative "")
  foreach(header IN LISTS headers)
    cmake_path(RELATIVE_PATH header BASE_DIRECTORY "${dir}")
    list(APPEND relative "${header}")
  endforeach()
  set(${out} ${relative} PARENT_SCOPE)
endfunction()


# dest: of the install.
function(__biga_install_generated dir dest not_ours globs)
  __biga_generated_headers(headers "${dir}" "${not_ours}" "${globs}")
  cmake_path(ABSOLUTE_PATH dest BASE_DIRECTORY "${CMAKE_INSTALL_PREFIX}")
  foreach(header IN LISTS headers)
    cmake_path(GET header PARENT_PATH sub)
    file(INSTALL "${dir}/${header}" DESTINATION "${dest}/${sub}")
  endforeach()
endfunction()
