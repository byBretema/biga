biga_make_exe(tool DEPS lib::shl)
# Checked by nested_biga_tsan_lock: BIGA_TARGET names the exe nested too (lib_tool).
set_target_properties(${BIGA_TARGET} PROPERTIES biga_fixture_marked ON)
# <project>::<name> names the exe and a lib in a step's DEPENDS and generator
# expressions, nested too (real names: tool, lib_tool). Not run: under MSan
# the uninstrumented standard library reports.
add_custom_command(OUTPUT tool_ran.txt
  COMMAND ${CMAKE_COMMAND} -E echo "$<TARGET_FILE:lib::tool> $<TARGET_FILE_DIR:lib::shl>" > tool_ran.txt
  DEPENDS lib::tool lib::shl)
add_custom_target(lib_tool_ran ALL DEPENDS tool_ran.txt)
