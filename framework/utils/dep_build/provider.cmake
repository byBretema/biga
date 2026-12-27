# CMAKE_PROJECT_TOP_LEVEL_INCLUDES of a dep built apart (dep_store.cmake): one that
# fetches another library is built in the project, where it can share it. Found
# before the download.
macro(__px_store_provider method name)
  string(TOLOWER "${name}" __px_fetched_name)
  if(NOT __px_fetched_name STREQUAL PX_DEP_ID)
    file(WRITE "${CMAKE_BINARY_DIR}/px_fetches.txt" "${name}")
    message(FATAL_ERROR "px: it fetches ${name}")
  endif()
endmacro()
cmake_language(SET_DEPENDENCY_PROVIDER __px_store_provider SUPPORTED_METHODS FETCHCONTENT_MAKEAVAILABLE_SERIAL)
