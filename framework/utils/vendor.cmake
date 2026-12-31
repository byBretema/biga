# The deps' sources in the project (`biga vendor`, BIGA_VENDOR=ON for one
# configure), to build without network or once a repo is gone:
#   cmake/biga/vendor/<id>/     as upstream has them, byte by byte: patches go on top,
#                          as on a fetch. Its .gitignore and .gitattributes have
#                          .vendored added, or the project's git would hide files
#                          and change line endings.
#   cmake/biga/vendor/<id>.txt  <url>@<tag> [submodules:...], the commit, and the hash
#                          of the files
# A fetch takes them from there (__biga_fetch_source) while they are of that
# URL, TAG and deps.lock commit; else configure warns and fetches.

# The outermost biga project's, which has those of the ones in it, then its own.
get_property(__biga_vendor_root GLOBAL PROPERTY __biga_vendor_root)
if(NOT __biga_vendor_root)
  set_property(GLOBAL PROPERTY __biga_vendor_root "${PROJECT_SOURCE_DIR}")
  if(BIGA_VENDOR AND PROJECT_IS_TOP_LEVEL)
    set_property(GLOBAL PROPERTY __biga_vendoring ON)
    cmake_language(DEFER CALL __biga_write_vendor)
  endif()
  # For this configure only.
  unset(BIGA_VENDOR CACHE)
endif()


# dir: where the sources of an import are in the project, empty if they aren't;
# commit: theirs. stale: what is there instead, of another version.
function(__biga_vendored out_dir out_commit out_stale url tag submodules fetch_id)
  set(${out_dir} "" PARENT_SCOPE)
  set(${out_commit} "" PARENT_SCOPE)
  set(${out_stale} "" PARENT_SCOPE)
  __biga_source_stamp(stamp "${url}" "${tag}" "${submodules}" "")
  __biga_locked_commit(locked "${url}@${tag}")
  get_property(root GLOBAL PROPERTY __biga_vendor_root)
  foreach(project "${root}" "${PROJECT_SOURCE_DIR}")
    set(dir "${project}/cmake/biga/vendor/${fetch_id}")
    if(NOT EXISTS "${dir}.txt")
      continue()
    endif()
    set_property(DIRECTORY APPEND PROPERTY CMAKE_CONFIGURE_DEPENDS "${dir}.txt")
    file(STRINGS "${dir}.txt" lines)
    list(LENGTH lines count)
    if(NOT count EQUAL 3 OR NOT IS_DIRECTORY "${dir}")
      set(${out_stale} "half a copy" PARENT_SCOPE)
      continue()
    endif()
    list(GET lines 0 what)
    list(GET lines 1 commit)
    if(what STREQUAL stamp AND (NOT locked OR locked STREQUAL commit))
      get_property(vendoring GLOBAL PROPERTY __biga_vendoring)
      if(vendoring) # written again if damaged
        list(GET lines 2 expected)
        __biga_vendored_hash(hash "${dir}" ${fetch_id})
        if(NOT hash STREQUAL expected)
          continue()
        endif()
      endif()
      set(${out_dir} "${dir}" PARENT_SCOPE)
      set(${out_commit} "${commit}" PARENT_SCOPE)
      set(${out_stale} "" PARENT_SCOPE)
      return()
    endif()
    set(${out_stale} "${what} (${commit})" PARENT_SCOPE)
  endforeach()
endfunction()


# file(WRITE) with \n on Windows too: git reads a \r as part of a path or a
# pattern, and what is committed must be the same from every system.
function(__biga_write_lf file text)
  string(REGEX REPLACE "\n$" "" text "${text}") # CONFIGURE adds one
  # Through a variable: a URL may have two @.
  file(CONFIGURE OUTPUT "${file}" CONTENT "@text@" @ONLY NEWLINE_STYLE LF)
endfunction()


# At the first import of a repo.
function(__biga_check_vendored qualified url tag submodules fetch_id)
  get_property(root GLOBAL PROPERTY __biga_vendor_root)
  get_property(vendoring GLOBAL PROPERTY __biga_vendoring)
  if(vendoring OR qualified STREQUAL "biga_add::biga_add")
    return()
  endif()
  __biga_vendored(dir commit stale "${url}" "${tag}" "${submodules}" ${fetch_id})
  if(dir)
    # Though .deps/ has the sources: a bad copy would only fail for others.
    file(STRINGS "${dir}.txt" lines)
    list(GET lines 2 expected)
    __biga_vendored_hash(hash "${dir}" ${fetch_id})
    if(NOT hash STREQUAL expected)
      biga_log_fatal("biga_import_dependency(${qualified}): the files in ${dir} aren't those `biga vendor` wrote: "
        "changed, or not all committed. `biga vendor` writes them again. For changes of yours, use PATCH.")
    endif()
  elseif(stale)
    biga_log_warning("biga_import_dependency(${qualified}): cmake/biga/vendor/${fetch_id} isn't used, it is ${stale}. "
      "`biga vendor` updates it.")
  elseif(EXISTS "${root}/cmake/biga/vendor/.gitattributes")
    biga_log_warning("biga_import_dependency(${qualified}): not in cmake/biga/vendor/. `biga vendor` adds it.")
  endif()
endfunction()


# An empty bare repo that takes files as they are, whatever .gitattributes or the
# user's config say; its git command. `kept`: with its index, a second look
# at the same files reads only the changed ones.
function(__biga_raw_git out name work kept)
  set(repo "${CMAKE_BINARY_DIR}/CMakeFiles/biga_vendor/${name}.git")
  if(NOT kept)
    file(REMOVE_RECURSE "${repo}")
  endif()
  if(NOT EXISTS "${repo}/info/attributes")
    file(REMOVE_RECURSE "${repo}")
    file(MAKE_DIRECTORY "${repo}")
    __biga_git("${repo}" init -q --bare)
    __biga_write_lf("${repo}/info/attributes" "${__biga_raw_attributes}")
  endif()
  __biga_git_config(config)
  set(${out} "${GIT_EXECUTABLE}" --git-dir "${repo}" --work-tree "${work}" ${config} -c core.bare=false
    -c core.autocrlf=false -c core.quotePath=off -c core.excludesFile= PARENT_SCOPE)
endfunction()
set(__biga_raw_attributes "* -text -filter -ident -working-tree-encoding\n")


# Of names and contents, the same on every system: git's, without modes.
function(__biga_vendored_hash out dir fetch_id)
  __biga_raw_git(git ${fetch_id} "${dir}" ON)
  execute_process(COMMAND ${git} add -A -f . WORKING_DIRECTORY "${dir}" ERROR_VARIABLE err RESULT_VARIABLE rc)
  if(rc)
    biga_log_fatal("git can't read ${dir}:\n${err}")
  endif()
  execute_process(COMMAND ${git} ls-files -s WORKING_DIRECTORY "${dir}" OUTPUT_VARIABLE files COMMAND_ERROR_IS_FATAL ANY)
  string(REGEX REPLACE "(^|\n)[0-7]+ " "\\1" files "${files}")
  string(SHA1 hash "${files}")
  set(${out} ${hash} PARENT_SCOPE)
endfunction()


# .gitignore <-> .gitignore.vendored, and .gitattributes, in every dir of `dir`.
function(__biga_vendored_names dir from to)
  foreach(name .gitignore .gitattributes)
    file(GLOB_RECURSE files LIST_DIRECTORIES OFF "${dir}/${name}${from}")
    foreach(file IN LISTS files)
      get_filename_component(at "${file}" DIRECTORY)
      file(RENAME "${file}" "${at}/${name}${to}")
    endforeach()
  endforeach()
endfunction()


# A checkout in `to` (an empty git repo) of the sources in the project: upstream's
# files in the commit, then checked out as a fetch does (the user's line endings,
# which a patch may count on).
function(__biga_checkout_vendored dir to)
  file(COPY "${dir}/" DESTINATION "${to}")
  __biga_vendored_names("${to}" .vendored "")
  __biga_write_lf("${to}/.git/info/attributes" "${__biga_raw_attributes}")
  __biga_git("${to}" -c core.autocrlf=false add -A -f)
  __biga_git("${to}" -c user.name=biga -c user.email=biga@localhost commit -q --allow-empty -m "cmake/biga/vendor")
  file(REMOVE "${to}/.git/info/attributes" "${to}/.git/index")
  __biga_git("${to}" reset -q --hard)
endfunction()


# The files of a commit of a checkout, with those of its submodules that are there.
function(__biga_export_commit src commit to)
  file(MAKE_DIRECTORY "${to}")
  __biga_raw_git(git export "${to}" OFF)
  execute_process(COMMAND "${GIT_EXECUTABLE}" rev-parse --path-format=absolute --git-path objects WORKING_DIRECTORY "${src}"
    OUTPUT_VARIABLE objects OUTPUT_STRIP_TRAILING_WHITESPACE COMMAND_ERROR_IS_FATAL ANY)
  __biga_write_lf("${CMAKE_BINARY_DIR}/CMakeFiles/biga_vendor/export.git/objects/info/alternates" "${objects}\n")
  execute_process(COMMAND "${GIT_EXECUTABLE}" rev-parse "${commit}^{tree}" WORKING_DIRECTORY "${src}"
    OUTPUT_VARIABLE tree OUTPUT_STRIP_TRAILING_WHITESPACE COMMAND_ERROR_IS_FATAL ANY)
  foreach(args "read-tree;${tree}" "checkout-index;-a;-f")
    execute_process(COMMAND ${git} ${args} WORKING_DIRECTORY "${to}" ERROR_VARIABLE err RESULT_VARIABLE rc)
    if(rc)
      biga_log_fatal("biga vendor: can't read ${commit} of ${src}:\n${err}")
    endif()
  endforeach()
  execute_process(COMMAND "${GIT_EXECUTABLE}" -c core.quotePath=off ls-tree -r ${commit} WORKING_DIRECTORY "${src}" OUTPUT_VARIABLE entries)
  string(REGEX MATCHALL "160000 commit [0-9a-f]+\t[^\n]+" entries "${entries}")
  foreach(entry IN LISTS entries)
    string(REGEX MATCH "^160000 commit ([0-9a-f]+)\t(.+)$" entry "${entry}")
    set(sub "${CMAKE_MATCH_1}")
    set(path "${CMAKE_MATCH_2}")
    if(EXISTS "${src}/${path}/.git")
      __biga_export_commit("${src}/${path}" ${sub} "${to}/${path}")
    endif()
  endforeach()
endfunction()


# At the end of the configure: every dep it imported.
function(__biga_write_vendor)
  set(__biga_deferred ON)
  set(CMAKE_DISABLE_SOURCE_CHANGES OFF) # as __biga_write_lock
  set(vendor "${CMAKE_SOURCE_DIR}/cmake/biga/vendor")
  get_property(ids GLOBAL PROPERTY __biga_dep_ids)
  get_property(records GLOBAL PROPERTY __biga_lock_out)
  biga_log_header("Vendor")
  set(done "")
  foreach(id IN LISTS ids)
    get_property(what GLOBAL PROPERTY __biga_vendor_what_${id})
    get_property(source GLOBAL PROPERTY __biga_vendor_source_${id})
    set(commit "")
    foreach(record IN LISTS records)
      if(record MATCHES "^[^ ]+ (.+) ([0-9a-f]+)$" AND CMAKE_MATCH_1 STREQUAL source)
        set(commit "${CMAKE_MATCH_2}")
      endif()
    endforeach()
    if(NOT what OR NOT commit)
      continue()
    endif()
    list(APPEND done ${id})
    __biga_dep_src(src ${id})
    __biga_base_tag(base "${src}")
    set(new "${vendor}/${id}.tmp")
    file(REMOVE_RECURSE "${new}")
    __biga_export_commit("${src}" ${base} "${new}")
    file(GLOB_RECURSE attributes LIST_DIRECTORIES OFF "${new}/.gitattributes")
    foreach(file IN LISTS attributes)
      file(STRINGS "${file}" lfs REGEX "^[^#].*filter=lfs")
      if(lfs)
        biga_log_warning("biga vendor: ${source} has files in git-lfs, and cmake/biga/vendor/ only their pointers")
        break()
      endif()
    endforeach()
    __biga_vendored_names("${new}" "" .vendored)
    __biga_vendored_hash(hash "${new}" ${id}.tmp)
    set(text "${what}\n${commit}\n${hash}\n")
    set(was "")
    if(EXISTS "${vendor}/${id}.txt" AND IS_DIRECTORY "${vendor}/${id}")
      file(READ "${vendor}/${id}.txt" was)
      __biga_vendored_hash(now "${vendor}/${id}" ${id})
    endif()
    if(was STREQUAL text AND now STREQUAL hash)
      file(REMOVE_RECURSE "${new}")
      biga_log_status("Already there -> cmake/biga/vendor/${id}  (${source})")
      continue()
    endif()
    file(REMOVE "${vendor}/${id}.txt") # half a copy says so
    file(REMOVE_RECURSE "${vendor}/${id}")
    file(RENAME "${new}" "${vendor}/${id}")
    __biga_write_lf("${vendor}/${id}.txt" "${text}")
    biga_log_status("Written -> cmake/biga/vendor/${id}  (${source})")
  endforeach()
  file(GLOB others RELATIVE "${vendor}" "${vendor}/*.txt")
  foreach(file IN LISTS others)
    string(REGEX REPLACE "\\.txt$" "" id "${file}")
    if(NOT id IN_LIST done)
      biga_log_status("Not imported here, kept -> cmake/biga/vendor/${id}  (delete it and its .txt if no other system needs it)")
    endif()
  endforeach()
  if(NOT done)
    biga_log_status("No fetched dependencies: nothing to write")
    return()
  endif()
  file(REMOVE_RECURSE "${CMAKE_BINARY_DIR}/CMakeFiles/biga_vendor")
  # git keeps the files as they are, and the project's .gitignore hides none.
  __biga_write_lf("${vendor}/.gitattributes" "* -text -filter -ident -working-tree-encoding linguist-vendored\n")
  __biga_write_lf("${vendor}/.gitignore" "!*\n")
  # What deps fetch by themselves.
  file(GLOB theirs RELATIVE "${CMAKE_BINARY_DIR}/_deps" "${CMAKE_BINARY_DIR}/_deps/*-src")
  if(theirs)
    list(TRANSFORM theirs REPLACE "-src$" "")
    list(JOIN theirs ", " theirs)
    biga_log_warning("biga vendor: dependencies download these by themselves, and they aren't in cmake/biga/vendor/: ${theirs}. "
      "Import them in cmake/biga/deps.cmake to have them there.")
  endif()
  biga_log_status("Commit them: git add cmake/biga/vendor")
endfunction()
