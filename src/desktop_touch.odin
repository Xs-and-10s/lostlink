/*
Desktop only: fake multi-touch from the mouse, so every gesture can be tried
without a phone.

	drag              1 finger
	hold 2 / 3 / 4    while pressing the button: that many fingers, in a ring
	                  around the cursor (they all follow it: tap, hold,
	                  swipe, encircle)
	+ Shift           mouse up/down pulls the ring in or out (pinch, spread)
	+ Ctrl            mouse left/right turns the ring (rotate)

Real touchscreens still work: SDL's finger events go through as usual.
Mouse-as-touch (SDL_HINT_MOUSE_TOUCH_EVENTS) is off on desktop so the mouse
reaches us only here.
*/
package lostlink

import "core:math"
import sdl "vendor:sdl3"

import "game"

FAKE_ID_BASE :: 0xFA4E_0000
FAKE_RADIUS  :: f32(40) // pt

Fake_Touch :: struct {
	down:   bool,
	n:      int,
	center: [2]f32, // points
	radius: f32,
	angle:  f32,
	last:   [2]f32,
}

fake_digits :: proc() -> int {
	keys := sdl.GetKeyboardState(nil)
	if keys[sdl.Scancode._4] do return 4
	if keys[sdl.Scancode._3] do return 3
	if keys[sdl.Scancode._2] do return 2
	return 1
}

fake_positions :: proc(f: ^Fake_Touch, i: int) -> [2]f32 {
	if f.n == 1 do return f.center
	a := f.angle + f32(i) / f32(f.n) * math.TAU
	return f.center + f.radius * [2]f32{math.cos(a), math.sin(a)}
}

fake_send :: proc(app: ^App, phase: game.Touch_Phase, time: f64) {
	f := &app.fake
	for i in 0 ..< f.n {
		game.touch(&app.game, {id = FAKE_ID_BASE + u64(i), phase = phase, pos = fake_positions(f, i), time = time})
	}
}

fake_mouse :: proc(app: ^App, event: ^sdl.Event) {
	f := &app.fake
	#partial switch event.type {
	case .MOUSE_BUTTON_DOWN:
		if event.button.button != sdl.BUTTON_LEFT || f.down do return
		f^ = {down = true, n = fake_digits(), center = {event.button.x, event.button.y}, radius = FAKE_RADIUS, angle = 0.3}
		f.last = f.center
		fake_send(app, .Down, f64(event.button.timestamp) / 1e9)
	case .MOUSE_MOTION:
		if !f.down do return
		m := [2]f32{event.motion.x, event.motion.y}
		d := m - f.last
		f.last = m
		mods := sdl.GetModState()
		if .LSHIFT in mods || .RSHIFT in mods {
			f.radius = max(f.radius - d.y * 0.5, 4)
		} else if .LCTRL in mods || .RCTRL in mods {
			f.angle += d.x * 0.01
		} else {
			f.center += d
		}
		fake_send(app, .Move, f64(event.motion.timestamp) / 1e9)
	case .MOUSE_BUTTON_UP:
		if event.button.button != sdl.BUTTON_LEFT || !f.down do return
		fake_send(app, .Up, f64(event.button.timestamp) / 1e9)
		f.down = false
	}
}
