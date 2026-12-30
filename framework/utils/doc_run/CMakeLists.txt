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
      string(APPEND notes "cmake/biga/doxygen.cmake: warning: Doxygen ${DOXYGEN_VERSION} has no ${name}, ignored\n")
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
  string(APPEND notes "cmake/biga/doxygen.cmake: warning: DOXYGEN_HAVE_DOT is on, but Graphviz (dot) isn't installed: no diagrams\n")
  set(DOXYGEN_HAVE_DOT NO)
endif()
file(WRITE "${CMAKE_BINARY_DIR}/notes.txt" "${notes}")
default(EXTRACT_ALL YES)
default(WARN_IF_UNDOCUMENTED NO)
default(QUIET YES)
default(BUILTIN_STL_SUPPORT YES)
default(JAVADOC_AUTOBRIEF YES)
default(QT_AUTOBRIEF YES)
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
  # Doxygen writes the colors of these two in its CSS, not as variables that a theme
  # sets: the ones that follow the system do, and run.cmake takes the other half out.
  string(TOUPPER "${DOXYGEN_HTML_COLORSTYLE}" DOXYGEN_HTML_COLORSTYLE)
  if(DOXYGEN_HTML_COLORSTYLE MATCHES "^(LIGHT|DARK)$")
    set(DOXYGEN_HTML_COLORSTYLE AUTO_${DOXYGEN_HTML_COLORSTYLE})
  endif()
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

# The images of the Markdown pages, by the path they have there: Doxygen only looks in IMAGE_PATH.
# Those of an <img> stay where the page says: run.cmake copies them there (images.cmake).
set(html_images "")
set(pages "")
foreach(input IN LISTS inputs)
  cmake_path(ABSOLUTE_PATH input BASE_DIRECTORY "${BIGA_DOC_ROOT}" NORMALIZE)
  if(IS_DIRECTORY "${input}")
    file(GLOB_RECURSE found "${input}/*.md" "${input}/*.markdown")
    list(APPEND pages ${found})
  elseif(input MATCHES "[.](md|markdown)$" AND EXISTS "${input}")
    list(APPEND pages "${input}")
  endif()
endforeach()
foreach(page IN LISTS pages)
  file(READ "${page}" text)
  string(REGEX REPLACE "[][;]" "|" text "${text}") # else a list
  string(REGEX MATCHALL "!\\|[^|\n]*\\|\\([^) \n]+" images "${text}")
  cmake_path(GET page PARENT_PATH from)
  foreach(image IN LISTS images)
    string(REGEX REPLACE "^!\\|[^|\n]*\\|\\(" "" image "${image}")
    cmake_path(ABSOLUTE_PATH image BASE_DIRECTORY "${from}" NORMALIZE)
    if(EXISTS "${image}" AND NOT IS_DIRECTORY "${image}")
      list(APPEND DOXYGEN_IMAGE_PATH "${image}")
    endif()
  endforeach()
  string(REGEX MATCHALL "<img [^>]*src=[\"'][^\"']+" images "${text}")
  foreach(image IN LISTS images)
    string(REGEX REPLACE "^.*src=[\"']" "" image "${image}")
    cmake_path(ABSOLUTE_PATH image BASE_DIRECTORY "${from}" NORMALIZE OUTPUT_VARIABLE file)
    if(NOT IS_ABSOLUTE "${image}" AND NOT image MATCHES "(^|/)[.][.](/|$)" AND EXISTS "${file}" AND NOT IS_DIRECTORY "${file}")
      string(APPEND html_images "image([==[${file}]==] [==[${image}]==])\n")
    endif()
  endforeach()
endforeach()
list(REMOVE_DUPLICATES DOXYGEN_IMAGE_PATH)
file(WRITE "${CMAKE_BINARY_DIR}/images.cmake" "${html_images}")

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
