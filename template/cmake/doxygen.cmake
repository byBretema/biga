# What `biga doc` passes to Doxygen: all its options, each with the value it has now.
# To change one, take the # off its line and write the value; none has to be here.
# Lists are values with spaces between them: set(DOXYGEN_IMAGE_PATH docs/img assets).
# One that the installed Doxygen doesn't have is ignored, and `biga doc` says so. These are 1.18's.
# In full: https://www.doxygen.nl/manual/config.html


# --- What biga changes from Doxygen's own ---

# Knows the standard library's classes: std::vector<Foo> uses Foo (Doxygen's: NO)
# set(DOXYGEN_BUILTIN_STL_SUPPORT YES)

# What has no comment is shown too: a web that is useful from the first day (Doxygen's: NO)
# set(DOXYGEN_EXTRACT_ALL YES)

# The first sentence of a /// or /** comment is what the lists show, without @brief (Doxygen's: NO)
# set(DOXYGEN_JAVADOC_AUTOBRIEF YES)

# The same for //! and /*! (Doxygen's: NO)
# set(DOXYGEN_QT_AUTOBRIEF YES)

# The #include on a class's page: Doxygen can't tell the path to include it by, which is on the header's own page (Doxygen's: YES)
# set(DOXYGEN_SHOW_HEADERFILE NO)

# What each file includes (Doxygen's: YES)
# set(DOXYGEN_SHOW_INCLUDE_FILES NO)

# Doxygen doesn't say each step, so its warnings are seen (Doxygen's: NO)
# set(DOXYGEN_QUIET YES)

# Warn of what has no comment (without EXTRACT_ALL): `biga doc` lists it, in a file (Doxygen's: YES)
# set(DOXYGEN_WARN_IF_UNDOCUMENTED NO)

# The subdirectories of those in INPUT too (Doxygen's: NO)
# set(DOXYGEN_RECURSIVE YES)

# LaTeX, to make a PDF (Doxygen's: YES)
# set(DOXYGEN_GENERATE_LATEX NO)

# Replace macros by what they are: the export macros of the libraries, by nothing (Doxygen's: NO)
# set(DOXYGEN_MACRO_EXPANSION YES)

# Only those in PREDEFINED and EXPAND_AS_DEFINED (Doxygen's: NO)
# set(DOXYGEN_EXPAND_ONLY_PREDEF YES)

# CSS files added to Doxygen's. biga.css is biga's look: add yours after it to change
# something, as another color with `html:root { --accent: var(--ctp-red); }`. "" is Doxygen's look
# set(DOXYGEN_HTML_EXTRA_STYLESHEET biga.css)

# LIGHT, DARK, AUTO_LIGHT or AUTO_DARK (the system's, else that one) or TOGGLE (a button) (Doxygen's: AUTO_LIGHT)
# set(DOXYGEN_HTML_COLORSTYLE TOGGLE)

# Diagrams of Graphviz (HAVE_DOT): only svg has biga's look. png, jpg, gif... (Doxygen's: png)
# set(DOXYGEN_DOT_IMAGE_FORMAT svg)

# Look of their boxes, as dot attributes (Doxygen's: "shape=box,height=0.2,width=0.4")
# set(DOXYGEN_DOT_NODE_ATTR "shape=box,height=0.35,width=0.6")


# --- Project ---

# Encoding of these values
# set(DOXYGEN_DOXYFILE_ENCODING UTF-8)

# Name on every page
# set(DOXYGEN_PROJECT_NAME "${PROJECT_NAME}")

# Version, next to the name
# set(DOXYGEN_PROJECT_NUMBER "${PROJECT_VERSION}")

# One line under the name
# set(DOXYGEN_PROJECT_BRIEF "${PROJECT_DESCRIPTION}")

# Image next to the name, at most 55 pixels high
# set(DOXYGEN_PROJECT_LOGO "")

# Icon of the browser's tab
# set(DOXYGEN_PROJECT_ICON "")

# Where everything is written: a relative path is from the project's root
# set(DOXYGEN_OUTPUT_DIRECTORY "${CMAKE_BINARY_DIR}/doc")

# Spread the pages over subdirectories: for thousands of them
# set(DOXYGEN_CREATE_SUBDIRS NO)

# How many subdirectories: from 0 (16) to 8 (4096) (with CREATE_SUBDIRS)
# set(DOXYGEN_CREATE_SUBDIRS_LEVEL 8)

# Accents and other non-ASCII characters in the names of the pages
# set(DOXYGEN_ALLOW_UNICODE_NAMES NO)

# Language of Doxygen's own texts: English, Spanish, German, French...
# set(DOXYGEN_OUTPUT_LANGUAGE English)

# Brief descriptions in the lists of members
# set(DOXYGEN_BRIEF_MEMBER_DESC YES)

# The brief description again at the start of the detailed one
# set(DOXYGEN_REPEAT_BRIEF YES)

# Openings that are cut from brief descriptions in lists
# set(DOXYGEN_ABBREVIATE_BRIEF
#   "The $name class" "The $name widget" "The $name file" is provides specifies contains
#   represents a an the)

# A detailed section even if there's only a brief description
# set(DOXYGEN_ALWAYS_DETAILED_SEC NO)

# Inherited members listed as the class's own
# set(DOXYGEN_INLINE_INHERITED_MEMB NO)

# Paths of the files, not only their names
# set(DOXYGEN_FULL_PATH_NAMES YES)

# Start of the paths that isn't shown
# set(DOXYGEN_STRIP_FROM_PATH "${PROJECT_SOURCE_DIR}/projects" "${PROJECT_SOURCE_DIR}")

# Start of the paths that isn't shown in a class's #include (with SHOW_HEADERFILE)
# set(DOXYGEN_STRIP_FROM_INC_PATH "")

# Short names for the pages, that don't say what they are
# set(DOXYGEN_SHORT_NAMES NO)

# A /******* line starts a comment for Doxygen too
# set(DOXYGEN_JAVADOC_BANNER NO)

# Several lines of /// are a brief description, not a detailed one
# set(DOXYGEN_MULTILINE_CPP_IS_BRIEF NO)

# Python's docstrings are shown as they are written
# set(DOXYGEN_PYTHON_DOCSTRING YES)

# A member without a comment takes that of the one it overrides
# set(DOXYGEN_INHERIT_DOCS YES)

# A page for each member
# set(DOXYGEN_SEPARATE_MEMBER_PAGES NO)

# Spaces that a tab is worth in code: 1 to 16
# set(DOXYGEN_TAB_SIZE 4)

# Commands of your own: "note{1}=@par Note: ^^ \\1"
# set(DOXYGEN_ALIASES "")

# Words the pages for C: no classes, data structures
# set(DOXYGEN_OPTIMIZE_OUTPUT_FOR_C NO)

# Words the pages for Java or Python
# set(DOXYGEN_OPTIMIZE_OUTPUT_JAVA NO)

# Words the pages for Fortran
# set(DOXYGEN_OPTIMIZE_FOR_FORTRAN NO)

# Words the pages for VHDL
# set(DOXYGEN_OPTIMIZE_OUTPUT_VHDL NO)

# Words the pages for Slice
# set(DOXYGEN_OPTIMIZE_OUTPUT_SLICE NO)

# Language of an extension Doxygen doesn't know: inc=C++
# set(DOXYGEN_EXTENSION_MAPPING "")

# Markdown in the comments
# set(DOXYGEN_MARKDOWN_SUPPORT YES)

# Backticks as in Markdown, also when a quote ends them
# set(DOXYGEN_MARKDOWN_STRICT YES)

# Levels of heading in the table of contents of a Markdown page: 0 to 99
# set(DOXYGEN_TOC_INCLUDE_HEADINGS 6)

# Anchors of Markdown headings: DOXYGEN (autotoc_md<n>) or GITHUB (the heading's text)
# set(DOXYGEN_MARKDOWN_ID_STYLE DOXYGEN)

# Names of classes and functions in a comment become links
# set(DOXYGEN_AUTOLINK_SUPPORT YES)

# Names that don't become links
# set(DOXYGEN_AUTOLINK_IGNORE_WORDS "")

# Microsoft's C++/CLI
# set(DOXYGEN_CPP_CLI_SUPPORT NO)

# SIP sources (Python bindings)
# set(DOXYGEN_SIP_SUPPORT NO)

# In Microsoft's IDL, get and set methods become a property
# set(DOXYGEN_IDL_PROPERTY_SUPPORT YES)

# The comment of a group's first member is for all that have none
# set(DOXYGEN_DISTRIBUTE_GROUP_DOC NO)

# Classes inside one that is in a group are in it too
# set(DOXYGEN_GROUP_NESTED_COMPOUNDS NO)

# Public members of one type in subgroups (@name)
# set(DOXYGEN_SUBGROUPING YES)

# Classes of a group in its page, not in theirs
# set(DOXYGEN_INLINE_GROUPED_CLASSES NO)

# Structs with only public data in the page of their file or namespace
# set(DOXYGEN_INLINE_SIMPLE_STRUCTS NO)

# typedef struct A {...} B is shown as B
# set(DOXYGEN_TYPEDEF_HIDES_STRUCT NO)

# Cache of names: 0 to 9; higher is faster with large projects and uses more memory
# set(DOXYGEN_LOOKUP_CACHE_SIZE 0)

# Threads: 0 is one per core, 32 at most
# set(DOXYGEN_NUM_PROC_THREADS 1)

# Date on each page: NO, YES, DATE or DATETIME; the pages change each time
# set(DOXYGEN_TIMESTAMP NO)


# --- What is shown ---

# Private members
# set(DOXYGEN_EXTRACT_PRIVATE NO)

# Private virtual functions
# set(DOXYGEN_EXTRACT_PRIV_VIRTUAL NO)

# Members with package or internal scope (Java, C#)
# set(DOXYGEN_EXTRACT_PACKAGE NO)

# Static functions and variables of a file
# set(DOXYGEN_EXTRACT_STATIC NO)

# Classes defined in a source file, not only in headers
# set(DOXYGEN_EXTRACT_LOCAL_CLASSES YES)

# Methods in Objective-C implementations that aren't in the interface
# set(DOXYGEN_EXTRACT_LOCAL_METHODS NO)

# What is in anonymous namespaces
# set(DOXYGEN_EXTRACT_ANON_NSPACES NO)

# A parameter without a name in the declaration takes the definition's
# set(DOXYGEN_RESOLVE_UNNAMED_PARAMS YES)

# Hide members without a comment (without EXTRACT_ALL)
# set(DOXYGEN_HIDE_UNDOC_MEMBERS NO)

# Hide classes without a comment (without EXTRACT_ALL)
# set(DOXYGEN_HIDE_UNDOC_CLASSES NO)

# Hide namespaces without a comment (without EXTRACT_ALL)
# set(DOXYGEN_HIDE_UNDOC_NAMESPACES YES)

# Hide friend declarations
# set(DOXYGEN_HIDE_FRIEND_COMPOUNDS NO)

# Hide comments that are inside a function's body
# set(DOXYGEN_HIDE_IN_BODY_DOCS NO)

# Text after @internal
# set(DOXYGEN_INTERNAL_DOCS NO)

# Pages' names that differ only in case: SYSTEM (what the disk allows), YES or NO
# set(DOXYGEN_CASE_SENSE_NAMES SYSTEM)

# Hide the class or namespace before a member's name
# set(DOXYGEN_HIDE_SCOPE_NAMES NO)

# Leave "Class Reference" out of the titles
# set(DOXYGEN_HIDE_COMPOUND_REFERENCE NO)

# For each member of a group, the file to include
# set(DOXYGEN_SHOW_GROUPED_MEMB_INC NO)

# #include "x", not <x>
# set(DOXYGEN_FORCE_LOCAL_INCLUDES NO)

# Says which functions are inline
# set(DOXYGEN_INLINE_INFO YES)

# Members' documentation by name, not in the order of the source
# set(DOXYGEN_SORT_MEMBER_DOCS YES)

# Brief descriptions by name too
# set(DOXYGEN_SORT_BRIEF_DOCS NO)

# Constructors and destructors first (with SORT_BRIEF_DOCS or SORT_MEMBER_DOCS)
# set(DOXYGEN_SORT_MEMBERS_CTORS_1ST NO)

# Groups by name, not in the order they are defined
# set(DOXYGEN_SORT_GROUP_NAMES NO)

# Classes by full name, with their namespace
# set(DOXYGEN_SORT_BY_SCOPE_NAME NO)

# A definition whose types aren't exactly the declaration's isn't matched to it
# set(DOXYGEN_STRICT_PROTO_MATCHING NO)

# Page of the @todo comments
# set(DOXYGEN_GENERATE_TODOLIST YES)

# Page of the @test comments
# set(DOXYGEN_GENERATE_TESTLIST YES)

# Page of the @bug comments
# set(DOXYGEN_GENERATE_BUGLIST YES)

# Page of the @deprecated comments
# set(DOXYGEN_GENERATE_DEPRECATEDLIST YES)

# Page of the @requirement comments
# set(DOXYGEN_GENERATE_REQUIREMENTS YES)

# What satisfies and verifies each requirement: YES, NO, UNSATISFIED_ONLY or UNVERIFIED_ONLY
# set(DOXYGEN_REQ_TRACEABILITY_INFO YES)

# Names whose @if <name> ... @endif text is shown
# set(DOXYGEN_ENABLED_SECTIONS "")

# Longest value of a variable or macro that is shown, in lines: 0 to 10000
# set(DOXYGEN_MAX_INITIALIZER_LINES 30)

# Files a class comes from, at the end of its page
# set(DOXYGEN_SHOW_USED_FILES YES)

# The pages of the files
# set(DOXYGEN_SHOW_FILES YES)

# The pages of the namespaces
# set(DOXYGEN_SHOW_NAMESPACES YES)

# Command that prints the version of the file it's given
# set(DOXYGEN_FILE_VERSION_FILTER "")

# What each page has and in which order: `doxygen -l` writes one to change
# set(DOXYGEN_LAYOUT_FILE "")

# BibTeX files for @cite
# set(DOXYGEN_CITE_BIB_FILES "")

# Directories to look in for latex and the like, before the PATH
# set(DOXYGEN_EXTERNAL_TOOL_PATH "")


# --- Warnings and messages ---

# Warnings at all
# set(DOXYGEN_WARNINGS YES)

# Warn of mistakes in comments: a @param that doesn't exist
# set(DOXYGEN_WARN_IF_DOC_ERROR YES)

# Warn when some parameters are documented and others aren't
# set(DOXYGEN_WARN_IF_INCOMPLETE_DOC YES)

# Warn when a documented function doesn't document its parameters or its result
# set(DOXYGEN_WARN_NO_PARAMDOC NO)

# Warn of the values without a comment of a documented enum
# set(DOXYGEN_WARN_IF_UNDOC_ENUM_VAL NO)

# Warn of mistakes in LAYOUT_FILE
# set(DOXYGEN_WARN_LAYOUT_FILE YES)

# Warnings make it fail: NO, YES (at the first), FAIL_ON_WARNINGS (at the end) or FAIL_ON_WARNINGS_PRINT
# set(DOXYGEN_WARN_AS_ERROR NO)

# How a warning is written
# set(DOXYGEN_WARN_FORMAT "$file:$line: $text")

# How a warning names another place
# set(DOXYGEN_WARN_LINE_FORMAT "at line $line of file $file")

# Another file for the warnings: a relative path is from the project's root
# set(DOXYGEN_WARN_LOGFILE "")


# --- Files that are read ---

# More files and directories to read, besides the headers of the libraries: "docs" adds its Markdown pages
# set(DOXYGEN_INPUT "")

# Encoding of the files
# set(DOXYGEN_INPUT_ENCODING UTF-8)

# Encoding of some of them: *.h=ISO-8859-1
# set(DOXYGEN_INPUT_FILE_ENCODING "")

# Which files are read in the directories of INPUT
# set(DOXYGEN_FILE_PATTERNS
#   *.c *.cc *.cxx *.cxxm *.cpp *.cppm *.ccm *.c++ *.c++m *.java *.ii *.ixx *.ipp *.i++ *.inl
#   *.idl *.ddl *.odl *.h *.hh *.hxx *.hpp *.h++ *.l *.cs *.d *.php *.php4 *.php5 *.phtml *.inc
#   *.m *.markdown *.md *.mm *.dox *.py *.pyw *.f90 *.f95 *.f03 *.f08 *.f18 *.f *.for *.vhd
#   *.vhdl *.ucf *.qsf *.ice)

# Files and directories left out: to leave out a library's headers, EXCLUDE in its biga_make_lib
# set(DOXYGEN_EXCLUDE "")

# Leave out symbolic links
# set(DOXYGEN_EXCLUDE_SYMLINKS NO)

# Left out by pattern, on the full path: */internal/*
# set(DOXYGEN_EXCLUDE_PATTERNS "")

# Names left out: *::detail::*
# set(DOXYGEN_EXCLUDE_SYMBOLS "")

# Where @include and @example look for files: "examples"
# set(DOXYGEN_EXAMPLE_PATH "")

# Which files there are examples
# set(DOXYGEN_EXAMPLE_PATTERNS *)

# In its subdirectories too
# set(DOXYGEN_EXAMPLE_RECURSIVE NO)

# Where @image looks for images. Those of the Markdown pages are found by their path
# set(DOXYGEN_IMAGE_PATH "")

# Command that each file goes through before it's read
# set(DOXYGEN_INPUT_FILTER "")

# The same, for some files: *.x=command
# set(DOXYGEN_FILTER_PATTERNS "")

# The filter for the code that is shown too
# set(DOXYGEN_FILTER_SOURCE_FILES NO)

# The same, for some files
# set(DOXYGEN_FILTER_SOURCE_PATTERNS "")

# Markdown file that is the main page: the README.md of the root, if there is one
# set(DOXYGEN_USE_MDFILE_AS_MAINPAGE "${PROJECT_SOURCE_DIR}/README.md")

# The README.md of a directory describes it
# set(DOXYGEN_IMPLICIT_DIR_DOCS YES)

# Column where a comment starts in fixed-form Fortran: 7 to 10000
# set(DOXYGEN_FORTRAN_COMMENT_AFTER 72)


# --- Code ---

# Pages with the code, linked from the documentation
# set(DOXYGEN_SOURCE_BROWSER NO)

# The body of each function in its documentation
# set(DOXYGEN_INLINE_SOURCES NO)

# Leave Doxygen's comments out of the code that is shown
# set(DOXYGEN_STRIP_CODE_COMMENTS YES)

# For each function, those that call it
# set(DOXYGEN_REFERENCED_BY_RELATION NO)

# For each function, what it calls
# set(DOXYGEN_REFERENCES_RELATION NO)

# Those links go to the code, not to the documentation
# set(DOXYGEN_REFERENCES_LINK_SOURCE YES)

# In the code, a name shows its description under the mouse (with SOURCE_BROWSER)
# set(DOXYGEN_SOURCE_TOOLTIPS YES)

# The code's pages made by GNU Global's htags (with SOURCE_BROWSER)
# set(DOXYGEN_USE_HTAGS NO)

# A copy of each header, linked from its classes
# set(DOXYGEN_VERBATIM_HEADERS YES)


# --- Index of classes ---

# Index of classes by name
# set(DOXYGEN_ALPHABETICAL_INDEX YES)

# Start of the names that the index ignores: Q
# set(DOXYGEN_IGNORE_PREFIX "")


# --- Web (HTML) ---

# The web
# set(DOXYGEN_GENERATE_HTML YES)

# Its directory, in OUTPUT_DIRECTORY
# set(DOXYGEN_HTML_OUTPUT html)

# Extension of its pages
# set(DOXYGEN_HTML_FILE_EXTENSION .html)

# Your own top of each page: `doxygen -w html` writes one to change
# set(DOXYGEN_HTML_HEADER "")

# Your own bottom of each page
# set(DOXYGEN_HTML_FOOTER "")

# Your own CSS in place of Doxygen's: better HTML_EXTRA_STYLESHEET
# set(DOXYGEN_HTML_STYLESHEET "")


# Files copied into the web
# set(DOXYGEN_HTML_EXTRA_FILES "")

# Colour, in degrees of the wheel: 0 red, 120 green, 220 blue
# set(DOXYGEN_HTML_COLORSTYLE_HUE 220)

# How strong the colour is: 0 (grey) to 255
# set(DOXYGEN_HTML_COLORSTYLE_SAT 100)

# How bright it is: 40 to 240, higher is darker
# set(DOXYGEN_HTML_COLORSTYLE_GAMMA 80)

# Menus that open, with JavaScript
# set(DOXYGEN_HTML_DYNAMIC_MENUS YES)

# Sections that fold, diagrams among them
# set(DOXYGEN_HTML_DYNAMIC_SECTIONS NO)

# Functions and classes fold in the code
# set(DOXYGEN_HTML_CODE_FOLDING YES)

# A button that copies each piece of code
# set(DOXYGEN_HTML_COPY_CLIPBOARD YES)

# Name to keep the reader's settings apart from other projects'
# set(DOXYGEN_HTML_PROJECT_COOKIE "")

# Most entries of a tree that are open at first: 1 to 9999, 0 for all
# set(DOXYGEN_HTML_INDEX_NUM_ENTRIES 100)

# Files to make a docset for Xcode (or Dash)
# set(DOXYGEN_GENERATE_DOCSET NO)

# Name of the docset's feed
# set(DOXYGEN_DOCSET_FEEDNAME "Doxygen generated docs")

# Address of the docset's feed
# set(DOXYGEN_DOCSET_FEEDURL "")

# Identifier of the docset
# set(DOXYGEN_DOCSET_BUNDLE_ID org.doxygen.Project)

# Identifier of its publisher
# set(DOXYGEN_DOCSET_PUBLISHER_ID org.doxygen.Publisher)

# Name of its publisher
# set(DOXYGEN_DOCSET_PUBLISHER_NAME Publisher)

# Files to make a Windows help file (.chm)
# set(DOXYGEN_GENERATE_HTMLHELP NO)

# Name of the .chm
# set(DOXYGEN_CHM_FILE "")

# Path of Microsoft's hhc.exe, that makes it
# set(DOXYGEN_HHC_LOCATION "")

# Its index in a file of its own (.chi)
# set(DOXYGEN_GENERATE_CHI NO)

# Encoding of its index
# set(DOXYGEN_CHM_INDEX_ENCODING "")

# Its table of contents in binary
# set(DOXYGEN_BINARY_TOC NO)

# Members of the groups in its table of contents
# set(DOXYGEN_TOC_EXPAND NO)

# Address the web will have, to write its sitemap.xml
# set(DOXYGEN_SITEMAP_URL "")

# Files to make a Qt help file (.qch)
# set(DOXYGEN_GENERATE_QHP NO)

# Name of the .qch
# set(DOXYGEN_QCH_FILE "")

# Its namespace
# set(DOXYGEN_QHP_NAMESPACE org.doxygen.Project)

# Its virtual folder
# set(DOXYGEN_QHP_VIRTUAL_FOLDER doc)

# Name of its own filter
# set(DOXYGEN_QHP_CUST_FILTER_NAME "")

# Attributes of that filter
# set(DOXYGEN_QHP_CUST_FILTER_ATTRS "")

# Attributes that this project's section matches
# set(DOXYGEN_QHP_SECT_FILTER_ATTRS "")

# Path of Qt's qhelpgenerator, that makes it
# set(DOXYGEN_QHG_LOCATION "")

# Files of an Eclipse help plugin
# set(DOXYGEN_GENERATE_ECLIPSEHELP NO)

# Identifier of that plugin
# set(DOXYGEN_ECLIPSE_DOC_ID org.doxygen.Project)

# Hide the menu at the top
# set(DOXYGEN_DISABLE_INDEX NO)

# Tree of the pages at the left
# set(DOXYGEN_GENERATE_TREEVIEW YES)

# Contents of the page at the right (with GENERATE_TREEVIEW)
# set(DOXYGEN_PAGE_OUTLINE_PANEL YES)

# The tree takes the whole height (with GENERATE_TREEVIEW, without DISABLE_INDEX)
# set(DOXYGEN_FULL_SIDEBAR NO)

# Values of an enum on each line: 0 to 20, 0 for one after another
# set(DOXYGEN_ENUM_VALUES_PER_LINE 4)

# The number of each value of an enum
# set(DOXYGEN_SHOW_ENUM_VALUES NO)

# Width of the tree at first, in pixels: 0 to 1500
# set(DOXYGEN_TREEVIEW_WIDTH 250)

# Links to other projects' documentation open in a new window
# set(DOXYGEN_EXT_LINKS_IN_WINDOW NO)

# Email addresses written so that robots don't read them
# set(DOXYGEN_OBFUSCATE_EMAILS YES)

# Formulas as png or svg
# set(DOXYGEN_HTML_FORMULA_FORMAT png)

# Size of the text of formulas: 8 to 50
# set(DOXYGEN_FORMULA_FONTSIZE 10)

# File of LaTeX \newcommand for the formulas
# set(DOXYGEN_FORMULA_MACROFILE "")

# Formulas drawn by the browser, without LaTeX here
# set(DOXYGEN_USE_MATHJAX NO)

# MathJax_2, MathJax_3 or MathJax_4 (with USE_MATHJAX)
# set(DOXYGEN_MATHJAX_VERSION MathJax_2)

# How it draws: HTML-CSS, NativeMML or SVG; chtml or SVG from version 3 (with USE_MATHJAX)
# set(DOXYGEN_MATHJAX_FORMAT HTML-CSS)

# Where MathJax is: its public address if empty (with USE_MATHJAX)
# set(DOXYGEN_MATHJAX_RELPATH "")

# MathJax extensions to load (with USE_MATHJAX)
# set(DOXYGEN_MATHJAX_EXTENSIONS "")

# JavaScript that sets MathJax up (with USE_MATHJAX)
# set(DOXYGEN_MATHJAX_CODEFILE "")

# Search box
# set(DOXYGEN_SEARCHENGINE YES)

# The search runs in a web server with PHP: for very large projects
# set(DOXYGEN_SERVER_BASED_SEARCH NO)

# The search data is for an indexer of your own (with SERVER_BASED_SEARCH)
# set(DOXYGEN_EXTERNAL_SEARCH NO)

# Address of that search
# set(DOXYGEN_SEARCHENGINE_URL "")

# File with the search data
# set(DOXYGEN_SEARCHDATA_FILE searchdata.xml)

# Identifier of this project in a search over several
# set(DOXYGEN_EXTERNAL_SEARCH_ID "")

# Where the other projects of that search are: <id>=<path>
# set(DOXYGEN_EXTRA_SEARCH_MAPPINGS "")


# --- LaTeX and PDF ---

# Its directory, in OUTPUT_DIRECTORY
# set(DOXYGEN_LATEX_OUTPUT latex)

# LaTeX's command
# set(DOXYGEN_LATEX_CMD_NAME "")

# Command that makes the index
# set(DOXYGEN_MAKEINDEX_CMD_NAME makeindex)

# The same, as it's written in the .tex
# set(DOXYGEN_LATEX_MAKEINDEX_CMD makeindex)

# Less space: saves paper
# set(DOXYGEN_COMPACT_LATEX NO)

# a4, letter, legal or executive
# set(DOXYGEN_PAPER_TYPE a4)

# LaTeX packages to load: {times}
# set(DOXYGEN_EXTRA_PACKAGES "")

# Your own start of the document
# set(DOXYGEN_LATEX_HEADER "")

# Your own end of the document
# set(DOXYGEN_LATEX_FOOTER "")

# LaTeX styles added to Doxygen's
# set(DOXYGEN_LATEX_EXTRA_STYLESHEET "")

# Files copied next to the .tex
# set(DOXYGEN_LATEX_EXTRA_FILES "")

# Links in the PDF
# set(DOXYGEN_PDF_HYPERLINKS YES)

# The PDF is made by pdflatex, or what LATEX_CMD_NAME says
# set(DOXYGEN_USE_PDFLATEX YES)

# What to do at an error: NO, YES, BATCH, NON_STOP, SCROLL or ERROR_STOP
# set(DOXYGEN_LATEX_BATCHMODE NO)

# Leave the indexes out
# set(DOXYGEN_LATEX_HIDE_INDICES NO)

# Style of the bibliography
# set(DOXYGEN_LATEX_BIB_STYLE plainnat)

# Directory with the images of the emoji
# set(DOXYGEN_LATEX_EMOJI_DIRECTORY "")


# --- RTF ---

# RTF, for Word
# set(DOXYGEN_GENERATE_RTF NO)

# Its directory, in OUTPUT_DIRECTORY
# set(DOXYGEN_RTF_OUTPUT rtf)

# Less space: saves paper
# set(DOXYGEN_COMPACT_RTF NO)

# Links instead of page numbers
# set(DOXYGEN_RTF_HYPERLINKS NO)

# Your own styles
# set(DOXYGEN_RTF_STYLESHEET_FILE "")

# Values of the document: title, author...
# set(DOXYGEN_RTF_EXTENSIONS_FILE "")

# Files copied next to it
# set(DOXYGEN_RTF_EXTRA_FILES "")


# --- Manual pages ---

# Manual pages (man)
# set(DOXYGEN_GENERATE_MAN NO)

# Their directory, in OUTPUT_DIRECTORY
# set(DOXYGEN_MAN_OUTPUT man)

# Their section
# set(DOXYGEN_MAN_EXTENSION .3)

# Directory in MAN_OUTPUT: man and the section, if empty
# set(DOXYGEN_MAN_SUBDIR "")

# A page for each function too, that points to the real one
# set(DOXYGEN_MAN_LINKS NO)


# --- XML ---

# XML, for other tools (Sphinx's Breathe)
# set(DOXYGEN_GENERATE_XML NO)

# Its directory, in OUTPUT_DIRECTORY
# set(DOXYGEN_XML_OUTPUT xml)

# The code in it too: much larger
# set(DOXYGEN_XML_PROGRAMLISTING YES)

# Members of a namespace also in the file that has them
# set(DOXYGEN_XML_NS_MEMB_FILE_SCOPE NO)


# --- DocBook ---

# DocBook
# set(DOXYGEN_GENERATE_DOCBOOK NO)

# Its directory, in OUTPUT_DIRECTORY
# set(DOXYGEN_DOCBOOK_OUTPUT docbook)


# --- AutoGen ---

# A file of AutoGen definitions
# set(DOXYGEN_GENERATE_AUTOGEN_DEF NO)


# --- SQLite ---

# An SQLite database
# set(DOXYGEN_GENERATE_SQLITE3 NO)

# Its directory, in OUTPUT_DIRECTORY
# set(DOXYGEN_SQLITE3_OUTPUT sqlite3)

# Replaces the one there; NO: leaves it, with a warning
# set(DOXYGEN_SQLITE3_RECREATE_DB YES)


# --- Perl ---

# A Perl module with the structure of the code
# set(DOXYGEN_GENERATE_PERLMOD NO)

# Also what it takes to make a PDF from it
# set(DOXYGEN_PERLMOD_LATEX NO)

# Written to be read, not to be short
# set(DOXYGEN_PERLMOD_PRETTY YES)

# Start of the names of its makefile's variables
# set(DOXYGEN_PERLMOD_MAKEVAR_PREFIX "")


# --- Macros and includes ---

# Follow #if, #define and #include
# set(DOXYGEN_ENABLE_PREPROCESSING YES)

# Look for the files that are included, in INCLUDE_PATH
# set(DOXYGEN_SEARCH_INCLUDES YES)

# Directories with more headers, only for their macros
# set(DOXYGEN_INCLUDE_PATH "")

# Which files there are headers
# set(DOXYGEN_INCLUDE_FILE_PATTERNS "")

# Macros that are defined: MY_API= takes it out of the pages; biga adds the export macros of the libraries
# set(DOXYGEN_PREDEFINED "")

# Macros that are replaced as the code defines them
# set(DOXYGEN_EXPAND_AS_DEFINED "")

# Leave out macros alone on a line, without a semicolon
# set(DOXYGEN_SKIP_FUNCTION_MACROS YES)


# --- Other projects' documentation ---

# Other projects' documentation to link to: qtcore.tags=https://doc.qt.io/qt-6/
# set(DOXYGEN_TAGFILES "")

# File for others to link to this documentation
# set(DOXYGEN_GENERATE_TAGFILE "")

# Those projects' classes in the index of classes too
# set(DOXYGEN_ALLEXTERNALS NO)

# Their groups in the list of groups
# set(DOXYGEN_EXTERNAL_GROUPS YES)

# Their pages in the list of pages
# set(DOXYGEN_EXTERNAL_PAGES YES)


# --- Diagrams ---

# Hide what isn't documented in the diagrams of inheritance and use
# set(DOXYGEN_HIDE_UNDOC_RELATIONS YES)

# Diagrams of classes and calls: needs Graphviz installed. The options below need this one
# set(DOXYGEN_HAVE_DOT NO)

# Diagrams drawn at once: 0 is one per core, 32 at most
# set(DOXYGEN_DOT_NUM_THREADS 0)

# Diagrams that each run of dot draws: 1 to 1000
# set(DOXYGEN_DOT_BATCH_SIZE 50)

# Font of the diagrams, as dot attributes
# set(DOXYGEN_DOT_COMMON_ATTR "fontname=Helvetica,fontsize=10")

# Look of the arrows, as dot attributes
# set(DOXYGEN_DOT_EDGE_ATTR "labelfontname=Helvetica,labelfontsize=10")

# Where the font of the diagrams is
# set(DOXYGEN_DOT_FONTPATH "")

# Inheritance of each class: YES, NO, TEXT, GRAPH or BUILTIN (the last without Graphviz)
# set(DOXYGEN_CLASS_GRAPH YES)

# Which classes each class has as members
# set(DOXYGEN_COLLABORATION_GRAPH YES)

# What each group depends on
# set(DOXYGEN_GROUP_GRAPHS YES)

# Diagrams in the style of UML
# set(DOXYGEN_UML_LOOK NO)

# Most members shown in a box: 0 (all) to 100 (with UML_LOOK)
# set(DOXYGEN_UML_LIMIT_NUM_FIELDS 10)

# Most names shown on an arrow: 0 (all) to 100 (with UML_LOOK)
# set(DOXYGEN_UML_MAX_EDGE_LABELS 10)

# Types and arguments in the boxes: NO, YES or NONE (with UML_LOOK)
# set(DOXYGEN_DOT_UML_DETAILS NO)

# Characters after which a line is wrapped: 0 to 1000
# set(DOXYGEN_DOT_WRAP_THRESHOLD 17)

# Templates and their instances
# set(DOXYGEN_TEMPLATE_RELATIONS NO)

# What each file includes, and what that includes
# set(DOXYGEN_INCLUDE_GRAPH YES)

# What includes each file
# set(DOXYGEN_INCLUDED_BY_GRAPH YES)

# What each function calls: slow
# set(DOXYGEN_CALL_GRAPH NO)

# What calls each function: slow
# set(DOXYGEN_CALLER_GRAPH NO)

# The hierarchy of classes as a diagram
# set(DOXYGEN_GRAPHICAL_HIERARCHY YES)

# What each directory depends on
# set(DOXYGEN_DIRECTORY_GRAPH YES)

# Levels of subdirectories in that diagram: 1 to 25
# set(DOXYGEN_DIR_GRAPH_MAX_DEPTH 1)

# Diagrams that zoom and move (with DOT_IMAGE_FORMAT svg)
# set(DOXYGEN_INTERACTIVE_SVG NO)

# Where dot is, if not in the PATH
# set(DOXYGEN_DOT_PATH "")

# Where @dotfile looks for diagrams
# set(DOXYGEN_DOTFILE_DIRS "")

# Where dia is
# set(DOXYGEN_DIA_PATH "")

# Where @diafile looks for diagrams
# set(DOXYGEN_DIAFILE_DIRS "")

# Where plantuml.jar is, for @startuml
# set(DOXYGEN_PLANTUML_JAR_PATH "")

# PlantUML's configuration file
# set(DOXYGEN_PLANTUML_CFG_FILE "")

# Where PlantUML's !include looks
# set(DOXYGEN_PLANTUML_INCLUDE_PATH "")

# Where @plantumlfile looks for diagrams
# set(DOXYGEN_PLANTUMLFILE_DIRS "")

# Where Mermaid's mmdc is
# set(DOXYGEN_MERMAID_PATH "")

# Mermaid's configuration file, for mmdc
# set(DOXYGEN_MERMAID_CONFIG_FILE "")

# Mermaid diagrams drawn by the browser (CLIENT_SIDE), by mmdc (CLI), or each where it can (AUTO)
# set(DOXYGEN_MERMAID_RENDER_MODE AUTO)

# Where the browser takes Mermaid from
# set(DOXYGEN_MERMAID_JS_URL "https://cdn.jsdelivr.net/npm/mermaid@11/dist/mermaid.esm.min.mjs")

# Where @mermaidfile looks for diagrams
# set(DOXYGEN_MERMAIDFILE_DIRS "")

# Most boxes in a diagram: 0 to 10000; one with more is cut
# set(DOXYGEN_DOT_GRAPH_MAX_NODES 50)

# Furthest box from the first, in arrows: 0 (any) to 1000
# set(DOXYGEN_MAX_DOT_GRAPH_DEPTH 0)

# Page that explains the diagrams
# set(DOXYGEN_GENERATE_LEGEND YES)

# Delete the files the diagrams were made from
# set(DOXYGEN_DOT_CLEANUP YES)

# Command that draws @msc: Doxygen's own if empty
# set(DOXYGEN_MSCGEN_TOOL "")

# Where @mscfile looks for diagrams
# set(DOXYGEN_MSCFILE_DIRS "")
