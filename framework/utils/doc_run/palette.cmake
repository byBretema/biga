# Catppuccin (https://catppuccin.com/palette, MIT): Latte is the light one, Mocha the dark
# one. From comment on, those of code: theirs, darker in the light one where they can't be read.
set(names    mauve   red     pink    peach   yellow  green   teal    blue    text    subtext1 overlay1 surface2 surface1 surface0 base   mantle  comment param   type    macro  string char   number)
set(latte    8839ef  d20f39  ea76cb  fe640b  df8e1d  40a02b  179299  1e66f5  4c4f69  5c5f77  8c8fa1  acb0be  bcc0cc  ccd0da  eff1f5  e6e9ef  5c5f77  c80f37  1a57d6  8130e8 2f7a20 0f6e75 5c5f77)
set(mocha    cba6f7  f38ba8  f5c2e7  fab387  f9e2af  a6e3a1  94e2d5  89b4fa  cdd6f4  bac2de  7f849c  585b70  45475a  313244  1e1e2e  181825  9399b2  eba0ac  f9e2af  f5c2e7 a6e3a1 94e2d5 7f849c)


# Writes the palettes that HTML_COLORSTYLE asks for, then <from>. graph.css goes in
# another document, each diagram, that knows the page's colors by the media query only.
function(biga_doc_theme file from)
  foreach(palette latte mocha)
    set(${palette}_css "")
    foreach(name color IN ZIP_LISTS names ${palette})
      string(APPEND ${palette}_css "  --ctp-${name}: #${color};\n")
    endforeach()
  endforeach()
  string(PREPEND latte_css "  color-scheme: light;\n  --picture-blend: multiply;\n  --picture-filter: hue-rotate(40deg);\n")
  string(PREPEND mocha_css "  color-scheme: dark;\n  --picture-blend: screen;\n  --picture-filter: invert(0.88) hue-rotate(220deg);\n")
  string(TOUPPER "${DOXYGEN_HTML_COLORSTYLE}" DOXYGEN_HTML_COLORSTYLE) # as Doxygen reads it
  set(dark "@media (prefers-color-scheme: dark)")
  if(DOXYGEN_HTML_COLORSTYLE STREQUAL "LIGHT")
    set(css "html:root {\n${latte_css}}\n")
  elseif(DOXYGEN_HTML_COLORSTYLE STREQUAL "DARK")
    set(css "html:root {\n${mocha_css}}\n")
  elseif(DOXYGEN_HTML_COLORSTYLE STREQUAL "TOGGLE" AND NOT from STREQUAL "graph.css")
    set(css "html:root {\n${latte_css}}\nhtml.dark-mode {\n${mocha_css}}\n")
  else()
    set(css "html:root {\n${latte_css}}\n${dark} {\nhtml:root {\n${mocha_css}}\n}\n")
  endif()
  if(from STREQUAL "graph.css")
    string(REPLACE "html:root" ":root" css "${css}")
  endif()
  file(READ "${CMAKE_CURRENT_FUNCTION_LIST_DIR}/${from}" theme)
  file(CONFIGURE OUTPUT "${file}" CONTENT "@css@\n@theme@" @ONLY)
endfunction()
