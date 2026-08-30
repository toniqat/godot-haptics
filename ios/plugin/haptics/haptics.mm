//
//  haptics.mm
//  haptics
//
//  Created by Kyoz on 07/07/2023.
//  Extended with the full UIFeedbackGenerator surface.
//
//  Deliberately UIKit-only: no CoreHaptics. Every API used here lives in
//  UIKit, which the app already links, so the plugin adds no framework
//  dependency and cannot fail to load on an older iOS. Custom AHAP
//  waveforms would need CoreHaptics.framework weak-linked via the .gdip.
//

#import <Foundation/Foundation.h>
#import <AVFoundation/AVFoundation.h>
#import <UIKit/UIKit.h>

#ifdef VERSION_4_0
#include "core/object/class_db.h"
#else
#include "core/class_db.h"
#endif

#include "haptics.h"

Haptics *Haptics::instance = NULL;

// --- generator cache -----------------------------------------------------
// UIFeedbackGenerator warms the Taptic Engine in -prepare and keeps it warm
// for a moment afterwards. Allocating a fresh generator per call (as this
// plugin used to) throws that away every time and is what makes the first
// buzz of a session arrive late.

static UIImpactFeedbackGenerator *_impact_generators[5] = { nil, nil, nil, nil, nil };
static UISelectionFeedbackGenerator *_selection_generator = nil;
static UINotificationFeedbackGenerator *_notification_generator = nil;

static void run_on_main(void (^block)(void)) {
    if ([NSThread isMainThread]) {
        block();
    } else {
        dispatch_async(dispatch_get_main_queue(), block);
    }
}

static UIImpactFeedbackStyle uikit_style(int p_style) {
    switch (p_style) {
        case HAPTICS_STYLE_LIGHT:
            return UIImpactFeedbackStyleLight;
        case HAPTICS_STYLE_HEAVY:
            return UIImpactFeedbackStyleHeavy;
        case HAPTICS_STYLE_SOFT:
            if (@available(iOS 13.0, *)) {
                return UIImpactFeedbackStyleSoft;
            }
            return UIImpactFeedbackStyleLight; // closest pre-13 match
        case HAPTICS_STYLE_RIGID:
            if (@available(iOS 13.0, *)) {
                return UIImpactFeedbackStyleRigid;
            }
            return UIImpactFeedbackStyleHeavy; // closest pre-13 match
        case HAPTICS_STYLE_MEDIUM:
        default:
            return UIImpactFeedbackStyleMedium;
    }
}

static UIImpactFeedbackGenerator *impact_generator(int p_style) {
    int idx = p_style;
    if (idx < 0 || idx > 4) {
        idx = HAPTICS_STYLE_MEDIUM;
    }
    if (_impact_generators[idx] == nil) {
        _impact_generators[idx] =
            [[UIImpactFeedbackGenerator alloc] initWithStyle:uikit_style(idx)];
    }
    return _impact_generators[idx];
}

// --- lifecycle -----------------------------------------------------------

Haptics::Haptics() {
    instance = this;
    NSLog(@"initialize haptics");
}

Haptics::~Haptics() {
    if (instance == this) {
        instance = NULL;
    }
    NSLog(@"deinitialize haptics");
}

Haptics *Haptics::get_singleton() {
    return instance;
};

void Haptics::_bind_methods() {
    ClassDB::bind_method(D_METHOD("is_supported"), &Haptics::is_supported);
    ClassDB::bind_method(D_METHOD("prepare"), &Haptics::prepare);

    ClassDB::bind_method(D_METHOD("light"), &Haptics::light);
    ClassDB::bind_method(D_METHOD("medium"), &Haptics::medium);
    ClassDB::bind_method(D_METHOD("heavy"), &Haptics::heavy);
    ClassDB::bind_method(D_METHOD("soft"), &Haptics::soft);
    ClassDB::bind_method(D_METHOD("rigid"), &Haptics::rigid);
    ClassDB::bind_method(D_METHOD("impact", "style", "intensity"), &Haptics::impact);

    ClassDB::bind_method(D_METHOD("selection"), &Haptics::selection);

    ClassDB::bind_method(D_METHOD("notify_success"), &Haptics::notify_success);
    ClassDB::bind_method(D_METHOD("notify_warning"), &Haptics::notify_warning);
    ClassDB::bind_method(D_METHOD("notify_error"), &Haptics::notify_error);
}

// --- capability ----------------------------------------------------------

// Heuristic. UIKit exposes no public "does this device have a Taptic Engine"
// query, and the accurate one (CHHapticEngine.capabilitiesForHardware) would
// drag in CoreHaptics. Calling a generator on hardware without a Taptic
// Engine is a silent no-op rather than an error, so this is informational —
// use it to decide whether to *offer* a haptics toggle, not to gate calls.
bool Haptics::is_supported() {
    if (![UIDevice currentDevice]) {
        return false;
    }
    return [UIDevice currentDevice].userInterfaceIdiom == UIUserInterfaceIdiomPhone;
}

// Warms the Taptic Engine so the next feedback lands without latency.
// Cheap to call; call it a beat before you expect feedback (screen open,
// finger down), not every frame.
void Haptics::prepare() {
    run_on_main(^{
        for (int i = 0; i < 5; i++) {
            [impact_generator(i) prepare];
        }
        if (_selection_generator == nil) {
            _selection_generator = [[UISelectionFeedbackGenerator alloc] init];
        }
        [_selection_generator prepare];

        if (_notification_generator == nil) {
            _notification_generator = [[UINotificationFeedbackGenerator alloc] init];
        }
        [_notification_generator prepare];
    });
}

// --- impact --------------------------------------------------------------

void Haptics::impact(int p_style, float p_intensity) {
    int style = p_style;
    float intensity = p_intensity;
    if (intensity < 0.0f) {
        intensity = 0.0f;
    }
    if (intensity > 1.0f) {
        intensity = 1.0f;
    }

    run_on_main(^{
        UIImpactFeedbackGenerator *generator = impact_generator(style);
        [generator prepare];
        if (intensity >= 1.0f) {
            [generator impactOccurred];
        } else if (@available(iOS 13.0, *)) {
            [generator impactOccurredWithIntensity:intensity];
        } else {
            // Pre-13 has no intensity control; a weak tap is better served
            // by the lighter style than by silence.
            [impact_generator(HAPTICS_STYLE_LIGHT) impactOccurred];
        }
    });
}

void Haptics::light() {
    impact(HAPTICS_STYLE_LIGHT, 1.0f);
}

void Haptics::medium() {
    impact(HAPTICS_STYLE_MEDIUM, 1.0f);
}

void Haptics::heavy() {
    impact(HAPTICS_STYLE_HEAVY, 1.0f);
}

void Haptics::soft() {
    impact(HAPTICS_STYLE_SOFT, 1.0f);
}

void Haptics::rigid() {
    impact(HAPTICS_STYLE_RIGID, 1.0f);
}

// --- selection -----------------------------------------------------------

void Haptics::selection() {
    run_on_main(^{
        if (_selection_generator == nil) {
            _selection_generator = [[UISelectionFeedbackGenerator alloc] init];
        }
        [_selection_generator prepare];
        [_selection_generator selectionChanged];
    });
}

// --- notification --------------------------------------------------------

static void haptics_notify(UINotificationFeedbackType p_type) {
    run_on_main(^{
        if (_notification_generator == nil) {
            _notification_generator = [[UINotificationFeedbackGenerator alloc] init];
        }
        [_notification_generator prepare];
        [_notification_generator notificationOccurred:p_type];
    });
}

void Haptics::notify_success() {
    haptics_notify(UINotificationFeedbackTypeSuccess);
}

void Haptics::notify_warning() {
    haptics_notify(UINotificationFeedbackTypeWarning);
}

void Haptics::notify_error() {
    haptics_notify(UINotificationFeedbackTypeError);
}
