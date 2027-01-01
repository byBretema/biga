# The project's own hardening flags win over biga's, and the rest of biga's stay.
# -D BIGA_DIR=<framework> -D WORK=<dir> -D CXX=<compiler> -D "ARGS=<configure args>"

file(REMOVE_RECURSE "${WORK}")
file(WRITE "${WORK}/targets/app/main.cpp" "int main() {}\n")
file(WRITE "${WORK}/targets/app/CMakeLists.txt" "biga_make_exe(app)\n")
file(WRITE "${WORK}/CMakeLists.txt" "cmake_minimum_required(VERSION 3.28)
find_package(biga REQUIRED CONFIG PATHS \"${BIGA_DIR}\" NO_DEFAULT_PATH)
biga_pre_project(BIGA_VERSION 0.20)
project(own CXX)
set(CMAKE_EXPORT_COMPILE_COMMANDS ON)
biga_post_project()
add_compile_options(\${OWN})
add_compile_definitions(\${OWN_DEFINITIONS})
add_subdirectory(targets/app)
")

# The app's compile command in `command`, the configure log in `log`.
function(configure)
  execute_process(COMMAND ${CMAKE_COMMAND} --fresh -G Ninja -S "${WORK}" -B "${WORK}/build" ${ARGS}
    -D "CMAKE_CXX_COMPILER=${CXX}" -D CMAKE_BUILD_TYPE=Release ${ARGN}
    OUTPUT_VARIABLE log ERROR_VARIABLE log COMMAND_ERROR_IS_FATAL ANY)
  file(READ "${WORK}/build/compile_commands.json" json)
  string(JSON command GET "${json}" 0 command)
  set(command "${command}" PARENT_SCOPE)
  set(log "${log}" PARENT_SCOPE)
endfunction()

# `text` has the regex; with NOT, it hasn't.
function(expect text regex)
  if(ARGN STREQUAL "NOT")
    if("${${text}}" MATCHES "${regex}")
      message(FATAL_ERROR "${text} has '${regex}': ${${text}}")
    endif()
  elseif(NOT "${${text}}" MATCHES "${regex}")
    message(FATAL_ERROR "${text} hasn't '${regex}': ${${text}}")
  endif()
endfunction()

configure()
expect(command "-fstack-protector-strong")
expect(command "-D_FORTIFY_SOURCE=")
expect(log "the project's" NOT)

# An option: it goes after biga's, which the compiler then ignores.
configure(-D OWN=-fstack-protector-all)
expect(command "-fstack-protector-strong .*-fstack-protector-all")
expect(command "-D_FORTIFY_SOURCE=")
expect(log "Hardening -> the project's -fstack-protector-all, over biga's")

# In the flags, before every option: biga's isn't there.
configure(-D CMAKE_CXX_FLAGS=-fno-stack-protector)
expect(command "-fno-stack-protector")
expect(command "-fstack-protector-strong" NOT)
expect(log "Hardening -> the project's -fno-stack-protector, over biga's")

# A definition of its own, whatever its value.
configure(-D OWN_DEFINITIONS=_FORTIFY_SOURCE=1)
expect(command "-D_FORTIFY_SOURCE=1")
expect(command "-D_FORTIFY_SOURCE=[23]" NOT)
expect(command "-fstack-protector-strong")

message(STATUS "the project's own hardening flags win")
