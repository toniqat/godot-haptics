//
//  haptics.h
//  haptics
//
//  Created by Kyoz on 07/07/2023.
//  Extended with the full UIFeedbackGenerator surface.
//

#ifndef HAPTICS_H
#define HAPTICS_H

#ifdef VERSION_4_0
#include "core/object/object.h"
#endif

#ifdef VERSION_3_X
#include "core/object.h"
#endif

// Mirrors UIImpactFeedbackStyle. Kept as plain ints so the same
// values work on Android, where they select a waveform instead.
enum HapticsImpactStyle {
    HAPTICS_STYLE_LIGHT = 0,
    HAPTICS_STYLE_MEDIUM = 1,
    HAPTICS_STYLE_HEAVY = 2,
    HAPTICS_STYLE_SOFT = 3,
    HAPTICS_STYLE_RIGID = 4,
};

class Haptics : public Object {

    GDCLASS(Haptics, Object);

    static Haptics *instance;

public:
    // --- capability ---------------------------------------------------
    bool is_supported();
    void prepare();

    // --- impact (UIImpactFeedbackGenerator) ---------------------------
    void light();
    void medium();
    void heavy();
    void soft();
    void rigid();
    // p_intensity is 0..1; values other than 1.0 need iOS 13+.
    void impact(int p_style, float p_intensity);

    // --- selection (UISelectionFeedbackGenerator) ---------------------
    void selection();

    // --- notification (UINotificationFeedbackGenerator) ---------------
    void notify_success();
    void notify_warning();
    void notify_error();

    // --- custom patterns (CoreHaptics, iOS 13+) -----------------------
    // All of these are false / no-ops below iOS 13 or on hardware without
    // a Taptic Engine. CoreHaptics is weak-linked, see haptics.mm.
    bool has_core_haptics();
    // An AHAP document as JSON text. Replaces the pattern playing now.
    bool play_ahap(String p_json);
    // One tap. intensity and sharpness are 0..1.
    bool play_transient(float p_intensity, float p_sharpness);
    // A sustained buzz of p_ms milliseconds.
    bool play_continuous(float p_intensity, float p_sharpness, int p_ms);
    void stop_patterns();

    static Haptics *get_singleton();

    Haptics();
    ~Haptics();

protected:
    static void _bind_methods();
};

#endif
