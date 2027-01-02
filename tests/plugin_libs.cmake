# cmake -D TEMPLATE=<dir> -D BIGA_DIR=<dir> -D WORK=<dir> -P plugin_libs.cmake
# - a MODULE with a symbol nothing has doesn't link; with UNDEFINED_OK it does (ELF);
# - a SHARED lib whose own output dir is in bin/ is installed there, and found by those
#   that link it, installed and moved; any other one, wherever the project builds its
#   libs, in lib/;
# - a plugin whose code is in a STATIC lib that an exe has inside too: loaded, and it
#   exports its entry point alone (docs/targets.md);
# - a lib STATIC or SHARED by BUILD_SHARED_LIBS (docs/targets.md);
# - INCLUDE_PREFIX .: headers by their path in the lib's dir, installed too.
cmake_minimum_required(VERSION 3.28)
file(REMOVE_RECURSE "${WORK}")

function(run expected match)
  execute_process(COMMAND ${ARGN} OUTPUT_VARIABLE out ERROR_VARIABLE out RESULT_VARIABLE rc)
  string(REGEX REPLACE "[ \n]+" " " flat "${out}")
  if((expected STREQUAL "OK" AND rc) OR (expected STREQUAL "FAIL" AND NOT rc) OR NOT flat MATCHES "${match}")
    message(FATAL_ERROR "${ARGN}: exit ${rc}, expected ${expected} and '${match}':\n${out}")
  endif()
  set(out "${out}" PARENT_SCOPE)
endfunction()

set(src "${WORK}/proj")
file(COPY "${TEMPLATE}/" DESTINATION "${src}")
file(WRITE "${src}/tests/CMakeLists.txt" "")
file(READ "${src}/CMakeLists.txt" root)

# ui: linked by app, by the plugin and by core (in lib/); it links base (in lib/).
file(WRITE "${src}/targets/CMakeLists.txt" "foreach(dir IN ITEMS base ui core plug app)\n  add_subdirectory(\${dir})\nendforeach()\n")
set(own_dir "set_target_properties(\${BIGA_TARGET} PROPERTIES LIBRARY_OUTPUT_DIRECTORY \"\${CMAKE_RUNTIME_OUTPUT_DIRECTORY}/plugins\"
  RUNTIME_OUTPUT_DIRECTORY \"\${CMAKE_RUNTIME_OUTPUT_DIRECTORY}/plugins\")\n")
set(base_make "biga_make_lib(base SHARED)\n")
file(WRITE "${src}/targets/base/CMakeLists.txt" "${base_make}")
file(WRITE "${src}/targets/ui/CMakeLists.txt" "biga_make_lib(ui SHARED PRIVATE_DEPS myproj::base)\n${own_dir}")
file(WRITE "${src}/targets/core/CMakeLists.txt" "biga_make_lib(core SHARED PRIVATE_DEPS myproj::ui)\n")
foreach(lib base ui core)
  string(TOUPPER ${lib} upper)
  file(WRITE "${src}/targets/${lib}/${lib}.hpp" "#pragma once\n#include <myproj/${lib}/export.hpp>\nMYPROJ_${upper}_API int ${lib}();\n")
endforeach()
file(WRITE "${src}/targets/base/base.cpp" "#include \"base.hpp\"\nint base() { return 1; }\n")
file(WRITE "${src}/targets/ui/ui.cpp" "#include \"ui.hpp\"\n#include <myproj/base/base.hpp>\nint ui() { return base() + 1; }\n")
file(WRITE "${src}/targets/core/core.cpp" "#include \"core.hpp\"\n#include <myproj/ui/ui.hpp>\nint core() { return ui() + 1; }\n")
set(plug_make "biga_make_lib(plug MODULE DEPS myproj::ui)\n${own_dir}")
file(WRITE "${src}/targets/plug/CMakeLists.txt" "${plug_make}")
file(WRITE "${src}/targets/plug/plug.cpp" "#include <myproj/plug/export.hpp>\n#include <myproj/ui/ui.hpp>\nextern \"C\" MYPROJ_PLUG_API int plug() { return ui(); }\n")
file(WRITE "${src}/targets/app/CMakeLists.txt" "biga_make_exe(app DEPS myproj::core myproj::ui)\n")
file(WRITE "${src}/targets/app/main.cpp" "#include <myproj/core/core.hpp>\n#include <myproj/ui/ui.hpp>\nint main() { return core() == 3 && ui() == 2 ? 0 : 1; }\n")

set(build "${WORK}/build")
set(configure "${CMAKE_COMMAND}" -S "${src}" -B "${build}" -G Ninja -D CMAKE_BUILD_TYPE=Debug
  -D "BIGA_DIR=${BIGA_DIR}" -D "BIGA_DEPS_DIR=${WORK}/deps" -D BIGA_DEPS_LOCK=)

if(CMAKE_HOST_WIN32)
  run(OK "app .*links .*ui, whose DLL is in bin/plugins/" ${configure})
else()
  file(APPEND "${src}/CMakeLists.txt" "")
  string(REGEX REPLACE "biga_setup_export\\([^)]*\\)" "biga_setup_export(PKGCONFIG)" with_pc "${root}")
  file(WRITE "${src}/CMakeLists.txt" "${with_pc}")
  run(OK "myproj::ui -> [^ ]+, installed in bin/plugins/" ${configure})
  run(OK "" "${CMAKE_COMMAND}" --build "${build}")
  run(OK "" "${build}/bin/app")
  run(OK "" "${CMAKE_COMMAND}" --install "${build}" --prefix "${WORK}/first")
  file(RENAME "${build}" "${WORK}/away") # nothing from it
  file(RENAME "${WORK}/first" "${WORK}/installed")
  file(GLOB libs RELATIVE "${WORK}/installed" "${WORK}/installed/lib*/*myproj_*" "${WORK}/installed/bin/plugins/*")
  string(REGEX REPLACE "[.](so|dylib|[0-9]+)[^;]*|[.][0-9][^;]*" "" libs "${libs}")
  string(REGEX REPLACE "lib(64|/[a-z0-9_-]+-linux-[a-z]+)/" "lib/" libs "${libs}")
  list(REMOVE_DUPLICATES libs)
  list(SORT libs)
  if(NOT libs STREQUAL "bin/plugins/libmyproj_ui;bin/plugins/libplug;bin/plugins/plug;lib/libmyproj_base;lib/libmyproj_core"
      AND NOT libs STREQUAL "bin/plugins/libmyproj_ui;bin/plugins/libplug;lib/libmyproj_base;lib/libmyproj_core")
    message(FATAL_ERROR "installed: ${libs}")
  endif()
  run(OK "" "${WORK}/installed/bin/app")

  # Who builds with it, and loads the plugin by itself.
  file(WRITE "${WORK}/user/main.cpp" "#include <dlfcn.h>\n#include <myproj/ui/ui.hpp>\nint main(int, char** argv) {
  void* plug = dlopen(argv[1], RTLD_NOW);\n  if (!plug) return 2;\n  return reinterpret_cast<int (*)()>(dlsym(plug, \"plug\"))() == ui() ? 0 : 1;\n}\n")
  file(WRITE "${WORK}/user/CMakeLists.txt" "cmake_minimum_required(VERSION 3.28)\nproject(user LANGUAGES CXX)
find_package(myproj REQUIRED CONFIG)\nadd_executable(user main.cpp)\ntarget_link_libraries(user PRIVATE myproj::ui \${CMAKE_DL_LIBS})\n")
  file(GLOB plug "${WORK}/installed/bin/plugins/*plug.*")
  run(OK "" "${CMAKE_COMMAND}" -S "${WORK}/user" -B "${WORK}/user/build" -G Ninja "-DCMAKE_PREFIX_PATH=${WORK}/installed")
  run(OK "" "${CMAKE_COMMAND}" --build "${WORK}/user/build")
  run(OK "" "${WORK}/user/build/user" "${plug}")
  file(GLOB_RECURSE pc "${WORK}/installed/*myproj_ui.pc")
  file(STRINGS "${pc}" pc REGEX "^Libs:")
  if(NOT pc MATCHES "-L[$]{prefix}/bin/plugins .*-lmyproj_ui")
    message(FATAL_ERROR "myproj_ui.pc: ${pc}")
  endif()

  # The usual ones: lib/, wherever the project builds them.
  foreach(case "as biga does|" "all with the exes|set(CMAKE_LIBRARY_OUTPUT_DIRECTORY \${CMAKE_BINARY_DIR}/bin)"
      "all below the exes|set(CMAKE_RUNTIME_OUTPUT_DIRECTORY \${CMAKE_BINARY_DIR})\nset(CMAKE_LIBRARY_OUTPUT_DIRECTORY \${CMAKE_BINARY_DIR}/libs)"
      "exes in the root|set(CMAKE_RUNTIME_OUTPUT_DIRECTORY \${CMAKE_BINARY_DIR})"
      "one with the exes|own" "one elsewhere|elsewhere" "a relative one, in its own|relative")
    string(REPLACE "|" ";" case "${case}")
    list(GET case 0 name)
    list(GET case 1 code)
    set(own "")
    if(code STREQUAL "own")
      set(own "set_target_properties(\${BIGA_TARGET} PROPERTIES LIBRARY_OUTPUT_DIRECTORY \"\${CMAKE_RUNTIME_OUTPUT_DIRECTORY}\")\n")
      set(code "")
    elseif(code STREQUAL "elsewhere")
      set(own "set_target_properties(\${BIGA_TARGET} PROPERTIES LIBRARY_OUTPUT_DIRECTORY \"\${CMAKE_BINARY_DIR}/others\")\n")
      set(code "")
    elseif(code STREQUAL "relative")
      set(own "set_target_properties(\${BIGA_TARGET} PROPERTIES LIBRARY_OUTPUT_DIRECTORY plugins)\n")
      set(code "")
    endif()
    file(WRITE "${src}/targets/base/CMakeLists.txt" "${base_make}${own}")
    string(REPLACE "biga_post_project()" "${code}\nbiga_post_project()" text "${root}")
    file(WRITE "${src}/CMakeLists.txt" "${text}")
    file(REMOVE_RECURSE "${build}")
    run(OK "myproj::base -> libmyproj_base[.a-z]+ (--|myproj)" ${configure})
    file(READ "${build}/targets/base/cmake_install.cmake" rules)
    file(READ "${build}/cmake_install.cmake" more)
    string(REGEX MATCHALL "DESTINATION \"[^\"]*\" TYPE SHARED_LIBRARY [^\n]*" rules "${rules}${more}")
    list(FILTER rules INCLUDE REGEX "libmyproj_base")
    if(NOT rules OR NOT rules MATCHES "/lib(64|/[^\"]*)?\"" OR rules MATCHES "PREFIX}/bin")
      message(FATAL_ERROR "${name}: libmyproj_base isn't installed in lib/:\n${rules}")
    endif()
  endforeach()
  file(WRITE "${src}/CMakeLists.txt" "${root}")
  file(WRITE "${src}/targets/base/CMakeLists.txt" "${base_make}")
  file(REMOVE_RECURSE "${build}")
endif()

# A MODULE's undefined symbol.
file(APPEND "${src}/targets/plug/plug.cpp" "int of_the_loader();\nint use() { return of_the_loader(); }\n")
run(OK "" ${configure})
run(FAIL "of_the_loader" "${CMAKE_COMMAND}" --build "${build}")
string(REPLACE "MODULE" "MODULE UNDEFINED_OK" plug_make "${plug_make}")
file(WRITE "${src}/targets/plug/CMakeLists.txt" "${plug_make}")
if(NOT CMAKE_HOST_WIN32)
  run(OK "" "${CMAKE_COMMAND}" --build "${build}")
endif()
file(WRITE "${src}/targets/base/CMakeLists.txt" "biga_make_lib(base SHARED UNDEFINED_OK)\n")
run(FAIL "UNDEFINED_OK is for MODULE libs" ${configure})

# One code, in a plugin and inside a program. And a lib of the kind asked for.
file(REMOVE_RECURSE "${src}/targets" "${build}")
file(WRITE "${src}/targets/CMakeLists.txt" "foreach(dir IN ITEMS json_core json kind app)\n  add_subdirectory(\${dir})\nendforeach()\n")
file(WRITE "${src}/targets/json_core/CMakeLists.txt" "biga_make_lib(json_core STATIC)\n")
file(WRITE "${src}/targets/json_core/json_core.hpp" "#pragma once\n#include <myproj/json_core/export.hpp>\nMYPROJ_JSON_CORE_API int json_core_init();\n")
file(WRITE "${src}/targets/json_core/json_core.cpp" "#include \"json_core.hpp\"\nint json_core_init() { static int calls = 41; return ++calls; }\n")
file(WRITE "${src}/targets/json/CMakeLists.txt" "biga_make_lib(json MODULE DEPS myproj::json_core)\n")
file(WRITE "${src}/targets/json/json.cpp" "#include <myproj/json/export.hpp>\n#include <myproj/json_core/json_core.hpp>
extern \"C\" MYPROJ_JSON_API int json_init();\nint json_init() { return json_core_init(); }\n")
file(WRITE "${src}/targets/kind/CMakeLists.txt" "set(kind STATIC)\nif(BUILD_SHARED_LIBS)\n  set(kind SHARED)\nendif()\nbiga_make_lib(kind \${kind})\n")
file(WRITE "${src}/targets/kind/kind.hpp" "#pragma once\n#include <myproj/kind/export.hpp>\nMYPROJ_KIND_API int kind();\n")
file(WRITE "${src}/targets/kind/kind.cpp" "#include \"kind.hpp\"\nint kind() { return 7; }\n")
file(WRITE "${src}/targets/app/CMakeLists.txt" "biga_make_exe(app DEPS myproj::json_core myproj::kind)\ntarget_link_libraries(\${BIGA_TARGET} PRIVATE \${CMAKE_DL_LIBS})\n")
file(WRITE "${src}/targets/app/main.cpp" "#include <myproj/json_core/json_core.hpp>\n#include <myproj/kind/kind.hpp>
#ifdef _WIN32
#include <windows.h>
static void* load(const char* path) { return reinterpret_cast<void*>(LoadLibraryA(path)); }
static void* find(void* lib, const char* name) { return reinterpret_cast<void*>(GetProcAddress(reinterpret_cast<HMODULE>(lib), name)); }
#else
#include <dlfcn.h>
static void* load(const char* path) { return dlopen(path, RTLD_NOW); }
static void* find(void* lib, const char* name) { return dlsym(lib, name); }
#endif
int main(int, char** argv) {
  if (json_core_init() != 42 || kind() != 7) return 1;
  void* lib = load(argv[1]);
  if (!lib) return 2;
  void* init = find(lib, \"json_init\");
  if (!init) return 3;
  // Its own copy, and nothing else to find in it.
  if (reinterpret_cast<int (*)()>(init)() != 42) return 4;
  return find(lib, \"json_core_init\") || find(lib, \"_Z14json_core_initv\") || find(lib, \"?json_core_init@@YAHXZ\") ? 5 : 0;
}\n")
foreach(shared OFF ON)
  run(OK "" ${configure} -D BUILD_SHARED_LIBS=${shared})
  run(OK "" "${CMAKE_COMMAND}" --build "${build}")
  file(GLOB plug "${build}/bin/*json.dll" "${build}/bin/*json.so" "${build}/bin/*json.dylib")
  file(TO_NATIVE_PATH "${plug}" plug)
  run(OK "" "${build}/bin/app" "${plug}")
  file(GLOB_RECURSE libs "${build}/bin/*_kind.dll" "${build}/lib/*_kind.so" "${build}/lib/*_kind.dylib")
  if((shared AND NOT libs) OR (libs AND NOT shared))
    message(FATAL_ERROR "BUILD_SHARED_LIBS=${shared}: ${libs}")
  endif()
  # What a library opens by its name is looked for beside it, in the build too.
  if(CMAKE_HOST_SYSTEM_NAME STREQUAL "Linux")
    foreach(file IN LISTS libs plug)
      file(READ_ELF "${file}" RUNPATH runpath RPATH rpath)
      if(NOT "${runpath};${rpath}" MATCHES "[$]ORIGIN")
        message(FATAL_ERROR "${file} doesn't look in its own directory: ${runpath};${rpath}")
      endif()
    endforeach()
  endif()
  file(REMOVE_RECURSE "${build}")
endforeach()

# INCLUDE_PREFIX .: two top dirs, one in the root, a private one, a generated one.
file(REMOVE_RECURSE "${src}/targets" "${build}")
file(WRITE "${src}/targets/CMakeLists.txt" "add_subdirectory(wolv)\nadd_subdirectory(other)\nadd_subdirectory(app)\n")
file(WRITE "${src}/targets/wolv/CMakeLists.txt" "file(CONFIGURE OUTPUT \"\${BIGA_GENERATED_DIR}/wolv/made.hpp\" CONTENT \"#define MADE 1\\n\")
file(CONFIGURE OUTPUT \"\${BIGA_GENERATED_DIR}/wolv/hidden_made.hpp\" CONTENT \"\\n\")
file(CONFIGURE OUTPUT \"\${BIGA_GENERATED_DIR}/myproj/other/of_other.hpp\" CONTENT \"\\n\")
biga_make_lib(wolv SHARED INCLUDE_PREFIX . PRIVATE_HEADERS io/hidden.hpp wolv/hidden_*)\n")
file(WRITE "${src}/targets/wolv/wolv.hpp" "#pragma once\n#include <io/file.hpp>\n#include <wolv/made.hpp>\n#include <myproj/wolv/export.hpp>\nMYPROJ_WOLV_API int wolv();\n")
file(WRITE "${src}/targets/wolv/io/file.hpp" "#pragma once\n#include <math/one.hpp>\n")
file(WRITE "${src}/targets/wolv/io/hidden.hpp" "#pragma once\n")
file(WRITE "${src}/targets/wolv/math/one.hpp" "#pragma once\n#define ONE 1\n")
file(WRITE "${src}/targets/wolv/wolv.cpp" "#include \"wolv.hpp\"\n#include <io/hidden.hpp>\nint wolv() { return ONE + MADE; }\n")
file(WRITE "${src}/targets/other/CMakeLists.txt" "biga_make_lib(other STATIC)\n")
file(WRITE "${src}/targets/other/other.hpp" "#pragma once\nint other();\n")
file(WRITE "${src}/targets/other/other.cpp" "#include \"other.hpp\"\nint other() { return 0; }\n")
file(WRITE "${src}/targets/app/CMakeLists.txt" "biga_make_exe(app DEPS myproj::wolv)\n")
file(WRITE "${src}/targets/app/main.cpp" "#include <math/one.hpp>\n#include <wolv.hpp>\nint main() { return wolv() - 2; }\n")
run(OK "headers included as <path> \\(INCLUDE_PREFIX [.]\\)" ${configure})
run(OK "Generated headers installed with myproj_wolv -> 1 \\(wolv/made[.]hpp\\)" ${configure}) # its stubs stay
run(OK "" "${CMAKE_COMMAND}" --build "${build}")
run(OK "myproj::wolv: public headers checked: 3" "${CMAKE_COMMAND}" --build "${build}" --target verify_headers)
run(OK "" "${CMAKE_COMMAND}" --install "${build}" --prefix "${WORK}/prefix")
file(GLOB_RECURSE headers RELATIVE "${WORK}/prefix/include" "${WORK}/prefix/include/*")
list(SORT headers)
if(NOT headers STREQUAL "io/file.hpp;math/one.hpp;myproj/other/export.hpp;myproj/other/of_other.hpp;myproj/other/other.hpp;myproj/wolv/export.hpp;wolv.hpp;wolv/made.hpp")
  message(FATAL_ERROR "INCLUDE_PREFIX . installed: ${headers}")
endif()
file(WRITE "${WORK}/reader/main.cpp" "#include <wolv.hpp>\nint main() { return wolv() - 2; }\n")
file(WRITE "${WORK}/reader/CMakeLists.txt" "cmake_minimum_required(VERSION 3.28)\nproject(reader LANGUAGES CXX)
find_package(myproj REQUIRED CONFIG)\nadd_executable(reader main.cpp)\ntarget_link_libraries(reader PRIVATE myproj::wolv)\n")
run(OK "" "${CMAKE_COMMAND}" -S "${WORK}/reader" -B "${WORK}/reader/build" -G Ninja "-DCMAKE_PREFIX_PATH=${WORK}/prefix")
run(OK "" "${CMAKE_COMMAND}" --build "${WORK}/reader/build")

# Two libs with it: a generated header in the sources of one is that one's; else of both, said once.
set(make "\"\${BIGA_GENERATED_DIR}/wolv/made.hpp\"")
file(WRITE "${src}/targets/other/CMakeLists.txt" "biga_make_lib(other STATIC INCLUDE_PREFIX .)\n")
file(READ "${src}/targets/wolv/CMakeLists.txt" wolv)
run(OK "Generated headers installed with each INCLUDE_PREFIX . library -> [0-9]" ${configure})
string(REGEX MATCHALL "Generated headers" said "${out}")
file(APPEND "${src}/targets/wolv/CMakeLists.txt" "target_sources(\${BIGA_TARGET} PRIVATE ${make})\n")
run(OK "Generated headers installed with myproj_wolv -> 1 \\(wolv/made[.]hpp\\)" ${configure})
if(NOT said STREQUAL "Generated headers" OR out MATCHES "myproj_other -> [0-9]+ \\([^)]*made")
  message(FATAL_ERROR "whose generated headers:\n${out}")
endif()
file(WRITE "${src}/targets/wolv/CMakeLists.txt" "${wolv}")

# Two libs' <wolv.hpp>.
file(WRITE "${src}/targets/other/wolv.hpp" "#pragma once\n")
file(WRITE "${src}/targets/other/CMakeLists.txt" "biga_make_lib(other STATIC INCLUDE_PREFIX .)\n")
run(FAIL "both have the header wolv[.]hpp" ${configure})

# An installed STATIC lib with only the headers of a NO_INSTALL one, which links another:
# nobody needs them. If it links it, the error says by which way.
file(REMOVE_RECURSE "${src}/targets" "${build}" "${WORK}/prefix" "${WORK}/reader/build")
file(WRITE "${src}/targets/CMakeLists.txt" "add_subdirectory(json)\nadd_subdirectory(node)\nadd_subdirectory(kernel)\n")
foreach(lib json node kernel)
  file(WRITE "${src}/targets/${lib}/${lib}.hpp" "#pragma once\nint ${lib}();\n#define ${lib}_N 1\n")
  file(WRITE "${src}/targets/${lib}/${lib}.cpp" "#include \"${lib}.hpp\"\nint ${lib}() { return 1; }\n")
endforeach()
file(WRITE "${src}/targets/kernel/kernel.cpp" "#include \"kernel.hpp\"\n#include <myproj/node/node.hpp>\nint kernel() { return node_N; }\n")
file(WRITE "${src}/targets/json/CMakeLists.txt" "biga_make_lib(json STATIC NO_INSTALL)\n")
file(WRITE "${src}/targets/node/CMakeLists.txt" "biga_make_lib(node STATIC NO_INSTALL DEPS myproj::json)\n")
file(WRITE "${src}/targets/kernel/CMakeLists.txt" "biga_make_lib(kernel STATIC PRIVATE_DEPS $<COMPILE_ONLY:myproj::node>)\n")
run(OK "Not installed \\(NO_INSTALL\\) -> myproj_json, myproj_node" ${configure})
run(OK "" "${CMAKE_COMMAND}" --build "${build}")
run(OK "" "${CMAKE_COMMAND}" --install "${build}" --prefix "${WORK}/prefix")
file(WRITE "${WORK}/reader/main.cpp" "#include <myproj/kernel/kernel.hpp>\nint main() { return kernel() - 1; }\n")
file(READ "${WORK}/reader/CMakeLists.txt" reader)
string(REPLACE "myproj::wolv" "myproj::kernel" reader "${reader}")
file(WRITE "${WORK}/reader/CMakeLists.txt" "${reader}")
run(OK "" "${CMAKE_COMMAND}" -S "${WORK}/reader" -B "${WORK}/reader/build" -G Ninja "-DCMAKE_PREFIX_PATH=${WORK}/prefix")
run(OK "" "${CMAKE_COMMAND}" --build "${WORK}/reader/build")
file(WRITE "${src}/targets/node/CMakeLists.txt" "biga_make_lib(node STATIC DEPS myproj::json)\n")
file(WRITE "${src}/targets/kernel/CMakeLists.txt" "biga_make_lib(kernel STATIC PRIVATE_DEPS myproj::node)\n")
run(FAIL "myproj_json .* is NO_INSTALL, but installed targets need it \\(myproj_(kernel -> myproj_)?node -> myproj_json\\)" ${configure})

# A .qrc is compiled as a .cpp is, where Qt is: a target of its name is enough here. One
# that lists a file that isn't there is left out, and said; EXCLUDE takes one out.
file(REMOVE_RECURSE "${src}/targets" "${build}")
file(WRITE "${src}/targets/CMakeLists.txt" "add_subdirectory(ui)\nget_target_property(all myproj_ui SOURCES)
list(FILTER all INCLUDE REGEX \"qrc$\")\nget_target_property(rcc myproj_ui AUTORCC)\nmessage(STATUS \"resources: \${all} \${rcc}\")\n")
file(WRITE "${src}/targets/ui/CMakeLists.txt" "biga_make_lib(ui STATIC EXCLUDE old)\nset_target_properties(\${BIGA_TARGET} PROPERTIES AUTORCC OFF)\n")
file(WRITE "${src}/targets/ui/ui.cpp" "int ui() { return 1; }\n")
file(WRITE "${src}/targets/ui/a.png" "x")
file(WRITE "${src}/targets/ui/icons.qrc" "<RCC><qresource prefix=\"/\">\n<!-- <file>gone.png</file> -->\n<file alias=\"b\"> a.png </file></qresource></RCC>\n")
file(WRITE "${src}/targets/ui/lang.qrc" "<RCC><qresource><file>a.png</file><file>es.qm</file></qresource></RCC>\n")
file(WRITE "${src}/targets/ui/old/old.qrc" "<RCC><qresource><file>none</file></qresource></RCC>\n")
run(OK "resources: OFF" ${configure})
if(out MATCHES "qrc")
  message(FATAL_ERROR "a .qrc without Qt:\n${out}")
endif()
file(READ "${src}/targets/CMakeLists.txt" targets)
file(WRITE "${src}/targets/CMakeLists.txt" "add_library(Qt6::Core INTERFACE IMPORTED)\n${targets}")
run(OK "lang[.]qrc isn't compiled: it lists es[.]qm, which isn't there.*resources: [^ ;]*/ui/icons[.]qrc OFF" ${configure})
if(out MATCHES "old[.]qrc")
  message(FATAL_ERROR "an EXCLUDEd .qrc:\n${out}")
endif()
message(STATUS "plugins and their libs, INCLUDE_PREFIX ., headers only, .qrc: checked")
