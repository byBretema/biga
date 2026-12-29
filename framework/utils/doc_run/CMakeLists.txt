# Writes Doxyfile.web and Doxyfile.missing, for run.cmake: the project's options and
# biga's, those the installed Doxygen has. doxygen.txt: its path, empty without one. notes.txt:
# what isn't done as asked, for the file of warnings.
cmake_minimum_required(VERSION 3.28)
project(doc LANGUAGES NONE)
include("${WORK}/settings.cmake")

find_package(Doxygen QUIET)
if(NOT DOXYGEN_FOUND)
  file(WRITE "${CMAKE_BINARY_DIR}/doxygen.txt" "")
  return()
endif()
file(WRITE "${CMAKE_BINARY_DIR}/doxygen.txt" "${DOXYGEN_EXECUTABLE}")

# An option of another Doxygen, or a typo: CMake leaves it out without a word.
set(notes "")
if(EXISTS "${CMAKE_BINARY_DIR}/CMakeDoxyfile.in")
  file(READ "${CMAKE_BINARY_DIR}/CMakeDoxyfile.in" known)
  foreach(name IN LISTS BIGA_DOC_FROM_FILE)
    if(NOT known MATCHES "@${name}@" AND NOT name MATCHES "^DOXYGEN_(EXECUTABLE|VERBATIM_VARS)$")
      string(APPEND notes "cmake/doxygen.cmake: warning: Doxygen ${DOXYGEN_VERSION} has no ${name}, ignored\n")
    endif()
  endforeach()
endif()

macro(default name value)
  if(NOT DEFINED DOXYGEN_${name})
    set(DOXYGEN_${name} "${value}")
  endif()
endmacro()

# CMake would turn it on wherever dot is installed: the same web on every machine.
default(HAVE_DOT NO)
if(DOXYGEN_HAVE_DOT AND NOT DOXYGEN_DOT_FOUND)
  string(APPEND notes "cmake/doxygen.cmake: warning: DOXYGEN_HAVE_DOT is on, but Graphviz (dot) isn't installed: no diagrams\n")
  set(DOXYGEN_HAVE_DOT NO)
endif()
file(WRITE "${CMAKE_BINARY_DIR}/notes.txt" "${notes}")
default(EXTRACT_ALL YES)
default(WARN_IF_UNDOCUMENTED NO)
default(QUIET YES)
default(BUILTIN_STL_SUPPORT YES)
default(SHOW_HEADERFILE NO)
default(SHOW_INCLUDE_FILES NO)
default(MACRO_EXPANSION YES)
default(EXPAND_ONLY_PREDEF YES)
# biga's look: `biga.css` in HTML_EXTRA_STYLESHEET, which a project can take out or add to.
# It sets the variables of Doxygen's CSS, there since 1.9.5: an older one keeps its own look.
default(HTML_COLORSTYLE TOGGLE)
default(GENERATE_TREEVIEW YES)
default(DOT_IMAGE_FORMAT svg)
default(DOT_NODE_ATTR "shape=box,height=0.35,width=0.6")
default(HTML_EXTRA_STYLESHEET biga.css)
if(DOXYGEN_VERSION VERSION_LESS 1.9.5)
  list(REMOVE_ITEM DOXYGEN_HTML_EXTRA_STYLESHEET biga.css)
elseif("biga.css" IN_LIST DOXYGEN_HTML_EXTRA_STYLESHEET)
  include("${CMAKE_CURRENT_LIST_DIR}/palette.cmake")
  biga_doc_theme("${CMAKE_BINARY_DIR}/biga.css" theme.css)
  biga_doc_theme("${CMAKE_BINARY_DIR}/graph.css" graph.css) # run.cmake puts it in the diagrams
  list(TRANSFORM DOXYGEN_HTML_EXTRA_STYLESHEET REPLACE "^biga[.]css$" "${CMAKE_BINARY_DIR}/biga.css")
endif()
# First: Doxygen takes the first that matches. files.dox: no .build/ among the files.
list(PREPEND DOXYGEN_STRIP_FROM_PATH "${WORK}")
set(DOXYGEN_WARN_LOGFILE "${CMAKE_BINARY_DIR}/web.log") # run.cmake says how many, and writes the project's

# Lists that CMake's FindDoxygen takes for one value, and would write with their ;.
foreach(name INPUT_FILE_ENCODING AUTOLINK_IGNORE_WORDS EXTERNAL_TOOL_PATH PLANTUMLFILE_DIRS MERMAIDFILE_DIRS)
  if(DEFINED DOXYGEN_${name} AND NOT DOXYGEN_${name} STREQUAL ""
      AND NOT "DOXYGEN_${name}" IN_LIST DOXYGEN_VERBATIM_VARS)
    list(TRANSFORM DOXYGEN_${name} REPLACE "^([^\"].*)$" "\"\\1\"")
    list(JOIN DOXYGEN_${name} " " DOXYGEN_${name})
    list(APPEND DOXYGEN_VERBATIM_VARS DOXYGEN_${name})
  endif()
endforeach()

# doxygen_add_docs writes INPUT from its arguments: the project's are more of them.
set(inputs ${DOXYGEN_INPUT})
unset(DOXYGEN_INPUT)
if(DOXYGEN_USE_MDFILE_AS_MAINPAGE)
  list(APPEND inputs "${DOXYGEN_USE_MDFILE_AS_MAINPAGE}")
endif()
list(APPEND inputs ${BIGA_DOC_HEADERS} "${WORK}/files.dox")
list(REMOVE_DUPLICATES inputs)

doxygen_add_docs(web ${inputs} WORKING_DIRECTORY "${BIGA_DOC_ROOT}")

function(missing)
  # EXTRACT_ALL turns these warnings off: a run of their own, that writes nothing else.
  set(DOXYGEN_OUTPUT_DIRECTORY "${CMAKE_BINARY_DIR}/missing")
  set(DOXYGEN_EXTRACT_ALL NO)
  set(DOXYGEN_QUIET YES) # nobody reads its output: a full pipe would stop it
  set(DOXYGEN_WARNINGS YES)
  set(DOXYGEN_WARN_IF_UNDOCUMENTED YES)
  set(DOXYGEN_WARN_AS_ERROR NO)
  set(DOXYGEN_WARN_FORMAT "$file:$line: $text")
  set(DOXYGEN_WARN_LOGFILE "${CMAKE_BINARY_DIR}/missing.log")
  set(DOXYGEN_GENERATE_TAGFILE "")
  foreach(format HTML LATEX RTF MAN XML DOCBOOK SQLITE3 PERLMOD)
    set(DOXYGEN_GENERATE_${format} NO)
  endforeach()
  set(DOXYGEN_GENERATE_AUTOGEN_DEF YES) # one small file: Doxygen complains without any format
  doxygen_add_docs(missing ${inputs} WORKING_DIRECTORY "${BIGA_DOC_ROOT}")
endfunction()
missing()
