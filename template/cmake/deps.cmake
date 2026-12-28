# Third-party dependencies: one biga_import_dependency() block each, then list them
# in a target's DEPS. `biga add <org>/<repo>` writes one. All keywords: `biga self docs dependencies`.
#
# biga_import_dependency(fmt::fmt
#   GITHUB      fmtlib/fmt
#   TAG         11.1.4
#   OPTIONS     FMT_INSTALL=ON FMT_TEST=OFF FMT_DOC=OFF FMT_DEBUG_POSTFIX=
# )
#
# System libraries (Qt, Boost; vcpkg, Conan): found, not fetched, then listed
# in DEPS by their own target's name:
# biga_find_dependency(Qt6::Widgets VERSION 6.5 COMPONENTS Widgets)

include_guard(DIRECTORY)
