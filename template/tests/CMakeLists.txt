# Each source file here is a test of its own (test_<stem>), linking DEPS
# (biga_make_tests(DEPS <project>::<lib> ...)); common/ is shared by them; biga new
# <name> --test writes one. A test needing other deps gets its own dir
# (biga_make_test), with its add_subdirectory(<name>) below.
biga_make_tests()
