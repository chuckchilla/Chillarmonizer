#pragma once
// DICE for the CHILLAplugins: roll a new setup that still sounds like something.
// Each plugin says how to roll each of its settings, or to leave it alone (its output level, the mix
// while Keep Mix is on, anything that changes latency or routing). This file does the rest: the random
// numbers, remembering the old setup for Undo, and the button with a die on it.
#include <JuceHeader.h>

namespace chilldice
{
    // a small random number generator, seeded from the clock
    struct Rng
    {
        std::uint32_t s = 0x2545f491u;
        explicit Rng (std::uint32_t seed = 1u) : s (seed * 2654435761u + 0x9e3779b9u) { if (s == 0) s = 1; }
        std::uint32_t next() { s ^= s << 13; s ^= s >> 17; s ^= s << 5; return s; }
        float uniform() { return (float) (next() >> 8) / 16777216.0f; }              // 0 .. <1
        float range (float lo, float hi) { return lo + (hi - lo) * uniform(); }
        int below (int n) { return n <= 1 ? 0 : (int) (next() % (std::uint32_t) n); }
        bool chance (float p) { return uniform() < p; }
    };

    constexpr float leave = -1.0f;   // a rule's answer for "don't touch this one"

    // 0..1 for a real value (dB, Hz, ms...) of this parameter
    inline float real (juce::RangedAudioParameter& p, float v) { return p.convertTo0to1 (p.getNormalisableRange().snapToLegalValue (v)); }
    inline float choice (juce::RangedAudioParameter& p, int index) { return p.convertTo0to1 ((float) index); }

    // The roll for a setting with no rule of its own: a choice at random, a switch left alone,
    // a knob somewhere around where it usually sits (pulled toward its default, never at the very ends).
    inline float usual (juce::RangedAudioParameter& p, Rng& r, float spread = 0.7f)
    {
        if (auto* c = dynamic_cast<juce::AudioParameterChoice*> (&p))
            return choice (p, r.below (c->choices.size()));
        if (dynamic_cast<juce::AudioParameterBool*> (&p) != nullptr)
            return leave;
        const float d = p.getDefaultValue();
        return juce::jlimit (0.05f, 0.95f, d + (r.uniform() - d) * spread);
    }

    // Is this one of the names? (for rules that go by the parameter's ID)
    inline bool isOneOf (const juce::String& id, std::initializer_list<const char*> names)
    {
        for (auto* n : names)
            if (id == n) return true;
        return false;
    }

    class Dice
    {
    public:
        // rule (id, param) gives the new 0..1 value, or `leave`.
        template <typename Rule>
        void roll (juce::AudioProcessorValueTreeState& s, int count, std::function<juce::String (int)> idOf, Rule&& rule)
        {
            ids.clear(); before.clear();
            for (int i = 0; i < count; ++i)
                if (auto* p = s.getParameter (idOf (i)))
                {
                    ids.push_back (idOf (i));
                    before.push_back (p->getValue());
                }
            valid = true;
            for (int i = 0; i < count; ++i)
                if (auto* p = s.getParameter (idOf (i)))
                {
                    const float v = rule (i, *p);
                    if (v >= 0.0f) set (*p, v);
                }
        }

        void undo (juce::AudioProcessorValueTreeState& s)
        {
            if (! valid) return;
            for (size_t i = 0; i < ids.size(); ++i)
                if (auto* p = s.getParameter (ids[i]))
                    set (*p, before[i]);
            valid = false;
        }

        bool canUndo() const { return valid; }
        bool keepMix = true;                      // the mix stays where it is (on by default)
        Rng rng { (std::uint32_t) juce::Time::getMillisecondCounter() };

    private:
        static void set (juce::RangedAudioParameter& p, float v)
        {
            v = juce::jlimit (0.0f, 1.0f, v);
            if (std::abs (p.getValue() - v) < 1.0e-6f) return;
            p.beginChangeGesture();
            p.setValueNotifyingHost (v);
            p.endChangeGesture();
        }
        std::vector<juce::String> ids;
        std::vector<float> before;
        bool valid = false;
    };

    // The button: a die showing five. Click rolls; right-click offers Undo last roll and Keep mix.
    class DiceButton : public juce::Button
    {
    public:
        DiceButton() : juce::Button ("DICE")
        {
            setTooltip ("DICE: roll a new setup. Right-click to undo the last roll or let the mix roll too.");
        }

        std::function<void()> onRoll, onUndo;
        std::function<bool()> canUndo;
        bool* keepMix = nullptr;
        juce::Colour body { 0xff100c2b }, edge { 0xffc38cff }, pip { 0xfff5f3ff };

        void paintButton (juce::Graphics& g, bool over, bool down) override
        {
            auto r = getLocalBounds().toFloat().reduced (1.5f);
            g.setColour (body.withAlpha (0.7f));
            g.fillRoundedRectangle (r, 5.0f);
            g.setColour (edge.withAlpha (0.4f));
            g.drawRoundedRectangle (r, 5.0f, 1.0f);
            if (over || down)
            {
                g.setColour (juce::Colours::white.withAlpha (down ? 0.25f : 0.10f));
                g.fillRoundedRectangle (r, 5.0f);
            }
            // the die, tilted a little
            const float side = juce::jmin (r.getWidth(), r.getHeight()) * 0.62f;
            const auto c = r.getCentre();
            const auto turn = juce::AffineTransform::rotation (-0.18f, c.x, c.y);
            juce::Path die;
            die.addRoundedRectangle (c.x - side * 0.5f, c.y - side * 0.5f, side, side, side * 0.22f);
            g.setColour (edge);
            g.fillPath (die, turn);
            const float d = side * 0.27f, pr = side * 0.095f;
            for (auto pt : { juce::Point<float> (-d, -d), { d, -d }, { 0.0f, 0.0f }, { -d, d }, { d, d } })
            {
                auto q = (c + pt).transformedBy (turn);
                g.setColour (body);
                g.fillEllipse (q.x - pr, q.y - pr, pr * 2.0f, pr * 2.0f);
            }
        }

        void clicked (const juce::ModifierKeys& mods) override
        {
            if (mods.isPopupMenu())
            {
                juce::PopupMenu m;
                m.addItem (1, "Undo last roll", canUndo == nullptr || canUndo());
                if (keepMix != nullptr) m.addItem (2, "Keep the mix where it is", true, *keepMix);
                m.showMenuAsync (juce::PopupMenu::Options().withTargetComponent (this), [this] (int r)
                {
                    if (r == 1 && onUndo) onUndo();
                    if (r == 2 && keepMix != nullptr) *keepMix = ! *keepMix;
                });
                return;
            }
            if (onRoll) onRoll();
        }

        void clicked() override {}
    };
}
