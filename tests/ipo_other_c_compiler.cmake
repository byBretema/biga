# cmake -D BIGA_DIR=<dir> -D WORK=<dir> -D CXX=<compiler> -D BIGA_VERSION=<x.y> -P ipo_other_c_compiler.cmake
# A C compiler of <CXX>'s version in another dir that refuses -flto: biga probes
# LTO with it too (configs/defaults.cmake) and turns LTO off.
cmake_minimum_required(VERSION 3.28)
string(REPLACE "clang++" "clang" cc "${CXX}")
string(REPLACE "g++" "gcc" cc "${cc}")
string(REPLACE "c++" "cc" cc "${cc}")
file(WRITE "${WORK}/cc" "#!/bin/sh\nfor a in \"$@\"; do case \"$a\" in -flto*) exit 1;; esac; done\nexec \"${cc}\" \"$@\"\n")
file(CHMOD "${WORK}/cc" PERMISSIONS OWNER_READ OWNER_WRITE OWNER_EXECUTE)
file(WRITE "${WORK}/CMakeLists.txt" "cmake_minimum_required(VERSION 3.28)
find_package(biga REQUIRED CONFIG PATHS \"${BIGA_DIR}\" NO_DEFAULT_PATH)
biga_pre_project(BIGA_VERSION ${BIGA_VERSION})
project(ipo C CXX)
biga_post_project()
")
execute_process(COMMAND ${CMAKE_COMMAND} --fresh -S "${WORK}" -B "${WORK}/build" -G Ninja -D CMAKE_BUILD_TYPE=Release
  -D "CMAKE_C_COMPILER=${WORK}/cc" -D "CMAKE_CXX_COMPILER=${CXX}" -D BIGA_DEPS_LOCK= COMMAND_ERROR_IS_FATAL ANY)
