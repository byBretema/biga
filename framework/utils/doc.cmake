# The web of the public headers of the project's libs, with Doxygen (`biga doc`):
#   <project>_doc               <build>/doc/html/
#   <project>_doc_undocumented  <build>/doc/undocumented.txt, what has no comment
# Neither is in `all`. Top-level project with libs only; without Doxygen, both
# exist and say how to get it. Options: the project's cmake/doxygen.cmake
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
    get_property(export_header TARGET ${target} PROPERTY __biga_export_header)
    get_target_property(prefix ${target} __biga_include_prefix)
    get_target_property(dir ${target} __biga_doc_dir)
    foreach(header IN LISTS own)
      # A page per file: how to include it. Also makes Doxygen see the free
      # functions of a file that has no comment of its own.
      file(RELATIVE_PATH rel "${dir}" "${header}")
      string(APPEND pages "/** @file \"${header}\"\n * @code{.cpp}\n * #include \"${prefix}/${rel}\"\n * @endcode\n */\n")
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

  find_package(Doxygen QUIET)
  if(NOT DOXYGEN_FOUND)
    foreach(target ${doc} ${doc}_undocumented)
      add_custom_target(${target}
        COMMAND "${CMAKE_COMMAND}" -E echo "Doxygen isn't installed (https://www.doxygen.nl/download.html): install it and configure again"
        COMMAND "${CMAKE_COMMAND}" -E false VERBATIM)
    endforeach()
    file(CONFIGURE OUTPUT "${record}" CONTENT "${doc}\n\n\n")
    return()
  endif()

  include("${PROJECT_SOURCE_DIR}/cmake/doxygen.cmake" OPTIONAL)

  # CMake would turn it on wherever dot is installed: the same web on every machine.
  __biga_doc_default(HAVE_DOT NO)
  if(DOXYGEN_HAVE_DOT AND NOT DOXYGEN_DOT_FOUND)
    biga_log_warning("DOXYGEN_HAVE_DOT is on, but Graphviz (dot) isn't installed: no diagrams in the documentation")
    set(DOXYGEN_HAVE_DOT NO)
  endif()
  __biga_doc_default(OUTPUT_DIRECTORY "${CMAKE_BINARY_DIR}/doc")
  __biga_doc_default(HTML_OUTPUT html)
  __biga_doc_default(HTML_FILE_EXTENSION .html)
  __biga_doc_default(EXTRACT_ALL YES)
  __biga_doc_default(WARN_IF_UNDOCUMENTED NO)
  __biga_doc_default(QUIET YES)
  __biga_doc_default(BUILTIN_STL_SUPPORT YES)
  __biga_doc_default(SHOW_HEADERFILE NO)
  __biga_doc_default(SHOW_INCLUDE_FILES NO)
  __biga_doc_default(MACRO_EXPANSION YES)
  __biga_doc_default(EXPAND_ONLY_PREDEF YES)
  __biga_doc_default(STRIP_FROM_PATH "${PROJECT_SOURCE_DIR}/projects;${PROJECT_SOURCE_DIR}")
  # First: Doxygen takes the first that matches. biga_doc_files.dox: no .build/ among the files.
  list(PREPEND DOXYGEN_STRIP_FROM_PATH "${CMAKE_BINARY_DIR}")
  list(APPEND DOXYGEN_PREDEFINED ${macros})
  if(NOT DEFINED DOXYGEN_USE_MDFILE_AS_MAINPAGE AND EXISTS "${PROJECT_SOURCE_DIR}/README.md")
    set(DOXYGEN_USE_MDFILE_AS_MAINPAGE "${PROJECT_SOURCE_DIR}/README.md")
  endif()

  if("${DOXYGEN_WARN_LOGFILE}" STREQUAL "")
    unset(DOXYGEN_WARN_LOGFILE) # empty, CMake makes it the build dir
  endif()

  # doxygen_add_docs writes INPUT from its arguments: the project's are more of them.
  set(inputs ${DOXYGEN_INPUT})
  if(DOXYGEN_USE_MDFILE_AS_MAINPAGE)
    list(APPEND inputs "${DOXYGEN_USE_MDFILE_AS_MAINPAGE}")
  endif()
  unset(DOXYGEN_INPUT)
  set(pages_file "${CMAKE_BINARY_DIR}/biga_doc_files.dox")
  file(CONFIGURE OUTPUT "${pages_file}" CONTENT "${pages}" @ONLY)
  list(APPEND inputs ${headers} "${pages_file}")
  list(REMOVE_DUPLICATES inputs)

  cmake_path(ABSOLUTE_PATH DOXYGEN_OUTPUT_DIRECTORY BASE_DIRECTORY "${PROJECT_SOURCE_DIR}" NORMALIZE OUTPUT_VARIABLE out)
  set(html "${out}/${DOXYGEN_HTML_OUTPUT}")
  doxygen_add_docs(${doc} ${inputs}
    WORKING_DIRECTORY "${PROJECT_SOURCE_DIR}" COMMENT "Documentation of ${project}")
  # Doxygen leaves the pages of what is gone. In the build dir only: elsewhere it may not be all its.
  cmake_path(IS_PREFIX CMAKE_BINARY_DIR "${html}" NORMALIZE inside)
  if(inside)
    add_custom_target(${doc}_clean COMMAND "${CMAKE_COMMAND}" -E rm -rf "${html}" COMMENT "Removing the last documentation" VERBATIM)
    add_dependencies(${doc} ${doc}_clean)
  endif()

  # EXTRACT_ALL turns the warnings off: a run of their own, that writes nothing else.
  set(log "${CMAKE_BINARY_DIR}/biga_doc_undocumented/warnings.log")
  set(DOXYGEN_OUTPUT_DIRECTORY "${CMAKE_BINARY_DIR}/biga_doc_undocumented")
  set(DOXYGEN_EXTRACT_ALL NO)
  set(DOXYGEN_WARNINGS YES)
  set(DOXYGEN_WARN_IF_UNDOCUMENTED YES)
  set(DOXYGEN_WARN_AS_ERROR NO)
  set(DOXYGEN_WARN_FORMAT "$file:$line: $text")
  set(DOXYGEN_WARN_LOGFILE "${log}")
  set(DOXYGEN_GENERATE_TAGFILE "")
  # AUTOGEN_DEF: one small file; Doxygen complains without any format.
  foreach(format HTML LATEX RTF MAN XML DOCBOOK SQLITE3 PERLMOD)
    set(DOXYGEN_GENERATE_${format} NO)
  endforeach()
  set(DOXYGEN_GENERATE_AUTOGEN_DEF YES)
  doxygen_add_docs(${doc}_undocumented ${inputs}
    WORKING_DIRECTORY "${PROJECT_SOURCE_DIR}" COMMENT "What has no documentation in ${project}")
  add_custom_command(TARGET ${doc}_undocumented POST_BUILD
    COMMAND "${CMAKE_COMMAND}" -D "LOG=${log}" -D "OUT=${CMAKE_BINARY_DIR}/doc/undocumented.txt"
      -D "ROOT=${PROJECT_SOURCE_DIR}" -P "${__biga_base_dir}/utils/doc_undocumented.cmake" VERBATIM)

  # For `biga doc`: the target, the page to open.
  file(CONFIGURE OUTPUT "${record}" CONTENT "${doc}\n${html}/index${DOXYGEN_HTML_FILE_EXTENSION}\n" @ONLY)
endfunction()


# biga's value of DOXYGEN_<name>, unless the project set one.
macro(__biga_doc_default name value)
  if(NOT DEFINED DOXYGEN_${name})
    set(DOXYGEN_${name} "${value}")
  endif()
endmacro()
