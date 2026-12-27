# C++ standard of own targets: set(BIGA_CXX_STANDARD <n>) before biga_post_project().
# A compile feature, so installed libs carry it to consumers.
if(NOT DEFINED BIGA_CXX_STANDARD)
  set(BIGA_CXX_STANDARD 23)
endif()
set(__biga_cxx_std cxx_std_${BIGA_CXX_STANDARD})

if(NOT __biga_cxx_std IN_LIST CMAKE_CXX_COMPILE_FEATURES)
  biga_log_fatal("${CMAKE_CXX_COMPILER_ID} ${CMAKE_CXX_COMPILER_VERSION} has no C++${BIGA_CXX_STANDARD} support (BIGA_CXX_STANDARD)")
endif()
biga_log_status("C++ standard     -> ${BIGA_CXX_STANDARD}")
