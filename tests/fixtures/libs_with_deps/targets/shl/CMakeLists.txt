biga_make_lib(shl SHARED PRIVATE_DEPS fmt::fmt)
target_compile_definitions(${BIGA_TARGET} PRIVATE SHL_PRIVATE)
