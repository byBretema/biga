biga_make_test(test_uninit)
if(BIGA_ENABLE_MSAN)
  set_tests_properties(test_uninit PROPERTIES PASS_REGULAR_EXPRESSION "MemorySanitizer: use-of-uninitialized-value")
endif()
