# The web of the public headers of the project's libs, with Doxygen (`biga doc`):
#   <project>_doc  <build>/doc/: html/, warnings.txt, missing.txt (what has no comment)
# Not in `all`. Top-level project with libs only. Configure only writes what
# it needs, <build>/biga_doc/settings.cmake: Doxygen is looked for, and asked for
# its options, when it runs (doc_run/). Options: the project's cmake/biga/doxygen.cmake
# (DOXYGEN_<option>, CMake's FindDoxygen), then its own variables, then biga's.

include_guard(DIRECTORY)


# Deferred (__biga_targets_summary): every lib exists by then.
function(__biga_doc_targets project)
  if(NOT project STREQUAL CMAKE_PROJECT_NAME)
    return()
  endif()
  set(record "${CMAKE_BINARY_DIR}/biga_doc.txt")
  get_property(targets GLOBAL PROPERTY __biga_export_${project})
  set(headers "")
  set(pages "")
  set(macros "")
  foreach(target IN LISTS targets)
    # Exes and plugins have no consumers; a legacy dir's public headers aren't known.
    get_target_property(type ${target} TYPE)
    get_target_property(legacy ${target} __biga_legacy)
    if(legacy OR type MATCHES "^(EXECUTABLE|MODULE_LIBRARY)$")
      continue()
    endif()
    get_property(own TARGET ${target} PROPERTY __biga_headers)
    get_property(hidden TARGET ${target} PROPERTY __biga_private_headers)
    if(hidden)
      list(REMOVE_ITEM own ${hidden})
    endif()
    get_property(export_header TARGET ${target} PROPERTY __biga_export_header)
    get_target_property(prefix ${target} __biga_include_prefix)
    set(before "${prefix}/")
    if(prefix STREQUAL ".")
      set(before "")
    endif()
    get_target_property(dir ${target} __biga_doc_dir)
    foreach(header IN LISTS own)
      # A page per file: how to include it. Also makes Doxygen see the free
      # functions of a file that has no comment of its own.
      file(RELATIVE_PATH rel "${dir}" "${header}")
      string(APPEND pages "/** @file \"${header}\"\n * @code{.cpp}\n * #include \"${before}${rel}\"\n * @endcode\n */\n")
    endforeach()
    get_target_property(modules ${target} CXX_MODULE_SET)
    if(modules)
      list(APPEND own ${modules})
    endif()
    list(APPEND headers ${own})
    if(export_header)
      string(REGEX REPLACE "^${project}_" "" name "${target}")
      string(MAKE_C_IDENTIFIER "${project}_${name}" id)
      string(TOUPPER "${id}" id)
      list(APPEND macros "${id}_API=" "${id}_NO_EXPORT=" "${id}_DEPRECATED=")
    endif()
  endforeach()
  if(NOT headers)
    file(REMOVE "${record}")
    return()
  endif()

  set(doc ${project}_doc)
  if(TARGET ${doc}) # a lib named doc
    set(doc biga_${doc})
  endif()

  # Those of the file: a name Doxygen doesn't have is said.
  # The glob: one added later is seen without configuring by hand.
  file(GLOB unused CONFIGURE_DEPENDS "${PROJECT_SOURCE_DIR}/cmake/biga/doxygen.cmake" "${PROJECT_SOURCE_DIR}/README.md")
  get_cmake_property(before VARIABLES)
  include("${PROJECT_SOURCE_DIR}/cmake/biga/doxygen.cmake" OPTIONAL)
  get_cmake_property(after VARIABLES)
  list(FILTER after INCLUDE REGEX "^DOXYGEN_")
  set(from_file ${after})
  list(REMOVE_ITEM from_file ${before})

  __biga_doc_default(PROJECT_NAME "${PROJECT_NAME}")
  __biga_doc_default(PROJECT_NUMBER "${PROJECT_VERSION}")
  __biga_doc_default(PROJECT_BRIEF "${PROJECT_DESCRIPTION}")
  __biga_doc_default(OUTPUT_DIRECTORY "${CMAKE_BINARY_DIR}/doc")
  __biga_doc_default(HTML_OUTPUT html)
  __biga_doc_default(HTML_FILE_EXTENSION .html)
  __biga_doc_default(STRIP_FROM_PATH "${PROJECT_SOURCE_DIR}/projects;${PROJECT_SOURCE_DIR}")
  if(NOT DEFINED DOXYGEN_USE_MDFILE_AS_MAINPAGE AND EXISTS "${PROJECT_SOURCE_DIR}/README.md")
    set(DOXYGEN_USE_MDFILE_AS_MAINPAGE "${PROJECT_SOURCE_DIR}/README.md")
  endif()
  list(APPEND DOXYGEN_PREDEFINED ${macros})

  # The variables as they are; not what a find_package(Doxygen) of the project's found.
  set(work "${CMAKE_BINARY_DIR}/biga_doc")
  # A relative path is the project's; what is empty, as Doxygen takes it.
  cmake_path(ABSOLUTE_PATH DOXYGEN_OUTPUT_DIRECTORY BASE_DIRECTORY "${PROJECT_SOURCE_DIR}" NORMALIZE)
  if(DOXYGEN_HTML_OUTPUT STREQUAL "")
    set(DOXYGEN_HTML_OUTPUT html)
  endif()
  if(DOXYGEN_HTML_FILE_EXTENSION STREQUAL "")
    set(DOXYGEN_HTML_FILE_EXTENSION .html)
  endif()
  cmake_path(ABSOLUTE_PATH DOXYGEN_HTML_OUTPUT BASE_DIRECTORY "${DOXYGEN_OUTPUT_DIRECTORY}" NORMALIZE OUTPUT_VARIABLE BIGA_DOC_HTML)
  string(REGEX REPLACE "(.)/$" "\\1" BIGA_DOC_HTML "${BIGA_DOC_HTML}")
  set(BIGA_DOC_HEADERS "${headers}")
  set(BIGA_DOC_FROM_FILE "${from_file}")
  set(BIGA_DOC_ROOT "${PROJECT_SOURCE_DIR}")
  set(BIGA_DOC_BUILD "${CMAKE_BINARY_DIR}")
  get_cmake_property(vars VARIABLES)
  list(FILTER vars INCLUDE REGEX "^(DOXYGEN|BIGA_DOC)_|^CMAKE_DISABLE_FIND_PACKAGE_Doxygen$")
  list(FILTER vars EXCLUDE REGEX "^DOXYGEN_(FOUND|VERSION|DOT_FOUND|DOT_EXECUTABLE|SKIP_DOT)$")
  set(settings "")
  foreach(var IN LISTS vars)
    string(APPEND settings "set(${var} [==[${${var}}]==])\n")
  endforeach()
  file(CONFIGURE OUTPUT "${work}/settings.cmake" CONTENT "@settings@" @ONLY)
  file(CONFIGURE OUTPUT "${work}/files.dox" CONTENT "@pages@" @ONLY)

  set(run "${CMAKE_COMMAND}" -D "WORK=${work}" -D "GENERATOR=${CMAKE_GENERATOR}" -D "MAKE_PROGRAM=${CMAKE_MAKE_PROGRAM}")
  add_custom_target(${doc} COMMAND ${run} -P "${__biga_base_dir}/utils/doc_run/run.cmake"
    COMMENT "Documentation of ${project}" VERBATIM)

  # For `biga doc`: the target, the page to open.
  file(CONFIGURE OUTPUT "${record}" CONTENT "${doc}\n${BIGA_DOC_HTML}/index${DOXYGEN_HTML_FILE_EXTENSION}\n" @ONLY)
endfunction()


# biga's value of DOXYGEN_<name>, unless the project set one. Not a macro: a \ or a $ of
# the project's description would be read as code.
function(__biga_doc_default name value)
  if(NOT DEFINED DOXYGEN_${name})
    set(DOXYGEN_${name} "${value}" PARENT_SCOPE)
  endif()
endfunction()
