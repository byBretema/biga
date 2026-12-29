# Test coverage (BIGA_ENABLE_COVERAGE) of own targets, with each compiler's
# best tool: Clang's source-based llvm-cov (also AppleClang, clang-cl), GCC's
# gcov data through gcovr, MSVC's PDBs through OpenCppCoverage. The
# `coverage` target (top level, with biga_setup_testing()) runs ctest and reports
# on biga_make_exe / biga_make_lib dirs: utils/coverage_report.cmake.

include_guard(DIRECTORY)

set(__biga_cov_backend "")
set(__biga_cov_tools "")
set(__biga_cov_compile "")
set(__biga_cov_link "")

if(BIGA_ENABLE_COVERAGE)
  # A tool from the compiler's own toolchain first: versions must match
  # (profile data and gcov formats change between releases).
  file(REAL_PATH "${CMAKE_CXX_COMPILER}" __cov_real)
  cmake_path(GET __cov_real PARENT_PATH __cov_real_dir)
  cmake_path(GET CMAKE_CXX_COMPILER PARENT_PATH __cov_dir)
  string(REGEX MATCH "^[0-9]+" __cov_major "${CMAKE_CXX_COMPILER_VERSION}")

  if(CMAKE_CXX_COMPILER_ID MATCHES "Clang")
    set(__biga_cov_backend llvm)
    foreach(__cov_tool llvm-profdata llvm-cov)
      unset(__cov_path)
      if(CMAKE_CXX_COMPILER_ID STREQUAL "AppleClang")
        execute_process(COMMAND xcrun -f ${__cov_tool} OUTPUT_VARIABLE __cov_path
          OUTPUT_STRIP_TRAILING_WHITESPACE ERROR_QUIET)
      else()
        find_program(__cov_path NAMES ${__cov_tool}-${__cov_major} ${__cov_tool}
          HINTS "${__cov_dir}" "${__cov_real_dir}" NO_CACHE)
      endif()
      if(NOT __cov_path)
        biga_log_fatal("BIGA_ENABLE_COVERAGE: ${__cov_tool} not found (LLVM's tools, same version as Clang ${CMAKE_CXX_COMPILER_VERSION})")
      endif()
      list(APPEND __biga_cov_tools "${__cov_path}")
    endforeach()
    set(__biga_cov_compile -fprofile-instr-generate -fcoverage-mapping)
    if(MSVC)
      __biga_clang_cl_runtime(__biga_cov_link -fprofile-instr-generate)
    else()
      set(__biga_cov_link -fprofile-instr-generate)
    endif()
  elseif(CMAKE_CXX_COMPILER_ID STREQUAL "GNU")
    set(__biga_cov_backend gcovr)
    find_program(__cov_gcovr gcovr NO_CACHE)
    find_program(__cov_gcov NAMES gcov-${__cov_major} gcov HINTS "${__cov_dir}" "${__cov_real_dir}" NO_CACHE)
    if(NOT __cov_gcovr OR NOT __cov_gcov)
      biga_log_fatal("BIGA_ENABLE_COVERAGE: GCC needs gcovr (pip install gcovr) and its gcov")
    endif()
    set(__biga_cov_tools "${__cov_gcovr}" "${__cov_gcov}")
    set(__biga_cov_compile --coverage)
    set(__biga_cov_link --coverage)
  elseif(MSVC)
    set(__biga_cov_backend opencppcoverage)
    find_program(__cov_occ OpenCppCoverage HINTS "$ENV{ProgramFiles}/OpenCppCoverage" NO_CACHE)
    if(NOT __cov_occ)
      biga_log_fatal("BIGA_ENABLE_COVERAGE: MSVC needs OpenCppCoverage (choco install opencppcoverage)")
    endif()
    set(__biga_cov_tools "${__cov_occ}")
  else()
    biga_log_fatal("BIGA_ENABLE_COVERAGE: no coverage tool for ${CMAKE_CXX_COMPILER_ID}")
  endif()
  # Clang's packages often leave its runtime out: the linker's error, much later, doesn't say so.
  if(__biga_cov_link AND NOT MSVC)
    include(CheckCXXSourceCompiles)
    string(JOIN " " CMAKE_REQUIRED_FLAGS ${__biga_cov_link})
    set(CMAKE_REQUIRED_QUIET ON)
    string(MAKE_C_IDENTIFIER "__biga_coverage_links_${__biga_cov_link}" __cov_links)
    unset(${__cov_links} CACHE) # installed since
    check_cxx_source_compiles("int main() { return 0; }" ${__cov_links})
    unset(CMAKE_REQUIRED_FLAGS)
    unset(CMAKE_REQUIRED_QUIET)
    if(NOT ${__cov_links})
      set(__cov_hint "")
      if(__biga_cov_backend STREQUAL "llvm")
        set(__cov_hint ": is its runtime installed (libclang_rt.profile, in LLVM's compiler-rt, or libclang-rt-${__cov_major}-dev in Debian and Ubuntu)?")
      endif()
      biga_log_fatal("BIGA_ENABLE_COVERAGE: ${CMAKE_CXX_COMPILER_ID} ${CMAKE_CXX_COMPILER_VERSION} can't link a program with coverage${__cov_hint}")
    endif()
  endif()
  list(GET __biga_cov_tools -1 __cov_tool)
  biga_log_status("Coverage         -> on (${__biga_cov_backend}: ${__cov_tool})")
endif()


function(__biga_setup_coverage project_name)

  if(NOT BIGA_ENABLE_COVERAGE)
    return()
  endif()

  # Libs: their objects need the profile runtime, as with sanitizers.
  get_target_property(type ${project_name} TYPE)
  set(scope PUBLIC)
  if(type STREQUAL "EXECUTABLE")
    set(scope PRIVATE)
  endif()
  target_compile_options(${project_name} PRIVATE ${__biga_cov_compile})
  target_link_options(${project_name} ${scope} ${__biga_cov_link})
  # OpenCppCoverage reads PDBs: in every config, embedded (/Z7: ccache).
  if(__biga_cov_backend STREQUAL "opencppcoverage")
    target_link_options(${project_name} PRIVATE /DEBUG)
    if(NOT CMAKE_MSVC_DEBUG_INFORMATION_FORMAT OR __biga_msvc_debug_format)
      set_target_properties(${project_name} PROPERTIES MSVC_DEBUG_INFORMATION_FORMAT Embedded)
    endif()
  endif()
  set_property(GLOBAL APPEND PROPERTY __biga_coverage_targets ${project_name})

endfunction()


# Reported: biga_make_exe / biga_make_lib targets' dirs, so tests count as runners.
function(__biga_coverage_reported target)
  if(BIGA_ENABLE_COVERAGE)
    set_property(GLOBAL APPEND PROPERTY __biga_coverage_reported ${target})
  endif()
endfunction()


# Deferred to the end of the top-level dir: every target exists by then.
function(__biga_coverage_target)
  set(__biga_deferred ON)

  get_property(targets GLOBAL PROPERTY __biga_coverage_targets)
  get_property(reported GLOBAL PROPERTY __biga_coverage_reported)
  set(dirs "")
  foreach(target IN LISTS reported)
    get_target_property(excluded ${target} EXCLUDE_FROM_ALL)
    if(NOT excluded)
      get_target_property(dir ${target} SOURCE_DIR)
      list(APPEND dirs "${dir}")
    endif()
  endforeach()
  set(built "")
  set(objects "")
  foreach(target IN LISTS targets)
    get_target_property(excluded ${target} EXCLUDE_FROM_ALL)
    if(excluded)
      continue()
    endif()
    list(APPEND built ${target})
    # llvm-cov reads the coverage mapping from the linked binaries.
    get_target_property(type ${target} TYPE)
    if(type MATCHES "^(EXECUTABLE|SHARED_LIBRARY|MODULE_LIBRARY)$")
      list(APPEND objects "$<TARGET_FILE:${target}>")
    endif()
  endforeach()

  set(out "${CMAKE_BINARY_DIR}/coverage")
  list(JOIN objects "\n" objects)
  file(GENERATE OUTPUT "${out}/objects-$<CONFIG>.txt" CONTENT "${objects}\n")

  add_custom_target(coverage
    COMMAND "${CMAKE_COMMAND}" -D BACKEND=${__biga_cov_backend} "-D TOOLS=${__biga_cov_tools}" "-D DIRS=${dirs}"
      "-D BUILD=${CMAKE_BINARY_DIR}" -D CONFIG=$<CONFIG> "-D OUT=${out}"
      -P "${__biga_base_dir}/utils/coverage_report.cmake"
    USES_TERMINAL VERBATIM)
  if(built)
    add_dependencies(coverage ${built})
  endif()

endfunction()
