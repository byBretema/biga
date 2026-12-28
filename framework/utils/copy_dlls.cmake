# cmake -P copy_dlls.cmake <lock file> <dir> <dll>...: a build step of each exe
# (__biga_copy_runtime_dlls, configs/sanitizers.cmake). Exes linked at once into one
# dir copy the same DLL: on Windows the second fails, "Permission denied".
math(EXPR last "${CMAKE_ARGC} - 1")
if(last LESS 5)
  message(FATAL_ERROR "copy_dlls.cmake <lock file> <dir> <dll>...")
endif()
# Where a lock can't be had (some network drives), as without it.
file(LOCK "${CMAKE_ARGV3}" GUARD PROCESS TIMEOUT 120 RESULT_VARIABLE ignored)
foreach(i RANGE 5 ${last})
  cmake_path(GET CMAKE_ARGV${i} FILENAME name)
  file(COPY_FILE "${CMAKE_ARGV${i}}" "${CMAKE_ARGV4}/${name}" ONLY_IF_DIFFERENT)
endforeach()
