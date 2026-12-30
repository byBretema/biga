# User options.

# A project's plain set() of one before biga_post_project() is its default: it
# seeds the cache on a build dir's first configure, then goes, so -D and biga's
# flags (which write the cache) win. Left in place it would hide them: a
# normal variable shadows the cache entry of its name. A later change of the
# default (the project's, or biga's own) reaches a build dir still holding the
# old one; a value set by -D or a flag stays, warned once.
#
# A nested biga project (a parent biga project configured first) shares the
# parent's cache: its options are the tree's. Its own default neither seeds
# nor moves them (each would undo the other every configure); one that
# differs is logged.
macro(__biga_option name type default doc)
  set(__biga_default "${default}")
  if(__biga_nested_options AND DEFINED CACHE{${name}})
    if(DEFINED ${name} AND NOT "${${name}}" STREQUAL "$CACHE{${name}}")
      list(APPEND __biga_nested_differ "${name} ${${name}}")
    endif()
    unset(${name})
  elseif(DEFINED CACHE{${name}})
    # A probe in the cache: a normal variable still reads its own (CMP0126).
    set(__biga_cached "$CACHE{${name}}")
    set(${name} __biga_probe CACHE ${type} "${doc}" FORCE)
    # A PATH entry given untyped (-D BIGA_DEPS_DIR=...) makes the probe absolute.
    if(NOT "${${name}}" MATCHES "(^|/)__biga_probe$")
      set(__biga_default "${${name}}")
    endif()
    set(${name} "${__biga_cached}" CACHE ${type} "${doc}" FORCE)
    __biga_follow_default(${name} ${type} "${doc}")
  elseif(DEFINED ${name})
    set(__biga_default "${${name}}")
  endif()
  if(NOT (__biga_nested_options AND DEFINED CACHE{${name}}))
    set(__biga_default_${name} "${__biga_default}" CACHE INTERNAL "")
    unset(${name})
    set(${name} "${__biga_default}" CACHE ${type} "${doc}")
  endif()
  set_property(GLOBAL APPEND PROPERTY __biga_options ${name})
  set_property(GLOBAL PROPERTY __biga_builtin_${name} "${default}")
endmacro()

# The options that aren't biga's defaults, kept in the build dir, and have no line of
# their own in the log: any new one, until it has.
function(__biga_log_options)
  set(own_line BIGA_USE_CLANG_TIDY BIGA_USE_PCH BIGA_ENABLE_ASAN BIGA_ENABLE_UBSAN BIGA_ENABLE_TSAN BIGA_ENABLE_MSAN
    BIGA_ENABLE_LSAN BIGA_ENABLE_COVERAGE BIGA_ENABLE_HARDENING BIGA_ENABLE_STL_ASSERTIONS BIGA_WARNINGS_AS_ERRORS
    BIGA_WARNINGS BIGA_LINKER BIGA_COMPILER_CACHE BIGA_DEPS_BUILD_TYPE BIGA_DEPS_WARNINGS BIGA_DEPS_OFFLINE)
  get_property(names GLOBAL PROPERTY __biga_options)
  list(REMOVE_DUPLICATES names)
  list(REMOVE_ITEM names ${own_line})
  set(set "")
  foreach(name IN LISTS names)
    get_property(default GLOBAL PROPERTY __biga_builtin_${name})
    set(value "$CACHE{${name}}")
    if(name STREQUAL "BIGA_DEPS_DIR")
      set(default "${CMAKE_SOURCE_DIR}/.deps")
    endif()
    get_property(type CACHE ${name} PROPERTY TYPE)
    if(type STREQUAL "BOOL") # ON, 1, yes...
      if(value)
        set(value ON)
      else()
        set(value OFF)
      endif()
    endif()
    if(value STREQUAL default)
      continue()
    elseif(name STREQUAL "BIGA_DEPS_MIRROR") # may have a password
      list(APPEND set ${name})
    else()
      list(APPEND set "${name}=${value}")
    endif()
  endforeach()
  if(set)
    list(JOIN set ", " set)
    biga_log_status("Options          -> ${set}")
  endif()
endfunction()

# Build dirs made before biga tracked defaults have no __biga_default_<name>:
# their values stay. A value still on the old default follows the new one, a
# value set by -D or a biga flag stays: both listed in one warning
# (__biga_report_option_changes).
macro(__biga_follow_default name type doc)
  set(__biga_last "$CACHE{__biga_default_${name}}")
  if(DEFINED CACHE{__biga_default_${name}} AND NOT __biga_default STREQUAL __biga_last
      AND NOT __biga_cached STREQUAL __biga_default)
    if(__biga_cached STREQUAL __biga_last)
      set(${name} "${__biga_default}" CACHE ${type} "${doc}" FORCE)
      set_property(GLOBAL APPEND PROPERTY __biga_option_changes
        "${name} -> '${__biga_default}' (its default changed from '${__biga_last}': followed)")
    else()
      set_property(GLOBAL APPEND PROPERTY __biga_option_changes
        "${name} -> '${__biga_cached}' (yours, kept: its default is now '${__biga_default}': -D ${name}=${__biga_default} follows it)")
    endif()
  endif()
endmacro()

# One warning for every option whose default changed since this build dir's
# last configure: a biga upgrade (named) or the project's set() before
# biga_post_project(). Once: the next configure finds the new defaults.
function(__biga_report_option_changes)
  set(last "$CACHE{__biga_configured_version}")
  set(__biga_configured_version ${BIGA_VERSION} CACHE INTERNAL "")
  get_property(changes GLOBAL PROPERTY __biga_option_changes)
  set_property(GLOBAL PROPERTY __biga_option_changes "")
  if(NOT changes)
    return()
  endif()
  if(last AND NOT last STREQUAL BIGA_VERSION)
    set(text "biga ${last} -> ${BIGA_VERSION}, option defaults changed for this build dir:")
  else()
    set(text "Option defaults changed for this build dir (biga's, or the project's set() before biga_post_project()):")
  endif()
  foreach(change IN LISTS changes)
    string(APPEND text "\n  ${change}")
  endforeach()
  biga_log_warning("${text}")
endfunction()

# End of configure: a set() after biga_post_project() came too late. Most
# options are read during it; BIGA_WARNINGS* per target, so the set() would
# win over -D and biga's flags for the targets made after it.
function(__biga_late_options)
  set(__biga_deferred ON)
  get_property(names GLOBAL PROPERTY __biga_options)
  list(REMOVE_DUPLICATES names)
  set(late "")
  foreach(name IN LISTS names)
    if(DEFINED ${name} AND NOT "${${name}}" STREQUAL "$CACHE{${name}}")
      list(APPEND late ${name})
    endif()
  endforeach()
  if(late)
    list(JOIN late ", " late)
    biga_log_warning("${CMAKE_CURRENT_SOURCE_DIR}/CMakeLists.txt sets ${late} after biga_post_project(): "
      "set it before, as the project's default (-D and biga's flags then win)")
  endif()
endfunction()
cmake_language(DEFER CALL __biga_late_options)

get_property(__biga_nested_options GLOBAL PROPERTY __biga_projects)
set(__biga_nested_differ "")

__biga_option(BIGA_USE_COMPILE_COMMANDS BOOL ON  "compile_commands.json at the root")
__biga_option(BIGA_USE_CLANG_TIDY       BOOL OFF "clang-tidy on own targets")
__biga_option(BIGA_USE_PCH              BOOL OFF "Precompiled headers of targets with PCH (cold builds: CI)")

__biga_option(BIGA_ENABLE_ASAN  BOOL OFF "Enable address sanitizer")
__biga_option(BIGA_ENABLE_UBSAN BOOL OFF "Enable undefined behaviour sanitizer")
__biga_option(BIGA_ENABLE_TSAN  BOOL OFF "Enable thread sanitizer")
__biga_option(BIGA_ENABLE_MSAN  BOOL OFF "Enable memory sanitizer (Clang)")
__biga_option(BIGA_ENABLE_LSAN  BOOL OFF "Enable leak sanitizer")

__biga_option(BIGA_ENABLE_COVERAGE BOOL OFF "Test coverage of own targets (coverage target)")

__biga_option(BIGA_ENABLE_HARDENING      BOOL ON  "Abort on memory bugs (fortify, stack protector, ...)")
__biga_option(BIGA_ENABLE_STL_ASSERTIONS BOOL OFF "Standard library bounds checks beyond Debug")

__biga_option(BIGA_INSTALL_LICENSES BOOL ON "Install the licenses of the deps in what's installed, to share/licenses/")

__biga_option(BIGA_WARNINGS_AS_ERRORS BOOL OFF "Treat compiler warnings as errors")
__biga_option(BIGA_WARNINGS STRING strict "Warnings of own targets: strict (biga's set) or baseline (-Wall -Wextra -Wpedantic; /W4)")
set_property(CACHE BIGA_WARNINGS PROPERTY STRINGS strict baseline)
__biga_option(BIGA_USE_LTO BOOL ON "LTO in Release and RelWithDebInfo")
__biga_option(BIGA_LINKER STRING auto "Linker when the project or toolchain sets none: auto (wild, mold, lld, else the compiler's), default (the compiler's), wild, mold or lld")
set_property(CACHE BIGA_LINKER PROPERTY STRINGS auto default wild mold lld)
__biga_option(BIGA_COMPILER_CACHE STRING auto "Compiler cache when the project or toolchain sets no launcher: auto (sccache with its remote storage set, else ccache, sccache, else none), ccache, sccache or none")
set_property(CACHE BIGA_COMPILER_CACHE PROPERTY STRINGS auto ccache sccache none)


# Empty: $BIGA_DEPS_DIR, else .deps; read once, as the build dir's first value.
__biga_option(BIGA_DEPS_DIR        PATH   ""                "Where dependency sources are fetched")
# Empty: the project's own build type.
__biga_option(BIGA_DEPS_BUILD_TYPE STRING ""                "Build type of dependencies, empty: the project's (single-config generators only)")
# Empty: each dep's own default, or BUILD_SHARED_LIBS when that is set for all.
__biga_option(BIGA_DEPS_SHARED     STRING ""                "Dependencies shared (ON) or static (OFF), empty: BUILD_SHARED_LIBS or each one's default")
if(NOT BIGA_DEPS_SHARED MATCHES "^(ON|OFF|)$")
  biga_log_fatal("BIGA_DEPS_SHARED takes ON, OFF or nothing, got '${BIGA_DEPS_SHARED}'")
endif()
__biga_option(BIGA_DEPS_WARNINGS   BOOL   OFF               "Deps' own warnings and messages: compiler (hidden: -w, /w) and configure (errors only)")
__biga_option(BIGA_DEPS_ONE_COPY   BOOL   ON                "A dep that fetches a library the project imports gets that import")
# $BIGA_DEPS_CACHE: a build dir's first value only, so a flag wins later, and it isn't
# the project's default.
if(NOT DEFINED CACHE{BIGA_DEPS_CACHE} AND NOT DEFINED BIGA_DEPS_CACHE AND NOT "$ENV{BIGA_DEPS_CACHE}" STREQUAL "")
  if("$ENV{BIGA_DEPS_CACHE}")
    set(BIGA_DEPS_CACHE ON CACHE BOOL "")
  else()
    set(BIGA_DEPS_CACHE OFF CACHE BOOL "")
  endif()
endif()
__biga_option(BIGA_DEPS_CACHE      BOOL   OFF               "Build deps once per machine, shared by its projects")
# Empty: $BIGA_DEPS_CACHE_DIR, else ~/.biga/cache.
__biga_option(BIGA_DEPS_CACHE_DIR  PATH   ""                "Where BIGA_DEPS_CACHE keeps them")
__biga_option(BIGA_DEPS_LOCKED     BOOL   OFF               "Every dep must be in cmake/biga/deps.lock, which configure doesn't change")
__biga_option(BIGA_DEPS_OFFLINE    BOOL   OFF               "Fetch nothing: a dep whose sources aren't here is an error")
# Empty: $BIGA_DEPS_MIRROR. Read at each fetch, so a mirror is no part of a
# dep's identity (stamp, deps.lock).
__biga_option(BIGA_DEPS_MIRROR     STRING ""                "Fetch deps from mirrors: <url prefix>=<mirror prefix>;... (https://github.com/=https://git.corp/github/)")

if(NOT BIGA_DEPS_DIR AND NOT "$ENV{BIGA_DEPS_DIR}" STREQUAL "")
  set(BIGA_DEPS_DIR "$ENV{BIGA_DEPS_DIR}" CACHE PATH "" FORCE)
elseif(NOT BIGA_DEPS_DIR)
  set(BIGA_DEPS_DIR "${CMAKE_SOURCE_DIR}/.deps" CACHE PATH "" FORCE)
endif()


set_property(CACHE BIGA_DEPS_BUILD_TYPE PROPERTY STRINGS Debug Release RelWithDebInfo MinSizeRel)
if(__biga_nested_options)
  if(__biga_nested_differ)
    list(JOIN __biga_nested_differ ", " __biga_nested_differ)
    biga_log_status("Options -> the parent biga project's, not this one's defaults (${__biga_nested_differ})")
  endif()
else()
  __biga_report_option_changes()
endif()

# Checks requested (-D, or biga's --strict/--asan/...). They stay in the cache
# until set again; sanitizers.cmake rejects bad combinations.
set(__checks "")
foreach(__check ASAN UBSAN TSAN MSAN LSAN)
  if(BIGA_ENABLE_${__check})
    string(TOLOWER ${__check} __check)
    list(APPEND __checks ${__check})
  endif()
endforeach()
if(__checks)
  list(JOIN __checks ", " __checks)
  biga_log_status("Sanitizers       -> ${__checks}")
else()
  __biga_log_default("Sanitizers       -> none")
endif()
if(NOT BIGA_WARNINGS MATCHES "^(strict|baseline)$")
  biga_log_fatal("BIGA_WARNINGS: strict or baseline, got '${BIGA_WARNINGS}'")
endif()
if(BIGA_WARNINGS_AS_ERRORS)
  biga_log_status("Warnings         -> ${BIGA_WARNINGS}, as errors (BIGA_WARNINGS_AS_ERRORS)")
elseif(BIGA_WARNINGS STREQUAL "strict")
  __biga_log_default("Warnings         -> ${BIGA_WARNINGS}")
else()
  biga_log_status("Warnings         -> ${BIGA_WARNINGS}")
endif()
# CLANG_TIDY (env): a specific binary, as CLANG_FORMAT for formatting.
set(__biga_clang_tidy "")
if(BIGA_USE_CLANG_TIDY)
  set(__biga_clang_tidy "$ENV{CLANG_TIDY}")
  if(NOT __biga_clang_tidy)
    unset(__clang_tidy_found CACHE)
    # Clang's own release first (clang-tidy-18 for Clang 18: the same
    # parser as the compiler); AppleClang's numbers aren't LLVM's.
    set(__tidy_major "")
    if(CMAKE_CXX_COMPILER_ID STREQUAL "Clang")
      string(REGEX MATCH "^[0-9]+" __tidy_major "${CMAKE_CXX_COMPILER_VERSION}")
    endif()
    include(${__biga_base_dir}/utils/llvm_tools.cmake)
    __biga_find_llvm_tool(__biga_clang_tidy clang-tidy "${__tidy_major}")
  endif()
  if(NOT __biga_clang_tidy)
    biga_log_fatal("BIGA_USE_CLANG_TIDY: clang-tidy not found (clang-tidy, clang-tidy-<n>): install it, or point CLANG_TIDY at it")
  endif()
  biga_log_status("clang-tidy       -> on (${__biga_clang_tidy})")
endif()
if(BIGA_USE_PCH AND BIGA_USE_CLANG_TIDY)
  biga_log_status("PCH              -> off while clang-tidy runs (it can't read GCC's)")
elseif(BIGA_USE_PCH)
  biga_log_status("PCH              -> on (targets with PCH)")
endif()
if(NOT BIGA_ENABLE_HARDENING)
  biga_log_status("Hardening        -> off")
elseif(BIGA_ENABLE_STL_ASSERTIONS)
  biga_log_status("Hardening        -> on, STL assertions in every config")
else()
  __biga_log_default("Hardening        -> on, STL assertions in Debug")
endif()
if(NOT __biga_nested_options)
  __biga_log_options()
endif()
