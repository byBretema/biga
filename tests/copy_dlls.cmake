# cmake -D BIGA_DIR= -D WORK= -P copy_dlls.cmake: several exes copy the same DLLs into
# one dir at once (configs/sanitizers.cmake, __biga_copy_runtime_dlls).
file(REMOVE_RECURSE "${WORK}")
file(MAKE_DIRECTORY "${WORK}/bin")
string(REPEAT "0123456789abcdef" 262144 big)
file(WRITE "${WORK}/a b.dll" "${big}")
file(WRITE "${WORK}/c.dll" "c")
# One pipeline: its commands run at the same time.
set(commands "")
foreach(i RANGE 1 8)
  list(APPEND commands COMMAND "${CMAKE_COMMAND}" -P "${BIGA_DIR}/utils/copy_dlls.cmake"
    "${WORK}/dlls.lock" "${WORK}/bin" "${WORK}/a b.dll" "${WORK}/c.dll")
endforeach()
execute_process(${commands} RESULTS_VARIABLE results ERROR_VARIABLE errors)
list(REMOVE_DUPLICATES results)
if(NOT results STREQUAL "0")
  message(FATAL_ERROR "copies failed: ${results}\n${errors}")
endif()
foreach(name "a b.dll" c.dll)
  file(SHA1 "${WORK}/${name}" from)
  file(SHA1 "${WORK}/bin/${name}" to)
  if(NOT from STREQUAL to)
    message(FATAL_ERROR "${name}: not the same in bin/")
  endif()
endforeach()
# A DLL that isn't there stops the build.
execute_process(COMMAND "${CMAKE_COMMAND}" -P "${BIGA_DIR}/utils/copy_dlls.cmake" "${WORK}/dlls.lock" "${WORK}/bin" "${WORK}/no.dll"
  RESULT_VARIABLE result ERROR_QUIET)
if(result EQUAL 0)
  message(FATAL_ERROR "a missing DLL passed")
endif()
message(STATUS "DLLs copied by several exes at once: checked")
