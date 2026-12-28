biga_make_test(test_leak)
# LSan (alone, or within ASan on Linux) must report the leak.
if(CMAKE_SYSTEM_NAME STREQUAL "Linux" AND (BIGA_ENABLE_ASAN OR BIGA_ENABLE_LSAN))
  set_tests_properties(test_leak PROPERTIES PASS_REGULAR_EXPRESSION "LeakSanitizer: detected memory leaks")
endif()
