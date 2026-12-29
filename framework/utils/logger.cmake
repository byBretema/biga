# Logger: biga_log_* macros, BIGA_PRE_LOG_TAG prefix.

set(BIGA_PRE_LOG_TAG "" CACHE STRING "Prefix for framework log messages")

# Functions: a macro would parse its text again (a compiler's, with \" in it).
function(__biga_log_msg level)
  if(BIGA_PRE_LOG_TAG)
    message(${level} "${BIGA_PRE_LOG_TAG} " ${ARGN})
  else()
    message(${level} ${ARGN})
  endif()
endfunction()

macro(biga_log_ln)
  message("")
endmacro()

function(biga_log_status)
  __biga_log_line(STATUS ${ARGN})
endfunction()

# What has the value it has by default: seen with --log-level=VERBOSE only.
function(__biga_log_default)
  __biga_log_line(VERBOSE ${ARGN})
endfunction()

# A line, after the title it's under (biga_log_header) when it's the first there.
function(__biga_log_line level)
  __biga_log_shown(shown ${level})
  if(NOT shown)
    return()
  endif()
  get_property(title GLOBAL PROPERTY __biga_log_title)
  if(NOT "${title}" STREQUAL "")
    message("[ ${title} ]")
    set_property(GLOBAL PROPERTY __biga_log_title "")
  endif()
  __biga_log_msg(${level} ${ARGN})
endfunction()

# Behaviour gates: <out> is ON for a project written for a biga older than
# <version> (x.y, the release that changed the behaviour), which keeps the old
# one. Off without biga_pre_project(). Read in the project's directories,
# deferred calls there too (nested biga projects: each its own).
macro(__biga_compat_before version out)
  set(${out} OFF)
  if(DEFINED __biga_compat AND __biga_compat VERSION_LESS ${version})
    set(${out} ON)
  endif()
endmacro()

# A CMake warning, whose call stack starts at the project's own call. Raised
# at the end of configure (biga's deferred calls set __biga_deferred), the stack
# would show only biga's files: a plain line instead.
function(biga_log_warning)
  if(__biga_deferred)
    __biga_log_msg(NOTICE "biga warning: " ${ARGN})
  else()
    __biga_log_msg(WARNING ${ARGN})
  endif()
endfunction()

# A warning every configure repeats on purpose (a nudge): in full on a build
# dir's first configure and when its text changes, else one line, <short>.
function(__biga_log_warning_once key short)
  string(SHA1 hash "${ARGN}")
  if(DEFINED CACHE{__biga_warned_${key}} AND "$CACHE{__biga_warned_${key}}" STREQUAL hash)
    __biga_log_msg(NOTICE "biga warning: ${short} (in full after --fresh)")
    return()
  endif()
  set(__biga_warned_${key} ${hash} CACHE INTERNAL "")
  biga_log_warning(${ARGN})
endfunction()
# Where a biga call of the caller's file is, for messages of biga's deferred
# calls (their stack no longer holds it): <file>:<line> of the first line
# starting with one of <regexes> (the call's start, biga_make_lib\\(core), else
# <file>. CMAKE_CURRENT_LIST_LINE would be the line inside biga's function.
function(__biga_call_site out)
  set(file "${CMAKE_CURRENT_LIST_FILE}")
  set(site "${file}")
  if(EXISTS "${file}")
    file(READ "${file}" text)
    foreach(regex IN LISTS ARGN)
      string(REGEX MATCH "(^|\n)[ \t]*${regex}" call "${text}")
      if(call STREQUAL "")
        continue()
      endif()
      string(FIND "${text}" "${call}" pos)
      string(SUBSTRING "${text}" 0 ${pos} before)
      string(REGEX REPLACE "[^\n]" "" newlines "${before}")
      string(LENGTH "${newlines}" line)
      if(call MATCHES "^\n")
        math(EXPR line "${line} + 2")
      else()
        set(line 1)
      endif()
      set(site "${file}:${line}")
      break()
    endforeach()
  endif()
  set(${out} "${site}" PARENT_SCOPE)
endfunction()

macro(biga_log_error)
  __biga_log_msg(SEND_ERROR ${ARGN})
endmacro()
function(biga_log_fatal)
  __biga_log_msg(FATAL_ERROR ${ARGN})
endfunction()

# A title, printed with the first line under it: none without lines. Not that of a biga
# project whose log is hidden (a dependency): the next line of this one would get it.
function(biga_log_header)
  __biga_log_shown(shown STATUS)
  if(shown)
    set_property(GLOBAL PROPERTY __biga_log_title "${ARGN}")
  endif()
endfunction()

function(__biga_log_shown out level)
  cmake_language(GET_MESSAGE_LOG_LEVEL shown)
  set(levels ERROR WARNING NOTICE STATUS VERBOSE DEBUG TRACE)
  list(FIND levels "${shown}" shown)
  list(FIND levels "${level}" needed)
  set(${out} ON PARENT_SCOPE)
  if(needed GREATER shown)
    set(${out} OFF PARENT_SCOPE)
  endif()
endfunction()

# Around project(): its checks' lines hidden. Restored as it was, unset
# included, so --log-level still decides.
macro(__biga_log_level_to level)
  if(DEFINED CMAKE_MESSAGE_LOG_LEVEL)
    set(__biga_saved_log_level "${CMAKE_MESSAGE_LOG_LEVEL}")
  else()
    set(__biga_saved_log_level "<unset>")
  endif()
  set(CMAKE_MESSAGE_LOG_LEVEL "${level}")
endmacro()

macro(__biga_log_level_restore)
  if(__biga_saved_log_level STREQUAL "<unset>")
    unset(CMAKE_MESSAGE_LOG_LEVEL)
  elseif(DEFINED __biga_saved_log_level)
    set(CMAKE_MESSAGE_LOG_LEVEL "${__biga_saved_log_level}")
  endif()
  unset(__biga_saved_log_level)
endmacro()


