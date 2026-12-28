# Sanitizers: BIGA_ENABLE_ASAN, BIGA_ENABLE_UBSAN, BIGA_ENABLE_TSAN, BIGA_ENABLE_MSAN,
# BIGA_ENABLE_LSAN. Only own targets are instrumented: deps, and so races or
# uninitialized memory inside them, are not (MSan reports false positives
# for whatever uninstrumented code initializes).

# Stops, with the sanitizers of this build dir as its last good configure had them
# (none: their defaults). Else the ones just refused stay in the cache and every
# later configure fails too.
function(__biga_san_refuse)
  set(was "$CACHE{__biga_san_good}")
  set(on "")
  foreach(name ASAN UBSAN TSAN MSAN LSAN)
    if(was MATCHES "(^|;)${name}=([^;]*)")
      set_property(CACHE BIGA_ENABLE_${name} PROPERTY VALUE "${CMAKE_MATCH_2}")
      if(CMAKE_MATCH_2)
        list(APPEND on ${name})
      endif()
    else()
      unset(BIGA_ENABLE_${name} CACHE)
    endif()
  endforeach()
  string(JOIN ", " on ${on})
  string(TOLOWER "${on}" on)
  if(on STREQUAL "")
    set(on none)
  endif()
  string(CONCAT text ${ARGN})
  biga_log_fatal("${text}. Not changed: this build dir's sanitizers are the ones it had (${on})")
endfunction()

set(__biga_san_flags "")
foreach(__san ASAN=address UBSAN=undefined TSAN=thread MSAN=memory LSAN=leak)
  string(REPLACE "=" ";" __san "${__san}")
  list(GET __san 0 __san_option)
  list(GET __san 1 __san_flag)
  if(BIGA_ENABLE_${__san_option})
    list(APPEND __biga_san_flags ${__san_flag})
  endif()
endforeach()
list(JOIN __biga_san_flags "," __biga_san_flags)

if(BIGA_ENABLE_TSAN AND (BIGA_ENABLE_ASAN OR BIGA_ENABLE_MSAN OR BIGA_ENABLE_LSAN))
  __biga_san_refuse("BIGA_ENABLE_TSAN: TSan can't be combined with ASan, MSan or LSan")
endif()
if(BIGA_ENABLE_MSAN AND (BIGA_ENABLE_ASAN OR BIGA_ENABLE_LSAN))
  __biga_san_refuse("BIGA_ENABLE_MSAN: MSan can't be combined with ASan or LSan")
endif()

# CMake links clang-cl with the linker, not the driver, so the runtime the
# driver would add for <flags> is missing: taken from the driver's dry run
# (names vary by LLVM version). Also coverage.cmake's.
function(__biga_clang_cl_runtime out)
  execute_process(COMMAND "${CMAKE_CXX_COMPILER}" /clang:-print-runtime-dir
    OUTPUT_VARIABLE rt_dir OUTPUT_STRIP_TRAILING_WHITESPACE)
  file(TO_CMAKE_PATH "${rt_dir}" rt_dir)
  # It names the per-target dir (lib/<triple>) even where the runtime is
  # in lib/windows (LLVM's Windows installer).
  if(NOT IS_DIRECTORY "${rt_dir}")
    cmake_path(GET rt_dir PARENT_PATH rt_dir)
    cmake_path(APPEND rt_dir windows)
  endif()
  if(NOT IS_DIRECTORY "${rt_dir}")
    biga_log_fatal("clang-cl ${CMAKE_CXX_COMPILER_VERSION} has no runtime dir (${rt_dir}) for ${ARGN}: "
      "install LLVM's compiler-rt")
  endif()
  set(crt /MD)
  if(CMAKE_MSVC_RUNTIME_LIBRARY AND NOT CMAKE_MSVC_RUNTIME_LIBRARY MATCHES "DLL")
    set(crt /MT)
  endif()
  set(obj "${CMAKE_BINARY_DIR}/CMakeFiles/__biga_rt.obj")
  file(TOUCH "${obj}")
  execute_process(COMMAND "${CMAKE_CXX_COMPILER}" ${crt} ${ARGN} "-###" "${obj}"
    OUTPUT_VARIABLE dry_run ERROR_VARIABLE dry_run)
  string(REGEX MATCHALL "\"[^\"]*(clang_rt|__asan|__llvm_profile)[^\"]*\"" args "${dry_run}")
  string(REPLACE "\"" "" args "${args}")
  string(REPLACE "\\\\" "/" args "${args}")
  # UBSan's objects name their runtime libs without a path.
  set(${out} "/LIBPATH:${rt_dir}" ${args} PARENT_SCOPE)
  set(__clang_cl_rt_dir "${rt_dir}" PARENT_SCOPE)
endfunction()

set(__biga_san_clang_cl OFF)
if(MSVC AND CMAKE_CXX_COMPILER_ID STREQUAL "Clang")
  set(__biga_san_clang_cl ON)
endif()

if(MSVC)
  if(BIGA_ENABLE_TSAN OR BIGA_ENABLE_MSAN OR BIGA_ENABLE_LSAN)
    __biga_san_refuse("MSVC and clang-cl only have ASan and UBSan (UBSan: clang-cl only)")
  endif()
  if(BIGA_ENABLE_UBSAN AND NOT __biga_san_clang_cl)
    __biga_san_refuse("BIGA_ENABLE_UBSAN: MSVC has no UBSan (clang-cl has)")
  endif()
  # /fsanitize=address rejects CMake's Debug /RTC*. Deps keep theirs (no ASan).
  if(BIGA_ENABLE_ASAN)
    foreach(lang C CXX)
      string(REGEX REPLACE "/RTC[1csu]*" "" CMAKE_${lang}_FLAGS_DEBUG "${CMAKE_${lang}_FLAGS_DEBUG}")
    endforeach()
  endif()

  # cl needs no link flag (link.exe infers the runtime).
  set(__biga_san_link_options "")
  if(__biga_san_clang_cl AND __biga_san_flags)
    __biga_clang_cl_runtime(__biga_san_link_options -fsanitize=${__biga_san_flags})
  endif()

  # Running ASan exes needs the runtime DLL, which isn't on PATH for clang-cl
  # (and for cl only in developer prompts): copied next to each exe.
  if(BIGA_ENABLE_ASAN)
    string(REPLACE "x64" "x86_64" __san_arch "${CMAKE_CXX_COMPILER_ARCHITECTURE_ID}")
    string(REPLACE "ARM64" "aarch64" __san_arch "${__san_arch}")
    string(REPLACE "X86" "i386" __san_arch "${__san_arch}")
    cmake_path(GET CMAKE_CXX_COMPILER PARENT_PATH __san_cxx_dir)
    find_file(__biga_san_asan_dll NAMES clang_rt.asan_dynamic-${__san_arch}.dll clang_rt.asan_dynamic.dll
      PATHS "${__san_cxx_dir}" "${__clang_cl_rt_dir}" NO_DEFAULT_PATH NO_CACHE)
  endif()
elseif(BIGA_ENABLE_MSAN AND NOT CMAKE_CXX_COMPILER_ID STREQUAL "Clang")
  __biga_san_refuse("BIGA_ENABLE_MSAN: MSan needs Clang (CC=clang CXX=clang++), not ${CMAKE_CXX_COMPILER_ID}")
elseif(__biga_san_flags)
  # Not every toolchain ships the runtimes (MinGW GCC, for one; TSan, MSan
  # and LSan only exist on some platforms).
  include(CheckCXXSourceCompiles)
  string(MAKE_C_IDENTIFIER "__biga_sanitize_${__biga_san_flags}" __san_ok)
  set(CMAKE_REQUIRED_FLAGS "-fsanitize=${__biga_san_flags}")
  set(CMAKE_REQUIRED_QUIET ON)
  check_cxx_source_compiles("int main() { return 0; }" ${__san_ok})
  unset(CMAKE_REQUIRED_FLAGS)
  unset(CMAKE_REQUIRED_QUIET)
  if(NOT ${__san_ok})
    __biga_san_refuse("${CMAKE_CXX_COMPILER_ID} ${CMAKE_CXX_COMPILER_VERSION} can't build with -fsanitize=${__biga_san_flags}: "
      "this toolchain has no runtime for it on this platform (BIGA_ENABLE_*SAN)")
  endif()
endif()

set(__biga_san_was "")
foreach(__san ASAN UBSAN TSAN MSAN LSAN)
  list(APPEND __biga_san_was "${__san}=${BIGA_ENABLE_${__san}}")
endforeach()
set(__biga_san_good "${__biga_san_was}" CACHE INTERNAL "")
unset(__biga_san_was)

function(__biga_setup_sanitizers project_name)

  if(NOT __biga_san_flags)
    return()
  endif()

  # Libs: their objects need the runtime, so whatever links them (a plain
  # parent's exe, an installed lib's consumer) links it too.
  get_target_property(type ${project_name} TYPE)
  set(scope PUBLIC)
  if(type STREQUAL "EXECUTABLE")
    set(scope PRIVATE)
  endif()

  if(MSVC)
    if(BIGA_ENABLE_ASAN)
      # ASan doesn't support incremental linking (CMake's Debug default).
      # Its reports need symbols, and cl warns without them (C5072): debug
      # info in every config, embedded (/Z7: ccache and parallel builds).
      target_link_options(${project_name} PRIVATE /INCREMENTAL:NO /DEBUG)
      if(NOT CMAKE_MSVC_DEBUG_INFORMATION_FORMAT OR __biga_msvc_debug_format)
        set_target_properties(${project_name} PROPERTIES MSVC_DEBUG_INFORMATION_FORMAT Embedded)
      endif()
      # The STL's container annotations stay on: deps, built without ASan,
      # get them too (__biga_quiet_dep), as does whatever links a lib (a plain
      # parent, an installed lib's consumer), so every object matches.
      if(NOT type STREQUAL "EXECUTABLE")
        target_compile_definitions(${project_name} INTERFACE _ANNOTATE_STRING _ANNOTATE_VECTOR _ANNOTATE_OPTIONAL)
      endif()
      if(type STREQUAL "EXECUTABLE" AND __biga_san_asan_dll)
        add_custom_command(TARGET ${project_name} POST_BUILD
          COMMAND ${CMAKE_COMMAND} -P "${CMAKE_CURRENT_FUNCTION_LIST_DIR}/../utils/copy_dlls.cmake"
            "${CMAKE_BINARY_DIR}/CMakeFiles/biga_dlls.lock" "$<TARGET_FILE_DIR:${project_name}>" "${__biga_san_asan_dll}" VERBATIM)
      endif()
    endif()
    if(NOT __biga_san_clang_cl)
      # link.exe ignores the flag (LNK4044); the compiler pulls in the runtime.
      target_compile_options(${project_name} PRIVATE /fsanitize=${__biga_san_flags})
      return()
    endif()
    # clang-cl rejects /fsanitize=undefined.
    target_compile_options(${project_name} PRIVATE -fsanitize=${__biga_san_flags})
    target_link_options(${project_name} ${scope} ${__biga_san_link_options})
  else()
    target_compile_options(${project_name} PRIVATE -fsanitize=${__biga_san_flags} -fno-omit-frame-pointer)
    target_link_options(${project_name} ${scope} -fsanitize=${__biga_san_flags})
  endif()

  # Otherwise UBSan only prints, and tests pass.
  if(BIGA_ENABLE_UBSAN)
    target_compile_options(${project_name} PRIVATE -fno-sanitize-recover=undefined)
  endif()

endfunction()
