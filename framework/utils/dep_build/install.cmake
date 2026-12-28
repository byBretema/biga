# cmake -D SCRIPT=<cmake_install.cmake> -D CONFIG=<build type> -D CMAKE_INSTALL_PREFIX=<dir> -P
# A dep built apart (dep_store.cmake), installed as in a project's install.
cmake_minimum_required(VERSION 3.28)
include("${CMAKE_CURRENT_LIST_DIR}/../install_dep.cmake")
set(CMAKE_INSTALL_CONFIG_NAME "${CONFIG}")
__biga_dep_install_code(code "${SCRIPT}")
cmake_language(EVAL CODE "${code}")
