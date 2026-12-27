# files: what the deps cache (dep_store.cmake) dates the last use of its packages
# and sources by, for clean_registry.cmake. Included by the configure and, by
# <build>/CMakeFiles/px_deps/used.cmake, after each link of an own target.
# To the day, so a build rarely has anything to do; and never fails: the cache may
# be read-only, or that package just deleted (the next build makes it again).
string(TIMESTAMP __px_now "%s" UTC)
set(__px_old "")
foreach(__px_file IN LISTS files)
  if(EXISTS "${__px_file}")
    file(TIMESTAMP "${__px_file}" __px_time "%s" UTC)
    math(EXPR __px_age "${__px_now} - ${__px_time}")
    if(__px_age GREATER 86400)
      list(APPEND __px_old "${__px_file}")
    endif()
  endif()
endforeach()
if(__px_old)
  execute_process(COMMAND "${CMAKE_COMMAND}" -E touch_nocreate ${__px_old} OUTPUT_QUIET ERROR_QUIET)
endif()
