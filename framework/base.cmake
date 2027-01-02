# biga entry point: biga_pre_project() / biga_post_project() around project().

include_guard(DIRECTORY)
include(${CMAKE_CURRENT_LIST_DIR}/utils/logger.cmake)
include(${CMAKE_CURRENT_LIST_DIR}/version.cmake)
string(REGEX MATCH "^[0-9]+\\.[0-9]+" __biga_major_minor "${BIGA_VERSION}")

# Not cache: a nested biga project needs its own.
set(__biga_base_dir ${CMAKE_CURRENT_LIST_DIR})


# BIGA_VERSION x.y: the biga the project was written for. Directory-scoped
# (__biga_compat), so nested biga projects keep their own. From 1.0, biga keeps the
# behaviour of that release where a later one changed it (__biga_compat_before);
# in 0.x changes apply directly.
macro(biga_pre_project)
  # As in cmake/biga/internal/biga.cmake, for a project whose copy is older: git gives its hooks
  # and `rebase --exec` the repo they run for, which every git call would work on.
  foreach(__biga_var GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE GIT_OBJECT_DIRECTORY GIT_ALTERNATE_OBJECT_DIRECTORIES GIT_COMMON_DIR GIT_PREFIX GIT_NAMESPACE)
    unset(ENV{${__biga_var}})
  endforeach()

  __biga_log_level_to(NOTICE)

  cmake_parse_arguments(__biga_pre "" "BIGA_VERSION" "" ${ARGN})
  if(__biga_pre_UNPARSED_ARGUMENTS)
    list(JOIN __biga_pre_UNPARSED_ARGUMENTS " " __biga_pre_UNPARSED_ARGUMENTS)
    biga_log_fatal("biga_pre_project(): unknown arguments '${__biga_pre_UNPARSED_ARGUMENTS}'")
  endif()
  if(NOT __biga_pre_BIGA_VERSION MATCHES "^[0-9]+\\.[0-9]+$")
    biga_log_fatal("biga_pre_project(BIGA_VERSION <major>.<minor>): the biga this project was written for, e.g. ${__biga_major_minor}; got '${__biga_pre_BIGA_VERSION}'")
  endif()
  if(__biga_pre_BIGA_VERSION VERSION_GREATER "${__biga_major_minor}")
    biga_log_fatal("biga_pre_project(BIGA_VERSION ${__biga_pre_BIGA_VERSION}): written for a newer biga than this one (${BIGA_VERSION})")
  endif()
  set(__biga_compat ${__biga_pre_BIGA_VERSION})
  unset(__biga_pre_BIGA_VERSION)
  unset(__biga_pre_UNPARSED_ARGUMENTS)
  unset(__biga_pre_KEYWORDS_MISSING_VALUES)

  if(CMAKE_SOURCE_DIR STREQUAL CMAKE_BINARY_DIR)
    message(FATAL_ERROR "In-source builds are forbidden. Use -B build")
  endif()

  set(__pre_project_done ON)

  # Before project() finds the compiler.
  include(${__biga_base_dir}/configs/msvc_env.cmake)
  __biga_msvc_env()

  include(${__biga_base_dir}/utils/dep_cache.cmake)
  __biga_stash_dep_caches()

  # A parent's isn't this project's: one set from here on is.
  if(NOT CMAKE_CURRENT_SOURCE_DIR STREQUAL CMAKE_SOURCE_DIR)
    unset(CMAKE_CXX_EXTENSIONS)
  endif()

  # For biga (the CLI): preset, build dir, biga dir. Before project():
  # PROJECT_IS_TOP_LEVEL isn't set yet.
  if(BIGA_ACTIVE_PRESET AND CMAKE_CURRENT_SOURCE_DIR STREQUAL CMAKE_SOURCE_DIR)
    file(WRITE "${CMAKE_SOURCE_DIR}/.build/active_preset" "${BIGA_ACTIVE_PRESET}\n${CMAKE_BINARY_DIR}\n${__biga_base_dir}\n")
  endif()

endmacro()


# The project's cmake/biga/internal/ edited: `biga upgrade` would lose it. Compared with
# this biga's own, only when both are of the same release: another's may differ.
function(__biga_check_internal)
  __biga_is_dep(is_dep)
  if(is_dep OR NOT "${__biga_version}" STREQUAL BIGA_VERSION)
    return()
  endif()
  set(edited "")
  foreach(file IN ITEMS biga.cmake presets.json)
    set(mine "${PROJECT_SOURCE_DIR}/cmake/biga/internal/${file}")
    set(shipped "${__biga_base_dir}/../template/cmake/biga/internal/${file}")
    if(NOT EXISTS "${mine}" OR NOT EXISTS "${shipped}")
      continue()
    endif()
    file(READ "${mine}" mine)
    file(READ "${shipped}" shipped)
    # git on Windows may change the line endings.
    string(REPLACE "\r\n" "\n" mine "${mine}")
    string(REPLACE "\r\n" "\n" shipped "${shipped}")
    if(NOT mine STREQUAL shipped)
      list(APPEND edited "cmake/biga/internal/${file}")
    endif()
  endforeach()
  if(edited)
    list(JOIN edited ", " edited)
    __biga_log_warning_once(internal_edited "${edited}: not biga ${BIGA_VERSION}'s, edited?"
      "${edited}: not as in biga ${BIGA_VERSION}, which owns that directory. "
      "Your settings go in CMakeLists.txt or in a preset of yours (docs/configuration.md, \"Customizing\"). "
      "`biga upgrade` puts biga's files back, and keeps yours beside them.")
  endif()
endfunction()


macro(biga_post_project)

  __biga_log_level_restore()
  # What biga sets from here on and its later calls don't read is dropped at the end.
  get_cmake_property(__biga_vars_before VARIABLES)

  if(NOT __pre_project_done)
    biga_log_warning("Missing 'biga_pre_project()' call.")
  endif()
  unset(__pre_project_done)

  # Inherited from a parent biga project; would block dep fetches. Set again at the end.
  unset(CMAKE_DISABLE_SOURCE_CHANGES)

  # Own targets only, as the C++ standard: put back after the deps (configs/defaults.cmake).
  unset(__biga_own_extensions)
  if(DEFINED CMAKE_CXX_EXTENSIONS AND NOT DEFINED CACHE{CMAKE_CXX_EXTENSIONS})
    set(__biga_own_extensions ${CMAKE_CXX_EXTENSIONS})
  endif()
  unset(CMAKE_CXX_EXTENSIONS)

  include(${__biga_base_dir}/utils/scaffolding.cmake)

  get_property(__biga_multi_config GLOBAL PROPERTY GENERATOR_IS_MULTI_CONFIG)
  # No build type (plain cmake -B build): profile's, optimised with debug
  # info. Top level only: a parent's choice, even none, is its own.
  set(__biga_build_type_chosen OFF)
  if(NOT __biga_multi_config AND NOT CMAKE_BUILD_TYPE AND PROJECT_IS_TOP_LEVEL)
    set(CMAKE_BUILD_TYPE RelWithDebInfo CACHE STRING "" FORCE)
    set(__biga_build_type_chosen ON)
  endif()

  biga_log_status("biga    -> ${BIGA_VERSION} (${__biga_base_dir})")
  biga_log_status("Project -> ${PROJECT_NAME}")
  if(DEFINED __biga_compat AND __biga_compat VERSION_LESS __biga_major_minor)
    biga_log_status("Compat  -> written for biga ${__biga_compat}: the CHANGELOG lists what changed since "
      "(biga_pre_project(BIGA_VERSION ${__biga_major_minor}) once adapted)")
  endif()

  # biga's commands would see none of them. A nested one's targets are made as they are.
  if(PROJECT_IS_TOP_LEVEL)
    file(GLOB __old_dirs "${PROJECT_SOURCE_DIR}/projects/*/CMakeLists.txt")
    foreach(__old_dir IN LISTS __old_dirs)
      file(STRINGS "${__old_dir}" __old_dir REGEX "^[ \t]*biga_make_(exe|lib)[ \t]*\\(")
      if(__old_dir)
        biga_log_fatal("The project's targets are in projects/: rename it targets/, "
          "here and in the add_subdirectory() of CMakeLists.txt (biga's CHANGELOG, 0.20.0)")
      endif()
    endforeach()
    unset(__old_dirs)
  endif()

  if(__biga_multi_config)
    string(JOIN "/" __build_type ${CMAKE_CONFIGURATION_TYPES})
    set(__build_type "multi-config: ${__build_type}")
  else()
    set(__build_type "${CMAKE_BUILD_TYPE}")
    if(__biga_build_type_chosen)
      string(APPEND __build_type ": none given, profile's")
    endif()
  endif()
  if(BIGA_ACTIVE_PRESET)
    biga_log_status("Preset  -> ${BIGA_ACTIVE_PRESET} (${__build_type}, ${CMAKE_BINARY_DIR})")
  else()
    biga_log_status("Preset  -> none (${__build_type})")
  endif()

  # Before deps, so they inherit it.
  biga_log_header("Toolchain")

  biga_log_status("Compiler         -> ${CMAKE_CXX_COMPILER_ID} ${CMAKE_CXX_COMPILER_VERSION} (${CMAKE_CXX_COMPILER})")
  set(__c_compiler "Compiler for C   -> ${CMAKE_C_COMPILER_ID} ${CMAKE_C_COMPILER_VERSION} (${CMAKE_C_COMPILER})")
  if("${CMAKE_C_COMPILER_ID} ${CMAKE_C_COMPILER_VERSION}" STREQUAL "${CMAKE_CXX_COMPILER_ID} ${CMAKE_CXX_COMPILER_VERSION}")
    __biga_log_default("${__c_compiler}")
  else()
    biga_log_status("${__c_compiler}")
  endif()
  if(__biga_msvc_env_used)
    biga_log_status("Compiler environment -> vcvarsall ${__biga_msvc_env_arch} (${__biga_msvc_env_vcvarsall}), baked into the build")
  endif()
  # Objective-C++/C sources are globbed on Apple only (utils/sources.cmake):
  # their languages, when the project has some. File scope only, so here.
  if(APPLE)
    set(__code_dirs ${__biga_code_dirs})
    list(TRANSFORM __code_dirs PREPEND "${PROJECT_SOURCE_DIR}/")
    __biga_ext_patterns(__objcxx "${__code_dirs}" mm)
    __biga_ext_patterns(__objc "${__code_dirs}" m)
    file(GLOB_RECURSE __objcxx ${__objcxx})
    file(GLOB_RECURSE __objc ${__objc})
    if(__objcxx)
      enable_language(OBJCXX)
      biga_log_status("Compiler for Objective-C++ -> ${CMAKE_OBJCXX_COMPILER_ID} ${CMAKE_OBJCXX_COMPILER_VERSION}")
    endif()
    if(__objc)
      enable_language(OBJC)
      biga_log_status("Compiler for Objective-C   -> ${CMAKE_OBJC_COMPILER_ID} ${CMAKE_OBJC_COMPILER_VERSION}")
    endif()
  endif()

  include(${__biga_base_dir}/configs/compiler.cmake)
  include(${__biga_base_dir}/configs/options.cmake)
  include(${__biga_base_dir}/configs/compile_commands.cmake)

  include(${__biga_base_dir}/configs/cache.cmake)
  include(${__biga_base_dir}/configs/linker.cmake)
  include(${__biga_base_dir}/configs/global.cmake)

  biga_log_header("Dependencies")

  include(${__biga_base_dir}/utils/importer.cmake)
  __biga_check_internal() # needs BIGA_DEPS_DIR
  if(BIGA_DEPS_WARNINGS)
    biga_log_status("Warnings and messages of deps -> shown (BIGA_DEPS_WARNINGS)")
  else()
    __biga_log_default("Warnings and messages of deps -> hidden, errors shown (biga build --deps-warnings, or -D BIGA_DEPS_WARNINGS=ON, shows them)")
  endif()
  if(__biga_multi_config)
    __biga_log_default("Build type of deps -> each config's")
  elseif(BIGA_DEPS_BUILD_TYPE)
    biga_log_status("Build type of deps -> ${BIGA_DEPS_BUILD_TYPE} (BIGA_DEPS_BUILD_TYPE)")
  elseif(CMAKE_BUILD_TYPE STREQUAL "Release")
    __biga_log_default("Build type of deps -> the project's (Release)")
  else()
    __biga_log_default("Build type of deps -> the project's (${CMAKE_BUILD_TYPE}, -D BIGA_DEPS_BUILD_TYPE=Release for faster deps)")
  endif()
  get_cmake_property(__biga_vars_before_deps VARIABLES)
  if(NOT "$ENV{__BIGA_PROBE_SYSTEM}" STREQUAL "" AND PROJECT_IS_TOP_LEVEL)
    __biga_probe_system(OFF)
  endif()
  set_property(GLOBAL APPEND PROPERTY __biga_deps_dirs "${PROJECT_SOURCE_DIR}")
  include(${PROJECT_SOURCE_DIR}/cmake/biga/deps.cmake OPTIONAL)
  get_cmake_property(__biga_vars_after_deps VARIABLES)
  __biga_probe_new_dep()

  __biga_vendor_target()

  # After deps: own targets only.
  include(${__biga_base_dir}/configs/defaults.cmake)
  include(${__biga_base_dir}/configs/warnings.cmake)
  include(${__biga_base_dir}/configs/sanitizers.cmake)
  include(${__biga_base_dir}/configs/hardening.cmake)
  include(${__biga_base_dir}/configs/coverage.cmake)

  # Generated files in a globbed target dir would be compiled.
  set(CMAKE_DISABLE_SOURCE_CHANGES ON)

  # Made here, so it exists in a project without targets too (the template's CI).
  if(NOT TARGET verify_headers)
    file(WRITE "${CMAKE_BINARY_DIR}/biga_verify.txt" "")
    add_custom_target(verify_headers COMMAND ${CMAKE_COMMAND} -E cat "${CMAKE_BINARY_DIR}/biga_verify.txt" VERBATIM)
  endif()

  # Testing on for every dir added from here (targets/, legacy dirs, tests/),
  # not for deps' (added above): their add_test()s stay out of ctest.
  if(PROJECT_IS_TOP_LEVEL)
    enable_testing()
  endif()

  __biga_drop_temporaries()

endmacro()


# State biga's later calls (biga_make_*, biga_setup_export, deferred ones) and a
# nested biga project read: kept in the project's directory scope, inherited
# by its subdirs. Every other __ variable biga_post_project() set is dropped,
# but not those the project's cmake/biga/deps.cmake set.
set(__biga_state
  __biga_multi_config __biga_cxx_std __biga_header_exts __biga_source_exts __biga_asm_exts __biga_inline_ext_regex __biga_module_exts
  __biga_origin __biga_default_rpath __biga_lto __biga_thinlto_cache __biga_ccache __biga_cache_launcher __biga_linker_flag __biga_msvc_debug_format
  __biga_clang_tidy __biga_cov_backend __biga_cov_compile __biga_cov_link __biga_cov_tools
  __biga_hardening_compile __biga_hardening_link __biga_stl_assertions __biga_san_clang_cl __biga_san_flags
  __biga_san_link_options __biga_san_asan_dll)

function(__biga_drop_temporaries)
  get_cmake_property(now VARIABLES)
  set(by_deps ${__biga_vars_after_deps})
  if(__biga_vars_before_deps)
    list(REMOVE_ITEM by_deps ${__biga_vars_before_deps})
  endif()
  list(FILTER now INCLUDE REGEX "^__[a-z]")
  foreach(list IN ITEMS __biga_vars_before by_deps __biga_state)
    if(${list})
      list(REMOVE_ITEM now ${${list}})
    endif()
  endforeach()
  foreach(var IN LISTS now)
    unset(${var} PARENT_SCOPE)
  endforeach()
  foreach(var __biga_vars_before __biga_vars_before_deps __biga_vars_after_deps)
    unset(${var} PARENT_SCOPE)
  endforeach()
endfunction()
