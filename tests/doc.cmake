# cmake -D TEMPLATE=<dir> -D BIGA_DIR=<dir> -D WORK=<dir> [-D BIGA=<biga>] -P doc.cmake
# biga doc: the headers of the project's own libs and nothing else, how to include them, no
# export macros; what has no comment; cmake/doxygen.cmake; no libs, no Doxygen.
# What needs Doxygen is checked where it's installed, and said.
cmake_minimum_required(VERSION 3.28)
file(REMOVE_RECURSE "${WORK}")
foreach(var BIGA_DEPS_DIR BIGA_DEPS_MIRROR)
  unset(ENV{${var}})
endforeach()
set(ENV{BIGA_DIR} "${BIGA_DIR}")
set(ENV{BIGA_DEPS_CACHE_DIR} "${WORK}/deps_cache")
set(ENV{BROWSER} "echo OPENS %s") # Python's webbrowser: a command, on Linux

function(run expected)
  execute_process(COMMAND ${ARGN} WORKING_DIRECTORY "${src}" OUTPUT_VARIABLE out ERROR_VARIABLE out RESULT_VARIABLE rc)
  if((expected STREQUAL "OK" AND rc) OR (expected STREQUAL "FAIL" AND NOT rc))
    message(FATAL_ERROR "${ARGN}: exit ${rc}:\n${out}")
  endif()
  set(out "${out}" PARENT_SCOPE)
endfunction()
function(expect text regex)
  if(NOT text MATCHES "${regex}")
    message(FATAL_ERROR "no '${regex}' in:\n${text}")
  endif()
endfunction()

# Every option of the template's file, with its #: valid CMake, none twice, none on.
file(READ "${TEMPLATE}/cmake/doxygen.cmake" options)
if(options MATCHES "(^|\n) *set\\(")
  message(FATAL_ERROR "template/cmake/doxygen.cmake sets something")
endif()
string(REGEX REPLACE "(^|\n)# set\\(" "\\1set(" options "${options}")
string(REGEX REPLACE "\n#   ([^\n]*)" "\n  \\1" options "${options}")
string(REGEX MATCHALL "\nset\\(DOXYGEN_[A-Z_0-9]+" names "${options}")
list(LENGTH names count)
list(REMOVE_DUPLICATES names)
list(LENGTH names unique)
if(count LESS 300 OR NOT count EQUAL unique)
  message(FATAL_ERROR "template/cmake/doxygen.cmake: ${count} options, ${unique} different")
endif()

# A space in the path; a biga project as a dependency, whose libs aren't ours.
file(MAKE_DIRECTORY "${WORK}/dep/projects/theirs")
file(COPY "${TEMPLATE}/" DESTINATION "${WORK}/dep")
file(READ "${WORK}/dep/CMakeLists.txt" text)
string(REPLACE "project(myproj" "project(other" text "${text}")
file(WRITE "${WORK}/dep/CMakeLists.txt" "${text}")
file(WRITE "${WORK}/dep/projects/CMakeLists.txt" "add_subdirectory(theirs)\n")
file(WRITE "${WORK}/dep/projects/theirs/CMakeLists.txt" "biga_make_lib(theirs HEADER_ONLY)\n")
file(WRITE "${WORK}/dep/projects/theirs/theirs.hpp" "#pragma once\nstruct Theirs {};\n")
foreach(args "init;-q" "add;-A" "commit;-qm;1" "tag;v1")
  execute_process(COMMAND git -c user.name=me -c user.email=me@localhost ${args}
    WORKING_DIRECTORY "${WORK}/dep" COMMAND_ERROR_IS_FATAL ANY OUTPUT_QUIET)
endforeach()

set(src "${WORK}/my app")
file(COPY "${TEMPLATE}/" DESTINATION "${src}")
file(WRITE "${src}/README.md" "# Read me first\n\nSee [the guide](docs/guide.md).\n")
file(WRITE "${src}/docs/guide.md" "# The guide\n")
file(WRITE "${src}/cmake/deps.cmake" "biga_import_dependency(other::theirs REPOSITORY \"file://${WORK}/dep\" TAG v1)\n")
file(WRITE "${src}/projects/CMakeLists.txt" "add_subdirectory(core)\nadd_subdirectory(hdr)\nadd_subdirectory(plug)\nadd_subdirectory(app)\n")
file(WRITE "${src}/projects/core/CMakeLists.txt" "biga_make_lib(core SHARED EXCLUDE detail DEPS other::theirs)\n")
file(WRITE "${src}/projects/core/shape.hpp" "#pragma once
#include <myproj/core/export.hpp>
#include <other/theirs/theirs.hpp>
namespace geo {
/// A shape.
class MYPROJ_CORE_API Shape {
public:
  /// Its area.
  int area() const;
  int sides(int max[4]) const;
};
MYPROJ_CORE_API int count(int n);
}
MYPROJ_CORE_API int loose();
")
file(WRITE "${src}/projects/core/shape.cpp" "#include \"shape.hpp\"\nstruct InSource {};
int geo::Shape::area() const { return 1; }\nint geo::Shape::sides(int*) const { return 1; }\nint geo::count(int n) { return n; }\nint loose() { return 1; }\n")
file(WRITE "${src}/projects/core/detail/secret.hpp" "#pragma once\nstruct Secret {};\n")
file(WRITE "${src}/projects/hdr/CMakeLists.txt" "biga_make_lib(hdr HEADER_ONLY)\n")
file(WRITE "${src}/projects/hdr/sub/old.hpp" "#pragma once\n/// Old.\nstruct Old {};\n")
file(WRITE "${src}/projects/plug/CMakeLists.txt" "biga_make_lib(plug MODULE)\n")
file(WRITE "${src}/projects/plug/plug.hpp" "#pragma once\nstruct Plugin {};\n")
file(WRITE "${src}/projects/plug/plug.cpp" "#include \"plug.hpp\"\n")
file(WRITE "${src}/projects/app/CMakeLists.txt" "biga_make_exe(app DEPS myproj::core)\n")
file(WRITE "${src}/projects/app/window.hpp" "#pragma once\nstruct Window {};\n")
file(WRITE "${src}/projects/app/main.cpp" "#include \"window.hpp\"\nint main() {}\n")
set(build "${src}/.build/debug")

# Without Doxygen: nothing changes, but its targets say how to get it.
run(OK "${CMAKE_COMMAND}" --preset debug -D CMAKE_DISABLE_FIND_PACKAGE_Doxygen=ON)
run(FAIL "${CMAKE_COMMAND}" --build --preset debug --target myproj_doc)
expect("${out}" "Doxygen isn't installed")
if(BIGA)
  run(FAIL ${BIGA} doc)
  expect("${out}" "Doxygen isn't installed: `sudo apt install doxygen`")
  run(FAIL ${BIGA} docs)
  expect("${out}" "`biga doc` makes your project's documentation, `biga self docs` prints biga's")
endif()
run(OK "${CMAKE_COMMAND}" --preset debug -D CMAKE_DISABLE_FIND_PACKAGE_Doxygen=OFF)

find_program(doxygen NAMES doxygen)
if(doxygen)
  # page(<out> <name regex>): the text of the pages of that name, tags off.
  function(page out regex)
    file(GLOB files "${build}/doc/html/*.html")
    list(FILTER files INCLUDE REGEX "/${regex}\\.html$")
    set(all "")
    foreach(file IN LISTS files)
      file(READ "${file}" text)
      string(REGEX REPLACE "<[^>]*>" "" text "${text}")
      string(APPEND all "${text}\n")
    endforeach()
    set(${out} "${all}" PARENT_SCOPE)
  endfunction()

  run(OK "${CMAKE_COMMAND}" --build --preset debug)
  if(EXISTS "${build}/doc")
    message(FATAL_ERROR "a plain build made the documentation")
  endif()
  run(OK "${CMAKE_COMMAND}" --build --preset debug --target myproj_doc)
  # Doxygen's warnings in a file: the console has how many.
  expect("${out}" "1 warning: [^\n]*doc/warnings.txt")
  if(out MATCHES "unable to resolve")
    message(FATAL_ERROR "the warnings are in the console:\n${out}")
  endif()
  file(READ "${build}/doc/warnings.txt" list)
  expect("${list}" "^README.md:3: warning: unable to resolve [^\n]*\n$")
  page(classes annotated)
  foreach(name Shape Old)
    expect("${classes}" "${name}")
  endforeach()
  foreach(name Secret Plugin Window InSource Theirs)
    if(classes MATCHES "${name}")
      message(FATAL_ERROR "${name} isn't of a public header:\n${classes}")
    endif()
  endforeach()
  page(shape "shape_8hpp")
  expect("${shape}" "geo::count")
  expect("${shape}" "loose")
  expect("${shape}" "#include &quot;myproj/core/shape.hpp&quot;")
  page(old "old_8hpp")
  expect("${old}" "#include &quot;myproj/hdr/sub/old.hpp&quot;")
  page(all "[^/]*[^e]") # not *_source.html
  if(all MATCHES "MYPROJ_CORE_API")
    message(FATAL_ERROR "the export macro is in the pages")
  endif()
  page(files files)
  if(files MATCHES "\\.build|my app")
    message(FATAL_ERROR "paths of this machine:\n${files}")
  endif()
  page(index index)
  expect("${index}" "Read me first")

  # What has no comment: free functions too.
  expect("${out}" "3 without documentation: ")
  if(out MATCHES "is not documented|No output formats")
    message(FATAL_ERROR "the list is in the console:\n${out}")
  endif()
  file(READ "${build}/doc/missing.txt" list)
  expect("${list}" "^projects/core/shape.hpp:10: sides\\(int max\\[4\\]\\) const [^\n]*Shape\nprojects/core/shape.hpp:12: count\\(int n\\)[^\n]*\nprojects/core/shape.hpp:14: loose\\(\\)[^\n]*\n$")

  # The project's options, more pages; a header gone, and its page.
  file(WRITE "${src}/cmake/doxygen.cmake" "set(DOXYGEN_PROJECT_BRIEF \"All about shapes\")\nset(DOXYGEN_INPUT docs)\nset(DOXYGEN_PREDEFINED OTHER=1)\nset(DOXYGEN_NOT_ONE YES)\n")
  file(REMOVE_RECURSE "${src}/projects/hdr")
  file(READ "${src}/projects/CMakeLists.txt" text)
  string(REPLACE "add_subdirectory(hdr)\n" "" text "${text}")
  file(WRITE "${src}/projects/CMakeLists.txt" "${text}")
  run(OK "${CMAKE_COMMAND}" --build --preset debug --target myproj_doc)
  # docs/guide.md is there now; of the options, only the one Doxygen doesn't have.
  file(READ "${build}/doc/warnings.txt" list)
  expect("${list}" "^cmake/doxygen.cmake: warning: Doxygen [0-9.]+ has no DOXYGEN_NOT_ONE, ignored\n$")
  page(index index)
  expect("${index}" "All about shapes")
  page(guide "[^/]*guide[^/]*")
  expect("${guide}" "The guide")
  page(old "[^/]*[oO]ld[^/]*")
  if(old)
    message(FATAL_ERROR "the page of a header that is gone is still there")
  endif()

  # All of the template's options on: what there is without them.
  file(REMOVE "${src}/cmake/doxygen.cmake")
  run(OK "${CMAKE_COMMAND}" --build --preset debug --target myproj_doc)
  file(READ "${build}/biga_doc/run/Doxyfile.web" without)
  file(WRITE "${src}/cmake/doxygen.cmake" "${options}")
  run(OK "${CMAKE_COMMAND}" --build --preset debug --target myproj_doc)
  file(READ "${build}/biga_doc/run/Doxyfile.web" with)
  foreach(name EXTRACT_ALL SHOW_HEADERFILE SHOW_INCLUDE_FILES QUIET WARN_IF_UNDOCUMENTED RECURSIVE GENERATE_LATEX MACRO_EXPANSION
      EXPAND_ONLY_PREDEF BUILTIN_STL_SUPPORT HAVE_DOT PREDEFINED STRIP_FROM_PATH OUTPUT_DIRECTORY PROJECT_NAME PROJECT_NUMBER
      WARN_LOGFILE WARN_FORMAT INPUT USE_MDFILE_AS_MAINPAGE)
    string(REGEX MATCH "\n${name} [^\n]*" a "${without}")
    string(REGEX MATCH "\n${name} [^\n]*" b "${with}")
    if(NOT a STREQUAL b)
      message(FATAL_ERROR "template/cmake/doxygen.cmake says another ${name} than biga:\n${b}\n${a}")
    endif()
  endforeach()
  file(COPY "${TEMPLATE}/cmake/doxygen.cmake" DESTINATION "${src}/cmake")

  if(BIGA)
    # The hdr lib is gone, not core's three.
    run(OK ${BIGA} doc)
    expect("${out}" "3 without documentation: [^\n]*missing.txt\n.*biga: documentation in [^\n]*index.html")
    if(out MATCHES "sides")
      message(FATAL_ERROR "the list is in the console:\n${out}")
    endif()
    run(OK ${BIGA} doc --show)
    expect("${out}" "Without documentation:\n\nprojects/core/shape.hpp\n    10  sides[^\n]*\n    12  count[^\n]*\n    14  loose[^\n]*\n\nWarnings:\n\nREADME.md\n     3  unable to resolve [^\n]*\n\nbiga: documentation")
    # A run that fails shows them too.
    file(APPEND "${src}/cmake/doxygen.cmake" "set(DOXYGEN_WARN_AS_ERROR FAIL_ON_WARNINGS)\n")
    run(FAIL ${BIGA} doc --show)
    expect("${out}" "Doxygen failed")
    expect("${out}" "Warnings:\n\nREADME.md\n     3  unable")
    # All documented, no warnings: nothing to say, and no list of before.
    file(WRITE "${src}/README.md" "# Read me first\n")
    file(RENAME "${src}/projects/core" "${src}/projects/core_kept")
    file(MAKE_DIRECTORY "${src}/projects/core")
    file(WRITE "${src}/projects/core/CMakeLists.txt" "biga_make_lib(core HEADER_ONLY)\n")
    file(WRITE "${src}/projects/core/fine.hpp" "#pragma once\n/// Fine.\nstruct Fine {};\n")
    run(OK ${BIGA} doc --show)
    if(out MATCHES "without documentation|arnings?:" OR EXISTS "${build}/doc/missing.txt" OR EXISTS "${build}/doc/warnings.txt")
      message(FATAL_ERROR "nothing to say, but:\n${out}")
    endif()
    file(REMOVE_RECURSE "${src}/projects/core")
    file(RENAME "${src}/projects/core_kept" "${src}/projects/core")
    if(CMAKE_HOST_SYSTEM_NAME STREQUAL "Linux")
      run(OK ${BIGA} doc --open)
      expect("${out}" "OPENS file://[^\n]*/my%20app/[^\n]*index.html")
    endif()
  endif()
endif()

# No libs: no target, and biga says so. A lib named doc: the target has another name.
file(WRITE "${src}/projects/CMakeLists.txt" "add_subdirectory(app)\n")
file(WRITE "${src}/projects/app/CMakeLists.txt" "biga_make_exe(app)\n")
run(OK "${CMAKE_COMMAND}" --preset debug)
run(FAIL "${CMAKE_COMMAND}" --build --preset debug --target myproj_doc)
if(BIGA)
  run(FAIL ${BIGA} doc)
  expect("${out}" "no libraries to document")
endif()
file(WRITE "${src}/projects/CMakeLists.txt" "add_subdirectory(doc)\n")
file(WRITE "${src}/projects/doc/CMakeLists.txt" "biga_make_lib(doc HEADER_ONLY)\n")
file(WRITE "${src}/projects/doc/doc.hpp" "#pragma once\n")
run(OK "${CMAKE_COMMAND}" --preset debug)

if(doxygen)
  message(STATUS "biga doc: checked")
else()
  message(STATUS "biga doc: checked, but the web: Doxygen isn't installed")
endif()
