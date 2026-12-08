/*
SDL3 "main callbacks" app. SDL owns the loop and calls these four procs:

	app_init     once, before anything else
	app_iterate  once per frame (vsync-paced)
	app_event    for every event, including iOS/Android lifecycle events
	app_quit     once, then SDL calls SDL_Quit itself

Callbacks are the model SDL recommends for iOS and Android, where the OS owns
the run loop, and the same code runs unchanged on desktop. Entry points live
in entry.odin. The infrastructure is copied from Tiny Monopole.
*/
package lostlink

import "base:runtime"
import "core:c"
import "core:log"
import sdl "vendor:sdl3"

import "game"

IS_IOS     :: ODIN_PLATFORM_SUBTARGET_IOS
IS_ANDROID :: ODIN_PLATFORM_SUBTARGET == .Android
IS_MOBILE  :: IS_IOS || IS_ANDROID

// Desktop window size, roughly an iPhone 15 held sideways, in points.
PHONE_LONG  :: 852
PHONE_SHORT :: 393

App :: struct {
	// SDL calls us through "c" procs with no Odin context, so keep one here
	// and restore it at the top of every callback.
	ctx:        runtime.Context,
	window:     ^sdl.Window,
	renderer:   ^sdl.Renderer,
	last_ticks: u64,
	paused:     bool,
	game:       game.State,
	fake:       Fake_Touch, // desktop: multi-touch from the mouse
	audio:      Audio,      // temporary synthesized sound effects
}

app_init :: proc "c" (appstate: ^rawptr, argc: c.int, argv: [^]cstring) -> sdl.AppResult {
	context = runtime.default_context()
	context.logger = log.create_console_logger() // stderr: Xcode console on iOS

	app := new(App)
	app.ctx = context
	appstate^ = app

	if !sdl.SetAppMetadata("Lost Link", "0.1.0", "com.xsand10s.lostlink") {
		log.warnf("SDL_SetAppMetadata failed: %s", sdl.GetError()) // cosmetic; keep going
	}

	// An RTS map reads best wide: the phone is held sideways, either way up.
	sdl.SetHint(sdl.HINT_ORIENTATIONS, "LandscapeLeft LandscapeRight")
	// "2": the home indicator is dimmed and every screen edge defers its
	// system gesture, so a swipe that starts at an edge reaches the game
	// first and only a second swipe goes home / opens Control Center.
	sdl.SetHint(sdl.HINT_IOS_HIDE_HOME_INDICATOR, "2")
	when !IS_MOBILE {
		// The mouse fakes fingers itself (desktop_touch.odin), so SDL must not
		// also turn clicks into touches.
		sdl.SetHint(sdl.HINT_MOUSE_TOUCH_EVENTS, "0")
	}
	// Touches never pose as the mouse either.
	sdl.SetHint(sdl.HINT_TOUCH_MOUSE_EVENTS, "0")

	if !sdl.Init({.VIDEO}) {
		log.errorf("SDL_Init failed: %s", sdl.GetError())
		return .FAILURE
	}

	flags: sdl.WindowFlags = {.HIGH_PIXEL_DENSITY}
	when IS_MOBILE {
		flags += {.FULLSCREEN, .BORDERLESS}
	} else {
		flags += {.RESIZABLE}
	}
	// On iOS the size is ignored and the window fills the screen.
	app.window = sdl.CreateWindow("Lost Link", PHONE_LONG, PHONE_SHORT, flags)
	if app.window == nil {
		log.errorf("SDL_CreateWindow failed: %s", sdl.GetError())
		return .FAILURE
	}

	app.renderer = sdl.CreateRenderer(app.window, nil) // Metal on Apple
	if app.renderer == nil {
		log.errorf("SDL_CreateRenderer failed: %s", sdl.GetError())
		return .FAILURE
	}
	sdl.SetRenderVSync(app.renderer, 1)

	game.init(&app.game, game.load_settings(), game.load_tuning())
	update_scale(app)
	platform_init(app.window)
	audio_init(&app.audio, app.game.settings)

	app.last_ticks = sdl.GetTicksNS()
	log.info("Lost Link started")
	return .CONTINUE
}

app_iterate :: proc "c" (appstate: rawptr) -> sdl.AppResult {
	app := (^App)(appstate)
	context = app.ctx

	now := sdl.GetTicksNS()
	dt := min(f64(now - app.last_ticks) / 1e9, 0.1) // clamp big gaps (debugger, background)
	app.last_ticks = now

	// iOS kills apps that render with Metal in the background.
	if app.paused do return .CONTINUE

	game.update(&app.game, dt, f64(now) / 1e9)
	haptics_pump(&app.game)
	audio_pump(&app.audio, &app.game)
	game.draw(&app.game, app.renderer)
	free_all(context.temp_allocator)
	return .CONTINUE
}

app_event :: proc "c" (appstate: rawptr, event: ^sdl.Event) -> sdl.AppResult {
	app := (^App)(appstate)
	context = app.ctx

	#partial switch event.type {
	case .QUIT:
		return .SUCCESS

	case .KEY_DOWN:
		if event.key.repeat do break
		switch event.key.key {
		case sdl.K_ESCAPE, sdl.K_AC_BACK: // Escape on desktop, Back on Android
			return .SUCCESS
		case sdl.K_F1: // dev: touch / gesture overlay
			app.game.settings.debug_overlay = !app.game.settings.debug_overlay
		}

	case .MOUSE_BUTTON_DOWN, .MOUSE_BUTTON_UP, .MOUSE_MOTION:
		when !IS_MOBILE do fake_mouse(app, event)

	case .WINDOW_RESIZED, .WINDOW_PIXEL_SIZE_CHANGED, .WINDOW_DISPLAY_SCALE_CHANGED:
		update_scale(app)

	// Touches go to the game in points, with SDL's event time.
	case .FINGER_DOWN, .FINGER_MOTION, .FINGER_UP, .FINGER_CANCELED:
		f := event.tfinger
		// A trackpad's touches are in trackpad coordinates, not the screen's.
		if sdl.GetTouchDeviceType(f.touchID) != .DIRECT do break
		phase: game.Touch_Phase
		#partial switch event.type {
		case .FINGER_DOWN:     phase = .Down
		case .FINGER_MOTION:   phase = .Move
		case .FINGER_UP:       phase = .Up
		case .FINGER_CANCELED: phase = .Cancel
		}
		w, h: c.int
		sdl.GetWindowSize(app.window, &w, &h)
		game.touch(&app.game, game.Touch_Event{
			id    = u64(f.fingerID),
			phase = phase,
			pos   = {f.x * f32(w), f.y * f32(h)},
			time  = f64(f.timestamp) / 1e9,
		})

	// Lifecycle. With main callbacks SDL delivers these here right away.
	case .WILL_ENTER_BACKGROUND:
		app.paused = true
		platform_pause(true)
		game.cancel_touches(&app.game) // fingers lifted while we were away never arrive
		log.info("background")
	case .DID_ENTER_FOREGROUND:
		app.paused = false
		platform_pause(false)
		app.last_ticks = sdl.GetTicksNS()
		log.info("foreground")
	case .LOW_MEMORY:
		log.warn("low memory")
	}
	return .CONTINUE
}

// Render pixels per point (2 or 3 on a phone), for drawing touches.
update_scale :: proc(app: ^App) {
	w, pw: c.int
	sdl.GetWindowSize(app.window, &w, nil)
	sdl.GetWindowSizeInPixels(app.window, &pw, nil)
	app.game.px_per_pt = w > 0 ? f32(pw) / f32(w) : 1
}

app_quit :: proc "c" (appstate: rawptr, result: sdl.AppResult) {
	app := (^App)(appstate)
	if app == nil do return
	context = app.ctx

	audio_quit(&app.audio)
	if app.renderer != nil do sdl.DestroyRenderer(app.renderer)
	if app.window != nil do sdl.DestroyWindow(app.window)
	log.infof("Lost Link quit: %v", result)
	free(app)
	// SDL calls SDL_Quit after this returns.
}
