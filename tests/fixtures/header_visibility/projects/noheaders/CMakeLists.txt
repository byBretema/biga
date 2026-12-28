# No headers, and a file name of its own: the configure log must show it.
# LTO ON: a STATIC lib left in the build may have it.
biga_make_lib(noheaders STATIC LTO ON NO_INSTALL)
set_target_properties(${BIGA_TARGET} PROPERTIES PREFIX "")
