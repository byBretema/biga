include_guard(DIRECTORY)

# BIGA_TEST_SDK_DIR: the driver's install of fixtures/prebuilt_sdk.
# dyn: a DLL outside the build tree, so the app only runs if biga copies it
# next to the exe (Windows) or installs it.
if(WIN32)
  set(sdk_lib lib/sdk.lib)
  set(dyn LIB lib/dyn.lib DLL bin/dyn.dll)
elseif(APPLE)
  set(sdk_lib lib/libsdk.a)
  set(dyn LIB lib/libdyn.dylib)
else()
  set(sdk_lib lib/libsdk.a)
  set(dyn LIB lib/libdyn.so)
endif()
biga_import_prebuilt(sdk::sdk DIR "${BIGA_TEST_SDK_DIR}" LIB ${sdk_lib})
biga_import_prebuilt(dyn::dyn DIR "${BIGA_TEST_SDK_DIR}" ${dyn})
biga_import_prebuilt(missing::missing DIR sdk/missing OPTIONAL)
# Loaded at run time, linked by nothing; a dir goes as a whole. Two calls in
# a dir without a target: two targets of their own, built by `all`.
biga_runtime_files(runtime/plugin.txt)
biga_runtime_files(runtime/samples)
# The same into a subdir of bin/, a file and a dir.
biga_runtime_files(runtime/plugin.txt runtime/samples DESTINATION extra/data)
