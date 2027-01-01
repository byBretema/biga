# Hardening of own targets (BIGA_ENABLE_HARDENING): checks that abort on a
# memory bug (buffer overflow, smashed stack) instead of running on corrupted
# memory. The standard library's bounds checks (BIGA_ENABLE_STL_ASSERTIONS) are
# on in Debug only unless asked: they abort on latent bugs that seemed to work.
# MSVC needs nothing here: /GS, /DYNAMICBASE and /NXCOMPAT are its defaults.

set(__biga_hardening_compile "")
set(__biga_hardening_link "")
if(BIGA_ENABLE_HARDENING AND NOT MSVC)
  include(CheckCXXCompilerFlag)
  include(CheckLinkerFlag)
  set(CMAKE_REQUIRED_QUIET ON)
  # Probed: they depend on the compiler version and the target arch
  # (-fcf-protection x86 only, -mbranch-protection AArch64 only). -Werror:
  # Clang only warns about one it ignores (AppleClang arm64:
  # -fstack-clash-protection), which CMake's C++ probe takes as supported.
  # First all of x86's at once, with the two checks below: a pass answers each
  # (its cache entry), six checks in the time of one. Any warning or error:
  # each on its own.
  if(NOT DEFINED __biga_link_relro_now AND NOT __biga_san_flags AND NOT WIN32)
    include(CheckCXXSourceCompiles)
    block()
      set(CMAKE_REQUIRED_FLAGS "-Werror -fstack-protector-strong -fstack-clash-protection -fcf-protection=full")
      string(APPEND CMAKE_REQUIRED_FLAGS " -O2 -U_FORTIFY_SOURCE -D_FORTIFY_SOURCE=3")
      set(CMAKE_REQUIRED_LINK_OPTIONS "LINKER:-z,relro,-z,now")
      check_cxx_source_compiles("#include <cstdio>\nint main() { std::puts(\"\"); }" __biga_hardening_all
        FAIL_REGEX "[Ww]arning|[Ii]gnor|[Uu]nsupported|[Uu]nknown|[Uu]nrecogni")
      if(__biga_hardening_all)
        foreach(ok __biga_cxx_werror_fstack_protector_strong __biga_cxx_werror_fstack_clash_protection
            __biga_cxx_werror_fcf_protection_full __biga_link_relro_now __biga_fortify_3)
          set(${ok} 1 CACHE INTERNAL "Test ${ok}")
        endforeach()
        # AArch64's: never next to -fcf-protection.
        set(ok __biga_cxx_werror_mbranch_protection_standard)
        set(${ok} "" CACHE INTERNAL "Test ${ok}")
      endif()
      unset(__biga_hardening_all CACHE)
    endblock()
  endif()
  set(CMAKE_REQUIRED_FLAGS -Werror)
  foreach(__flag -fstack-protector-strong -fstack-clash-protection -fcf-protection=full -mbranch-protection=standard)
    string(MAKE_C_IDENTIFIER "__biga_cxx_werror${__flag}" __ok)
    check_cxx_compiler_flag(${__flag} ${__ok})
    if(${__ok})
      list(APPEND __biga_hardening_compile ${__flag})
    endif()
  endforeach()
  unset(CMAKE_REQUIRED_FLAGS)
  # Relocations read-only after startup (ELF only).
  check_linker_flag(CXX "LINKER:-z,relro,-z,now" __biga_link_relro_now)
  if(__biga_link_relro_now)
    list(APPEND __biga_hardening_link "LINKER:-z,relro" "LINKER:-z,now")
  endif()
  unset(CMAKE_REQUIRED_QUIET)

  # Sanitizers replace these checks (ASan intercepts the same calls; MSan
  # reports the fortified ones). Needs optimization; -U: some toolchains
  # predefine it (Ubuntu, Arch), and a redefinition warns. MinGW's needs
  # libssp linked by hand. Level 3 where the C library takes it without a
  # warning (glibc 2.34+ warns with GCC < 12, Ubuntu 22.04's), else 2.
  if(NOT __biga_san_flags AND NOT WIN32)
    include(CheckCXXSourceCompiles)
    set(CMAKE_REQUIRED_QUIET ON)
    set(CMAKE_REQUIRED_FLAGS "-O2 -Werror -U_FORTIFY_SOURCE -D_FORTIFY_SOURCE=3")
    check_cxx_source_compiles("#include <cstdio>\nint main() { std::puts(\"\"); }" __biga_fortify_3)
    unset(CMAKE_REQUIRED_FLAGS)
    unset(CMAKE_REQUIRED_QUIET)
    set(__fortify 2)
    if(__biga_fortify_3)
      set(__fortify 3)
    endif()
    list(APPEND __biga_hardening_compile $<$<NOT:$<CONFIG:Debug>>:-U_FORTIFY_SOURCE;-D_FORTIFY_SOURCE=${__fortify}>)
  endif()
endif()

set(__biga_stl_assertions _GLIBCXX_ASSERTIONS _LIBCPP_HARDENING_MODE=_LIBCPP_HARDENING_MODE_FAST)

# Each of `ARGN` is <biga's flag>=><the project's>, two regexes of one family.
# Sets `out` to `flags` less the families that `flags_own` has; those, and the
# ones in `options_own`, are said, once per project.
function(__biga_yield_flags out flags flags_own options_own)
  foreach(family IN LISTS ARGN)
    string(REGEX MATCH "^(.*)=>(.*)$" family "${family}")
    set(mine "${CMAKE_MATCH_1}")
    set(theirs "${CMAKE_MATCH_2}")
    set(kept "${flags}")
    list(FILTER kept EXCLUDE REGEX "${mine}")
    if(kept STREQUAL flags)
      continue() # biga has none for this compiler
    endif()
    if(flags_own MATCHES "${theirs}")
      set(flags "${kept}")
    elseif(NOT options_own MATCHES "${theirs}")
      continue()
    endif()
    set(found "${CMAKE_MATCH_0}")
    get_property(said GLOBAL PROPERTY __biga_hardening_own_${PROJECT_NAME})
    if(NOT found IN_LIST said)
      set_property(GLOBAL APPEND PROPERTY __biga_hardening_own_${PROJECT_NAME} "${found}")
      biga_log_status("Hardening -> the project's ${found}, over biga's")
    endif()
  endforeach()
  set(${out} "${flags}" PARENT_SCOPE)
endfunction()


# What the project sets wins, as its launcher and linker do: a compiler takes the
# last flag of a family, so biga's go before the project's options. Those in
# CMAKE_<LANG>_FLAGS and the definitions come before any option: biga's is left out.
function(__biga_setup_hardening project_name)

  if(NOT BIGA_ENABLE_HARDENING)
    return()
  endif()

  string(TOUPPER "${CMAKE_BUILD_TYPE}" config)
  get_target_property(options ${project_name} COMPILE_OPTIONS)
  get_target_property(definitions ${project_name} COMPILE_DEFINITIONS)
  # add_compile_definitions()'s: not copied to the target, as its options are.
  get_directory_property(dir_definitions COMPILE_DEFINITIONS)
  get_target_property(link_options ${project_name} LINK_OPTIONS)
  set(own "${CMAKE_C_FLAGS} ${CMAKE_CXX_FLAGS} ${CMAKE_C_FLAGS_${config}} ${CMAKE_CXX_FLAGS_${config}} ${definitions} ${dir_definitions}")
  set(own_link "${CMAKE_EXE_LINKER_FLAGS} ${CMAKE_SHARED_LINKER_FLAGS} ${CMAKE_MODULE_LINKER_FLAGS}")
  __biga_yield_flags(compile "${__biga_hardening_compile}" "${own}" "${options}"
    "stack-protector=>-f(no-)?stack-protector(-[a-z]+)*"
    "stack-clash=>-f(no-)?stack-clash-protection"
    "cf-protection=>-fcf-protection(=[a-z]+)?"
    "branch-protection=>-mbranch-protection=[a-z+-]+")
  # Also by name in an option: a second -D of another value is a warning.
  __biga_yield_flags(compile "${compile}" "${own} ${options}" ""
    "FORTIFY_SOURCE=>_FORTIFY_SOURCE(=[0-9])?")
  __biga_yield_flags(assertions "${__biga_stl_assertions}" "${own} ${options}" ""
    "GLIBCXX=>_GLIBCXX_ASSERTIONS" "LIBCPP=>_LIBCPP_HARDENING_MODE(=[A-Z_]+)?")
  __biga_yield_flags(link "${__biga_hardening_link}" "${own_link}" "${link_options}"
    "relro=>-z,? ?norelro" "now=>-z,? ?lazy")
  target_compile_options(${project_name} BEFORE PRIVATE ${compile})
  target_link_options(${project_name} BEFORE PRIVATE ${link})
  # Xcode 16+ defines libc++'s mode by itself in Debug, and two are an error
  # with -Werror: options go after its own, and undefine it first.
  if(CMAKE_GENERATOR STREQUAL "Xcode")
    set(options -U_LIBCPP_HARDENING_MODE)
    foreach(definition IN LISTS assertions)
      list(APPEND options "-D${definition}")
    endforeach()
    set(only "$<COMPILE_LANGUAGE:C,CXX,OBJC,OBJCXX>") # not Swift or assembly
    if(NOT BIGA_ENABLE_STL_ASSERTIONS)
      set(only "$<AND:${only},$<CONFIG:Debug>>")
    endif()
    set(options "$<${only}:${options}>")
    target_compile_options(${project_name} PRIVATE "${options}")
  elseif(BIGA_ENABLE_STL_ASSERTIONS)
    target_compile_definitions(${project_name} PRIVATE ${assertions})
  else()
    target_compile_definitions(${project_name} PRIVATE $<$<CONFIG:Debug>:${assertions}>)
  endif()

endfunction()
