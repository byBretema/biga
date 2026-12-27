# A plain CMake dir, as before the move to biga (legacy_migration_*), then biga
# targets linking its libs by their <project>::<name> aliases.
biga_add_legacy(old INSTALL WRITES_SOURCES)
add_subdirectory(bigashared)
add_subdirectory(app)
