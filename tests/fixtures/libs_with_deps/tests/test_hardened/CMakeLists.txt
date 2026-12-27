biga_make_test(test_hardened)
# Where biga must harden, worked out here apart from biga's own logic: on Linux,
# fortify in optimized builds without sanitizers, STL assertions in Debug (or
# with stl_assertions). Elsewhere the test is skipped.
set(on 0)
if(CMAKE_SYSTEM_NAME STREQUAL "Linux" AND BIGA_ENABLE_HARDENING)
  set(on 1)
endif()
set(sanitized 0)
if(BIGA_ENABLE_ASAN OR BIGA_ENABLE_UBSAN OR BIGA_ENABLE_TSAN OR BIGA_ENABLE_MSAN OR BIGA_ENABLE_LSAN)
  set(sanitized 1)
endif()
target_compile_definitions(test_hardened PRIVATE
  "EXPECT_FORTIFY=$<AND:${on},$<NOT:${sanitized}>,$<CONFIG:Release,RelWithDebInfo>>"
  "EXPECT_STL=$<AND:${on},$<OR:$<CONFIG:Debug>,$<BOOL:${BIGA_ENABLE_STL_ASSERTIONS}>>>")
set_tests_properties(test_hardened PROPERTIES SKIP_RETURN_CODE 77)
