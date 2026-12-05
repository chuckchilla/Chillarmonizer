# Small fixes to JUCE that every Chilla plugin needs.
#
# chilla_patch_juce(<JUCE source dir>) edits the JUCE source tree at configure time.
# It is safe to run again: a fix that is already in is skipped.
#
# Fix 1, Windows: mouse clicks ignored on a monitor with a different display scale.
#   This is JUCE's own fix from its develop branch (commit 6847e81f0, 13 Oct 2026,
#   "Windowing (Windows): Fix issue where mouse input could be ignored when using system
#   auto-scaling"). JUCE 8.0.17-security, which the plugins use, doesn't have it yet.
#   When the host runs the plugin window without per-monitor DPI awareness (Ableton Live's
#   "Auto-Scale Plug-In Window"), Windows scales each display's rectangle on its own while
#   keeping its corner where it was, so a display can stop touching the others.
#   Displays::updateToLogical() then gives that display an empty area at (0, 0). Every
#   click there is mapped onto the wrong display, misses the plugin, and the knobs don't
#   move. In Chuck's setup that's the monitor on the left.

function(_chilla_replace_once var old new what)
    set(text "${${var}}")
    string(LENGTH "${text}" before)
    string(LENGTH "${old}" oldLen)
    string(LENGTH "${new}" newLen)
    string(REPLACE "${old}" "${new}" text "${text}")
    string(LENGTH "${text}" after)
    math(EXPR expected "${before} + ${newLen} - ${oldLen}")
    if(NOT after EQUAL expected)
        message(FATAL_ERROR "chilla_patch_juce: couldn't find exactly one place for '${what}'. "
                            "This JUCE version may be different from the one the fix was written for.")
    endif()
    set(${var} "${text}" PARENT_SCOPE)
endfunction()

# Reads a JUCE source file with its line endings normalised to LF.
# Sets <out_src> to the text, or to "" when the file already contains <marker>,
# and <out_crlf> to TRUE when the file uses CRLF line endings.
function(_chilla_read_source file marker out_src out_crlf)
    if(NOT EXISTS "${file}")
        message(FATAL_ERROR "chilla_patch_juce: ${file} not found")
    endif()

    file(READ "${file}" src)

    if(src MATCHES "${marker}")
        set(${out_src} "" PARENT_SCOPE)
        set(${out_crlf} FALSE PARENT_SCOPE)
        return()
    endif()

    # git on Windows usually checks JUCE out with CRLF. file(READ) may drop the CRs,
    # so also compare the size on disk with what was read.
    file(SIZE "${file}" bytes)
    string(LENGTH "${src}" chars)
    set(crlf FALSE)
    if(src MATCHES "\r\n" OR bytes GREATER chars)
        set(crlf TRUE)
        string(REPLACE "\r\n" "\n" src "${src}")
    endif()

    set(${out_src} "${src}" PARENT_SCOPE)
    set(${out_crlf} ${crlf} PARENT_SCOPE)
endfunction()

function(_chilla_write_source file src crlf)
    if(crlf)
        string(REPLACE "\n" "\r\n" src "${src}")
    endif()
    file(WRITE "${file}" "${src}")
endfunction()

function(chilla_patch_juce juce_dir)
    # Fix 1: displays that no longer touch the others keep a usable logical area.
    set(file "${juce_dir}/modules/juce_gui_basics/desktop/juce_Displays.cpp")
    _chilla_read_source("${file}" "CHILLA_DISPLAYS_FIX" src crlf)

    if(NOT src STREQUAL "")
        _chilla_replace_once(src
[==[
    for (auto& node : displayNodes)
    {
        // All of the nodes should have a parent
        jassert (node.parent != nullptr);

        const auto unscaledUserArea]==]
[==[
    // CHILLA_DISPLAYS_FIX (JUCE develop commit 6847e81f0)
    // Displays are arranged edge-to-edge in physical coordinates, but when the coordinates have
    // been virtualised for a thread that isn't per-monitor DPI aware each display is scaled
    // independently while keeping its physical origin, so a display may not touch any other
    // display. Such a display has no neighbour to be positioned against. In a virtualised space
    // every display reports the same scale, so scaling the whole area uniformly keeps the
    // arrangement consistent with the cursor and window coordinates that the system reports.
    for (auto& node : displayNodes)
    {
        if (node.parent == nullptr)
        {
            node.logicalArea = node.display->physicalBounds.toDouble() / node.display->scale;
            node.parent = &node;
        }
    }

    for (auto& node : displayNodes)
    {
        const auto unscaledUserArea]==]
            "Displays::updateToLogical")

        _chilla_write_source("${file}" "${src}" ${crlf})
        message(STATUS "Chilla: patched JUCE so clicks work on every monitor at any display scale")
    endif()
endfunction()
