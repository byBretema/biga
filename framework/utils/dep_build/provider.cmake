# CMAKE_PROJECT_TOP_LEVEL_INCLUDES of a dep built apart (dep_store.cmake): one that
# fetches another library is built in the project, where it can share it. Found
# before the download.
macro(__biga_store_provider method name)
  string(TOLOWER "${name}" __biga_fetched_name)
  if(NOT __biga_fetched_name STREQUAL BIGA_DEP_ID)
    file(WRITE "${CMAKE_BINARY_DIR}/biga_fetches.txt" "${name}")
    message(FATAL_ERROR "biga: it fetches ${name}")
  endif()
endmacro()
cmake_language(SET_DEPENDENCY_PROVIDER __biga_store_provider SUPPORTED_METHODS FETCHCONTENT_MAKEAVAILABLE_SERIAL)
