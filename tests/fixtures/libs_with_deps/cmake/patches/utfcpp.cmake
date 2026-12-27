# Trivial patch exercising the PATCH path; checked by tests/test_patch. The
# fetch-named variable still works (utfcpp_cache.cmake uses BIGA_DEP_SOURCE_DIR).
file(APPEND "${nemtrif_utfcpp_SOURCE_DIR}/source/utf8.h" "\n#define BIGA_PATCHED_UTFCPP 1\n")
# A script's variables are its own: biga's fetch (which renames its tmp dir
# once the patches ran) and the next script (utfcpp_cache.cmake) don't see them.
set(tmp "${BIGA_DEP_SOURCE_DIR}/not_biga_tmp")
set(biga_fixture_first_patch ON)
