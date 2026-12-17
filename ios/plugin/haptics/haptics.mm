//
//  haptics.mm
//  haptics
//
//  Created by Kyoz on 07/07/2023.
//  Extended with the full UIFeedbackGenerator surface.
//
//  The fixed effects (impact / selection / notification) are UIKit only,
//  which the app already links.
//
//  Custom patterns and the accurate is_supported() use CoreHaptics (iOS 13+),
//  which must be WEAK-linked: a strong link makes dyld abort at launch on
//  iOS 12. How that is achieved without touching the export:
//    - SConstruct compiles for iOS 10, so every CoreHaptics class and
//      constant (all API_AVAILABLE(ios(13.0))) is referenced weakly, and
//      every use sits behind @available(iOS 13.0, *).
//    - The framework comes in through module autolinking (-fmodules), not
//      through the .gdip. When every symbol a dylib provides is weak, ld64
//      emits LC_LOAD_WEAK_DYLIB for it. Listing CoreHaptics under `system`
//      in the .gdip would add it to Xcode as "Required" and undo that.
//

#import <Foundation/Foundation.h>
#import <AVFoundation/AVFoundation.h>
#import <UIKit/UIKit.h>
#import <CoreHaptics/CoreHaptics.h>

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

    ClassDB::bind_method(D_METHOD("has_core_haptics"), &Haptics::has_core_haptics);
    ClassDB::bind_method(D_METHOD("play_ahap", "json"), &Haptics::play_ahap);
    ClassDB::bind_method(D_METHOD("play_transient", "intensity", "sharpness"), &Haptics::play_transient);
    ClassDB::bind_method(D_METHOD("play_continuous", "intensity", "sharpness", "ms"), &Haptics::play_continuous);
    ClassDB::bind_method(D_METHOD("stop_patterns"), &Haptics::stop_patterns);
}

// --- capability ----------------------------------------------------------

// Accurate on iOS 13+ (CHHapticEngine.capabilitiesForHardware). Below that a
// heuristic, since UIKit has no public "does this device have a Taptic
// Engine" query: any iPhone counts. Calling a generator on hardware without
// one is a silent no-op, so use this to decide whether to *offer* a haptics
// toggle, not to gate calls.
bool Haptics::is_supported() {
    if (@available(iOS 13.0, *)) {
        return has_core_haptics();
    }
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

// --- custom patterns (CoreHaptics, iOS 13+) ------------------------------
// One engine for the app, created and started lazily on the main thread.
// iOS stops it when the app leaves the foreground or after an idle timeout
// (stoppedHandler), and may reset it after a media server crash
// (resetHandler). Both only mark it stopped: the next play starts it again.
// Stored as id so the statics need no availability annotation.

static id _ch_engine = nil;   // CHHapticEngine
static id _ch_player = nil;   // id<CHHapticPatternPlayer>, the one playing now
static BOOL _ch_running = NO;

static float clamp01(float p_value) {
    return p_value < 0.0f ? 0.0f : (p_value > 1.0f ? 1.0f : p_value);
}

// Like run_on_main, but waits for the result. Godot's main loop runs on the
// UI thread on iOS, so in practice this is a direct call.
static bool run_on_main_sync(bool (^block)(void)) {
    if ([NSThread isMainThread]) {
        return block();
    }
    __block bool result = false;
    dispatch_sync(dispatch_get_main_queue(), ^{
        result = block();
    });
    return result;
}

static void ch_mark_stopped(void) {
    dispatch_async(dispatch_get_main_queue(), ^{
        _ch_running = NO;
        _ch_player = nil;
    });
}

API_AVAILABLE(ios(13.0))
static CHHapticEngine *ch_engine(void) {
    if (![CHHapticEngine capabilitiesForHardware].supportsHaptics) {
        return nil;
    }
    if (_ch_engine == nil) {
        NSError *error = nil;
        CHHapticEngine *engine = [[CHHapticEngine alloc] initAndReturnError:&error];
        if (engine == nil) {
            NSLog(@"[Haptics] CHHapticEngine init failed: %@", error);
            return nil;
        }
        // No audio events here: skip the audio session work.
        engine.playsHapticsOnly = YES;
        // Lets iOS power the engine down between patterns; it costs a short
        // restart on the next play, which ch_engine handles.
        engine.autoShutdownEnabled = YES;
        engine.stoppedHandler = ^(CHHapticEngineStoppedReason reason) {
            ch_mark_stopped();
        };
        engine.resetHandler = ^{
            ch_mark_stopped();
        };
        _ch_engine = engine;
    }
    CHHapticEngine *engine = (CHHapticEngine *)_ch_engine;
    if (!_ch_running) {
        NSError *error = nil;
        if (![engine startAndReturnError:&error]) {
            NSLog(@"[Haptics] CHHapticEngine start failed: %@", error);
            return nil;
        }
        _ch_running = YES;
    }
    return engine;
}

// Plays a pattern, replacing the one playing now. Main thread only.
API_AVAILABLE(ios(13.0))
static bool ch_play(CHHapticPattern *pattern) {
    if (pattern == nil) {
        return false;
    }
    CHHapticEngine *engine = ch_engine();
    if (engine == nil) {
        return false;
    }
    NSError *error = nil;
    id<CHHapticPatternPlayer> player = [engine createPlayerWithPattern:pattern error:&error];
    if (player == nil) {
        NSLog(@"[Haptics] Could not create a pattern player: %@", error);
        return false;
    }
    if (_ch_player != nil) {
        [(id<CHHapticPatternPlayer>)_ch_player stopAtTime:CHHapticTimeImmediate error:nil];
        _ch_player = nil;
    }
    if (![player startAtTime:CHHapticTimeImmediate error:&error]) {
        // A stale engine (stopped between our flag and now) fails here once;
        // the stoppedHandler has cleared the flag, so the next call restarts.
        NSLog(@"[Haptics] Could not start the pattern: %@", error);
        return false;
    }
    _ch_player = player;
    return true;
}

API_AVAILABLE(ios(13.0))
static NSArray<CHHapticEventParameter *> *ch_parameters(float p_intensity, float p_sharpness) {
    return @[
        [[CHHapticEventParameter alloc] initWithParameterID:CHHapticEventParameterIDHapticIntensity
                                                      value:clamp01(p_intensity)],
        [[CHHapticEventParameter alloc] initWithParameterID:CHHapticEventParameterIDHapticSharpness
                                                      value:clamp01(p_sharpness)],
    ];
}

bool Haptics::has_core_haptics() {
    if (@available(iOS 13.0, *)) {
        return [CHHapticEngine capabilitiesForHardware].supportsHaptics;
    }
    return false;
}

bool Haptics::play_ahap(String p_json) {
    NSString *json = [NSString stringWithUTF8String:p_json.utf8().get_data()];
    return run_on_main_sync(^bool {
        if (@available(iOS 13.0, *)) {
            NSData *data = [json dataUsingEncoding:NSUTF8StringEncoding];
            if (data == nil) {
                return false;
            }
            NSError *error = nil;
            id root = [NSJSONSerialization JSONObjectWithData:data options:0 error:&error];
            if (![root isKindOfClass:[NSDictionary class]]) {
                NSLog(@"[Haptics] play_ahap: expected a JSON object (%@)", error);
                return false;
            }
            CHHapticPattern *pattern = [[CHHapticPattern alloc] initWithDictionary:root error:&error];
            if (pattern == nil) {
                NSLog(@"[Haptics] play_ahap: not a valid AHAP pattern: %@", error);
                return false;
            }
            return ch_play(pattern);
        }
        return false;
    });
}

bool Haptics::play_transient(float p_intensity, float p_sharpness) {
    float intensity = p_intensity;
    float sharpness = p_sharpness;
    return run_on_main_sync(^bool {
        if (@available(iOS 13.0, *)) {
            CHHapticEvent *event = [[CHHapticEvent alloc] initWithEventType:CHHapticEventTypeHapticTransient
                                                                 parameters:ch_parameters(intensity, sharpness)
                                                               relativeTime:0];
            NSError *error = nil;
            return ch_play([[CHHapticPattern alloc] initWithEvents:@[ event ] parameters:@[] error:&error]);
        }
        return false;
    });
}

bool Haptics::play_continuous(float p_intensity, float p_sharpness, int p_ms) {
    float intensity = p_intensity;
    float sharpness = p_sharpness;
    // Same bounds as the pad pulses in the autoload.
    int ms = p_ms < 1 ? 1 : (p_ms > 2000 ? 2000 : p_ms);
    return run_on_main_sync(^bool {
        if (@available(iOS 13.0, *)) {
            CHHapticEvent *event = [[CHHapticEvent alloc] initWithEventType:CHHapticEventTypeHapticContinuous
                                                                 parameters:ch_parameters(intensity, sharpness)
                                                               relativeTime:0
                                                                   duration:ms / 1000.0];
            NSError *error = nil;
            return ch_play([[CHHapticPattern alloc] initWithEvents:@[ event ] parameters:@[] error:&error]);
        }
        return false;
    });
}

void Haptics::stop_patterns() {
    run_on_main(^{
        if (_ch_player != nil) {
            if (@available(iOS 13.0, *)) {
                [(id<CHHapticPatternPlayer>)_ch_player stopAtTime:CHHapticTimeImmediate error:nil];
            }
            _ch_player = nil;
        }
    });
}
