cmake_minimum_required(VERSION 3.28)

find_package(biga REQUIRED CONFIG PATHS "${CMAKE_CURRENT_LIST_DIR}/../../../framework" NO_DEFAULT_PATH)
biga_pre_project(${DECLARED})
project(biga_version_declared NONE)
