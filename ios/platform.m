// iPhone-only pieces the Odin side calls (see src/platform.odin). Everything
// runs on the main thread: SDL's main callbacks run there on iOS.
//
// Haptics: Core Haptics transients, copied from Tiny Monopole's haptics.m
// (minus its continuous rumble). SDL3 has no phone vibration on iOS: its
// haptic API there only drives game controllers.
//
// System gestures: iOS 13+ treats three-finger swipes and pinches as text
// editing shortcuts (undo, redo, copy, paste) and shows a banner for them.
// Lost Link uses three-finger gestures, so we opt the game's view
// controller out. SDL already defers the screen-edge gestures
// (SDL_HINT_IOS_HIDE_HOME_INDICATOR, set in app.odin).

#import <CoreHaptics/CoreHaptics.h>
#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#include <stdbool.h>

static CHHapticEngine *engine;
static BOOL running;
static BOOL paused;

static void start_engine(void) {
    if (engine == nil || running || paused) return;
    NSError *err = nil;
    if ([engine startAndReturnError:&err]) {
        running = YES;
    } else {
        NSLog(@"haptics: can't start: %@", err);
    }
}

void ll_haptics_init(void) {
    if (engine != nil) return;
    if (!CHHapticEngine.capabilitiesForHardware.supportsHaptics) {
        NSLog(@"haptics: not supported on this device");
        return;
    }
    NSError *err = nil;
    engine = [[CHHapticEngine alloc] initAndReturnError:&err];
    if (engine == nil) {
        NSLog(@"haptics: no engine: %@", err);
        return;
    }
    engine.playsHapticsOnly = YES;
    engine.stoppedHandler = ^(CHHapticEngineStoppedReason reason) {
        running = NO; // started again on the next haptic
    };
    engine.resetHandler = ^{
        running = NO;
        start_engine();
    };
    start_engine();
}

void ll_haptics_pause(bool p) {
    paused = p;
    if (engine == nil) return;
    if (p) {
        [engine stopWithCompletionHandler:nil];
        running = NO;
    } else {
        start_engine();
    }
}

void ll_haptic(float intensity, float sharpness) {
    if (engine == nil || paused) return;
    start_engine();
    if (!running) return;
    NSError *err = nil;
    CHHapticEventParameter *i = [[CHHapticEventParameter alloc]
        initWithParameterID:CHHapticEventParameterIDHapticIntensity value:intensity];
    CHHapticEventParameter *s = [[CHHapticEventParameter alloc]
        initWithParameterID:CHHapticEventParameterIDHapticSharpness value:sharpness];
    CHHapticEvent *ev = [[CHHapticEvent alloc] initWithEventType:CHHapticEventTypeHapticTransient
        parameters:@[i, s] relativeTime:0];
    CHHapticPattern *pattern = [[CHHapticPattern alloc] initWithEvents:@[ev] parameters:@[] error:&err];
    if (pattern == nil) return;
    id<CHHapticPatternPlayer> player = [engine createPlayerWithPattern:pattern error:&err];
    if (player == nil) return;
    [player startAtTime:CHHapticTimeImmediate error:&err];
}

// UIKit asks a responder for editingInteractionConfiguration through a
// read-only property: a class opts out by overriding its getter. SDL owns the
// view controller and view classes, so we add the override to those classes
// at run time (class_replaceMethod adds it to that class only, leaving
// UIResponder alone).
static UIEditingInteractionConfiguration ll_no_editing(id self, SEL _cmd) {
    return UIEditingInteractionConfigurationNone;
}

static void opt_out(Class cls) {
    if (cls == Nil) return;
    SEL sel = @selector(editingInteractionConfiguration);
    Method m = class_getInstanceMethod([UIResponder class], sel);
    if (m == NULL) return;
    class_replaceMethod(cls, sel, (IMP)ll_no_editing, method_getTypeEncoding(m));
}

// `window` is SDL's UIWindow (SDL_PROP_WINDOW_UIKIT_WINDOW_POINTER).
void ll_disable_editing_gestures(void *window) {
    UIWindow *w = (__bridge UIWindow *)window;
    if (w == nil) return;
    UIViewController *vc = w.rootViewController;
    if (vc == nil) return;
    opt_out([vc class]);
    opt_out([vc.view class]);
}
