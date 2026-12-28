# files: what the deps cache (dep_store.cmake) dates the last use of its packages
# and sources by, for clean_deps_cache.cmake. Included by the configure and, by
# <build>/CMakeFiles/biga_deps/used.cmake, after each link of an own target.
# To the day, so a build rarely has anything to do; and never fails: the cache may
# be read-only, or that package just deleted (the next build makes it again).
string(TIMESTAMP __biga_now "%s" UTC)
set(__biga_old "")
foreach(__biga_file IN LISTS files)
  if(EXISTS "${__biga_file}")
    file(TIMESTAMP "${__biga_file}" __biga_time "%s" UTC)
    math(EXPR __biga_age "${__biga_now} - ${__biga_time}")
    if(__biga_age GREATER 86400)
      list(APPEND __biga_old "${__biga_file}")
    endif()
  endif()
endforeach()
if(__biga_old)
  execute_process(COMMAND "${CMAKE_COMMAND}" -E touch_nocreate ${__biga_old} OUTPUT_QUIET ERROR_QUIET)
endif()
