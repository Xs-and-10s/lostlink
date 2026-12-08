/*
Hands platform-specific work to the platform.

iOS      ios/platform.m: a small Objective-C file in the Xcode project.
         Core Haptics for gesture and game feedback, and opting out of the
         three-finger text-editing gestures (undo/redo/copy/paste) that
         would otherwise fire on top of ours.
Desktop  Nothing: haptics are dropped.
Android  Not yet.
*/
package lostlink

import sdl "vendor:sdl3"

import "game"

when IS_IOS {
	// These live in ios/platform.m, linked into the same app. The library
	// import is only something to hang the declarations on: a static
	// library leaves the symbols for the app's link to resolve.
	foreign import platform_lib "system:System"

	@(default_calling_convention = "c")
	foreign platform_lib {
		ll_haptics_init             :: proc() ---
		ll_haptics_pause            :: proc(paused: b8) ---
		ll_haptic                   :: proc(intensity, sharpness: f32) ---
		ll_disable_editing_gestures :: proc(window: rawptr) ---
	}
}

platform_init :: proc(window: ^sdl.Window) {
	when IS_IOS {
		ll_haptics_init()
		props := sdl.GetWindowProperties(window)
		ui_window := sdl.GetPointerProperty(props, sdl.PROP_WINDOW_UIKIT_WINDOW_POINTER, nil)
		ll_disable_editing_gestures(ui_window)
	} else {
		_ = window
	}
}

platform_pause :: proc(paused: bool) {
	when IS_IOS do ll_haptics_pause(b8(paused))
	else do _ = paused
}

haptics_pump :: proc(g: ^game.State) {
	for h in game.take_haptics(g) {
		when IS_IOS {
			ll_haptic(h.intensity, h.sharpness)
		} else {
			_ = h
		}
	}
}
