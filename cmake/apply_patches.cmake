# Applies patches/*.patch, in the order of their names, to the working tree
# of the whisper.cpp submodule - a fault in whisper.cpp that cannot wait
# for an upstream release is mended here, the submodule staying pinned to
# its commit. Included by CMakeLists.txt at every configure
# (WHISPER_DEV_PATCHES, ON); by hand, from the repository's folder:
#
#   cmake -P cmake/apply_patches.cmake                  applies them
#   cmake -DREVERSE=ON -P cmake/apply_patches.cmake     takes them out again
#
# A patch already in the tree is left alone (the source is not touched, so
# nothing is compiled again for it). A patch that neither applies nor is
# found applied STOPS the configure step: the submodule was moved to a
# whisper.cpp that has the fix (delete the patch), or the file was edited
# by hand.
#
# Take them out before the submodule is moved (git will not check out
# another commit over a file changed here).
#
# Sets WHISPER_DEV_PATCHES_APPLIED: the names of the patches in the tree,
# without ".patch" (for dlls/BUILD-INFO.txt).

get_filename_component(_ap_root "${CMAKE_CURRENT_LIST_DIR}" DIRECTORY)
if (NOT DEFINED WHISPER_SRC)
    set(WHISPER_SRC "${_ap_root}/whisper.cpp")
endif()
if (NOT DEFINED WHISPER_DEV_PATCH_DIR)
    set(WHISPER_DEV_PATCH_DIR "${_ap_root}/patches")
endif()
set(WHISPER_DEV_PATCHES_APPLIED "")

file(GLOB _ap_patches "${WHISPER_DEV_PATCH_DIR}/*.patch")
list(SORT _ap_patches)
if (REVERSE)
    list(REVERSE _ap_patches)
endif()

if (_ap_patches)
    if (NOT EXISTS "${WHISPER_SRC}/src/whisper.cpp")
        message(FATAL_ERROR "whisper-dev: no whisper.cpp sources in ${WHISPER_SRC}: "
            "git submodule update --init --recursive")
    endif()
    find_program(_ap_git git)
    if (NOT _ap_git)
        message(FATAL_ERROR "whisper-dev: git not found - it applies patches/*.patch to whisper.cpp. "
            "Install it, or configure with -DWHISPER_DEV_PATCHES=OFF (whisper.cpp is then built as it is)")
    endif()
endif()

# git apply <ARGN> <patch>, in the whisper.cpp folder.
# - GIT_CEILING_DIRECTORIES: a whisper.cpp that is a plain folder (no
#   submodule) must not be taken for a part of the repository around it -
#   git would then skip every path of the patch without a word and report
#   success.
# - --ignore-whitespace: line ends only (a CRLF checkout).
function(_ap_git_apply _patch _result _text)
    get_filename_component(_ceiling "${WHISPER_SRC}" DIRECTORY)
    execute_process(
        COMMAND ${CMAKE_COMMAND} -E env "GIT_CEILING_DIRECTORIES=${_ceiling}"
            "${_ap_git}" apply --ignore-whitespace ${ARGN} "${_patch}"
        WORKING_DIRECTORY "${WHISPER_SRC}"
        RESULT_VARIABLE _r
        OUTPUT_VARIABLE _o
        ERROR_VARIABLE _e)
    set(${_result} "${_r}" PARENT_SCOPE)
    set(${_text} "${_o}${_e}" PARENT_SCOPE)
endfunction()

foreach (_ap_patch ${_ap_patches})
    get_filename_component(_ap_name "${_ap_patch}" NAME)
    get_filename_component(_ap_short "${_ap_patch}" NAME_WE)

    # the files it would change: none listed means git is not looking at
    # this folder at all, and every check below would "pass"
    _ap_git_apply("${_ap_patch}" _ap_r _ap_files --numstat)
    string(STRIP "${_ap_files}" _ap_files)
    if (NOT _ap_r EQUAL 0 OR _ap_files STREQUAL "")
        message(FATAL_ERROR "whisper-dev: patches/${_ap_name} cannot be read as a patch for ${WHISPER_SRC} "
            "(git apply --numstat: ${_ap_files})")
    endif()

    _ap_git_apply("${_ap_patch}" _ap_in_tree _ap_ignored --check --reverse)
    _ap_git_apply("${_ap_patch}" _ap_fits _ap_why --check)

    if (REVERSE)
        if (_ap_in_tree EQUAL 0)
            _ap_git_apply("${_ap_patch}" _ap_r _ap_out --reverse)
            if (NOT _ap_r EQUAL 0)
                message(FATAL_ERROR "whisper-dev: patches/${_ap_name} could not be taken out: ${_ap_out}")
            endif()
            message(STATUS "whisper-dev: patches/${_ap_name} taken out of whisper.cpp")
        elseif (_ap_fits EQUAL 0)
            message(STATUS "whisper-dev: patches/${_ap_name} is not in whisper.cpp")
        else()
            message(FATAL_ERROR "whisper-dev: patches/${_ap_name} is neither in whisper.cpp nor would it apply - "
                "the files it changes were edited: see git -C whisper.cpp diff")
        endif()
    elseif (_ap_in_tree EQUAL 0)
        message(STATUS "whisper-dev: patches/${_ap_name} already in whisper.cpp")
        list(APPEND WHISPER_DEV_PATCHES_APPLIED "${_ap_short}")
    elseif (_ap_fits EQUAL 0)
        _ap_git_apply("${_ap_patch}" _ap_r _ap_out)
        _ap_git_apply("${_ap_patch}" _ap_in_tree _ap_ignored --check --reverse)
        if (NOT _ap_r EQUAL 0 OR NOT _ap_in_tree EQUAL 0)
            message(FATAL_ERROR "whisper-dev: patches/${_ap_name} was not applied: ${_ap_out}")
        endif()
        message(STATUS "whisper-dev: patches/${_ap_name} applied to whisper.cpp")
        list(APPEND WHISPER_DEV_PATCHES_APPLIED "${_ap_short}")
    else()
        string(STRIP "${_ap_why}" _ap_why)
        message(FATAL_ERROR "whisper-dev: patches/${_ap_name} does not apply to whisper.cpp:\n${_ap_why}\n"
            "If the submodule was moved to a whisper.cpp that has this fix, delete the patch. "
            "If the file was edited by hand, see git -C whisper.cpp diff; "
            "git -C whisper.cpp checkout -- src brings the pinned sources back. "
            "-DWHISPER_DEV_PATCHES=OFF builds whisper.cpp as it is.")
    endif()
endforeach()
