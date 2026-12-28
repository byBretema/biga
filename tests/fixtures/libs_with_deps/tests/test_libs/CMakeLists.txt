# Not with MSan: fmt isn't instrumented, so what it writes reads as uninitialized.
if(NOT BIGA_ENABLE_MSAN)
  biga_make_test(test_libs DEPS lib::hdr lib::shl lib::stat)
endif()
