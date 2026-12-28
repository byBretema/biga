# An exe with a module unit of its own (PRIVATE), importing the libs' too.
biga_make_exe(app DEPS myproj::shapes myproj::plain)
