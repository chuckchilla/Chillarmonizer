#pragma once
#include <JuceHeader.h>

// The CHILLAPLUGINS striped retro sun, the same drawing as in ChillComp, Chillgate and Chillclock:
// a disc cut by five stripes that widen toward the bottom, filled from one colour at the top
// to another at the bottom. Each plugin passes its own two accent colours.
namespace chillsun
{
inline void draw (juce::Graphics& g, float cx, float cy, float rad,
                  juce::Colour top, juce::Colour bottom, float alpha = 0.5f)
{
    const float k = rad / 30.0f;   // stripe spacing is laid out for a 30 px sun
    juce::Path sun;
    sun.addEllipse (cx - rad, cy - rad, rad * 2.0f, rad * 2.0f);
    sun.setUsingNonZeroWinding (false);
    for (int i = 0; i < 5; ++i)
    {
        const float y = cy + (2.0f + (float) i * 6.0f) * k, h = (1.2f + (float) i * 0.9f) * k;
        juce::Path gap;
        gap.addRectangle (cx - rad, y, rad * 2.0f, h);
        sun.addPath (gap);
    }
    g.setGradientFill (juce::ColourGradient (top.withAlpha (alpha), cx, cy - rad,
                                             bottom.withAlpha (alpha), cx, cy + rad, false));
    g.fillPath (sun);
}
}
