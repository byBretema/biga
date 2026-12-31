# The step's file first: biga_runtime_files(GENERATED) needs no target yet.
biga_runtime_files(GENERATED generated/greeting.txt OUTPUT_VARIABLE greeting)
biga_make_exe(app DEPS sdk::sdk dyn::dyn myproj::engine)
target_link_libraries(${BIGA_TARGET} PRIVATE ${CMAKE_DL_LIBS})
# A plain one in a dir with a target: built with it, as the generated one.
biga_runtime_files(app.cfg)
# Built with app (next to the exes, per config), installed with it.
add_custom_command(OUTPUT "${greeting}"
  COMMAND ${CMAKE_COMMAND} -E copy "${CMAKE_CURRENT_SOURCE_DIR}/greeting.in" "${greeting}"
  DEPENDS greeting.in VERBATIM)
