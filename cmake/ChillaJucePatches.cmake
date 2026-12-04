# Small fixes to JUCE that every Chilla plugin needs.
#
# chilla_patch_juce(<JUCE source dir>) edits the JUCE source tree at configure time.
# It is safe to run again: a fix that is already in is skipped.
#
# Fix 1, Windows: keep plugin windows redrawing on every monitor.
#   JUCE 8 only redraws a window when the vblank thread for that window's monitor fires
#   (both the Direct2D and the software renderer wait for it). The thread is found by
#   matching the monitor to a DXGI output. When no output matches (for example a monitor
#   on a second graphics card, on the motherboard's graphics, or on a USB/DisplayLink
#   adapter), or WaitForVBlank fails there, nothing ever fires: the window stops redrawing
#   and the controls look frozen. The fix gives each window a 60 Hz fallback timer that
#   does the vblank work itself whenever no real vblank has arrived for 100 ms. When the
#   real vblank arrives, the fallback does nothing.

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

function(chilla_patch_juce juce_dir)
    set(file "${juce_dir}/modules/juce_gui_basics/native/juce_Windowing_windows.cpp")

    if(NOT EXISTS "${file}")
        message(FATAL_ERROR "chilla_patch_juce: ${file} not found")
    endif()

    file(READ "${file}" src)

    if(src MATCHES "CHILLA_VBLANK_FALLBACK")
        return()
    endif()

    # Keep the file's line endings (git on Windows usually checks JUCE out with CRLF).
    # file(READ) may drop the CRs, so also compare the size on disk with what was read.
    file(SIZE "${file}" bytes)
    string(LENGTH "${src}" chars)
    set(crlf FALSE)
    if(src MATCHES "\r\n" OR bytes GREATER chars)
        set(crlf TRUE)
        string(REPLACE "\r\n" "\n" src "${src}")
    endif()

    # 1. Start the fallback timer once the window and its renderer exist.
    _chilla_replace_once(src
[==[
        setCurrentRenderingEngine (engine);
    }
]==]
[==[
        setCurrentRenderingEngine (engine);

        // CHILLA_VBLANK_FALLBACK: see onVBlankFallback()
        vBlankFallbackTimer.emplace ([this] { onVBlankFallback(); });
        vBlankFallbackTimer->startTimerHz (60);
    }
]==]
        "constructor")

    # 2. Stop it first when the window goes away.
    _chilla_replace_once(src
[==[
        VBlankDispatcher::getInstance()->removeListener (*this);
]==]
[==[
        vBlankFallbackTimer.reset();
        VBlankDispatcher::getInstance()->removeListener (*this);
]==]
        "destructor")

    # 3. Remember when the display last sent a vblank, and add the fallback.
    _chilla_replace_once(src
[==[
    void onVBlank (double timestampSec) override
    {
        callVBlankListeners (timestampSec);

        if (renderContext != nullptr)
            renderContext->onVBlank();
    }
]==]
[==[
    void onVBlank (double timestampSec) override
    {
        lastDisplayVBlankMs = Time::getMillisecondCounterHiRes();
        dispatchVBlank (timestampSec);
    }

    void dispatchVBlank (double timestampSec)
    {
        callVBlankListeners (timestampSec);

        if (renderContext != nullptr)
            renderContext->onVBlank();
    }

    // CHILLA_VBLANK_FALLBACK
    // JUCE only paints this window when the vblank thread for its monitor fires. If DXGI has no
    // output for that monitor, or WaitForVBlank fails there, nothing fires and the window never
    // repaints. This runs the vblank work from a timer whenever the display has sent nothing
    // for 100 ms, so the window keeps painting on any monitor.
    void onVBlankFallback()
    {
        const auto nowMs = Time::getMillisecondCounterHiRes();

        if (nowMs - lastDisplayVBlankMs < 100.0)
            return;

        dispatchVBlank (nowMs / 1000.0);
    }
]==]
        "onVBlank")

    # 4. The new members.
    _chilla_replace_once(src
[==[
    std::optional<TimedCallback> monitorUpdateTimer;
]==]
[==[
    std::optional<TimedCallback> monitorUpdateTimer;
    std::optional<TimedCallback> vBlankFallbackTimer; // CHILLA_VBLANK_FALLBACK
    double lastDisplayVBlankMs = 0.0;
]==]
        "members")

    if(crlf)
        string(REPLACE "\n" "\r\n" src "${src}")
    endif()

    file(WRITE "${file}" "${src}")
    message(STATUS "Chilla: patched JUCE so plugin windows keep redrawing on every monitor")
endfunction()
