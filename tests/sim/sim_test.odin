/*
Headless checks of the fixed-tick clock: each system runs at its own rate,
whatever the frame rate.

	odin test tests/sim
*/
package sim_test

import "core:testing"

import game "../../src/game"

run :: proc(s: ^game.State, seconds, fps: f64) {
	dt := 1.0 / fps
	frames := int(seconds * fps + 0.5)
	for i in 0 ..< frames do game.update(s, dt, f64(i) * dt)
}

@(test)
rates_hold_at_any_frame_rate :: proc(t: ^testing.T) {
	for fps in ([]f64{30, 60, 120, 47}) {
		s := new(game.State, context.temp_allocator)
		game.init(s)
		run(s, 10, fps)
		// 10 s at the default rates: 300 ticks, 100 mesh, 100 combat, 5 AI.
		testing.expectf(t, abs(int(s.tick) - 300) <= 1, "fps %v: %d ticks", fps, s.tick)
		testing.expectf(t, abs(int(s.runs[.Mesh]) - 100) <= 1, "fps %v: mesh ran %d", fps, s.runs[.Mesh])
		testing.expectf(t, abs(int(s.runs[.Combat]) - 100) <= 1, "fps %v: combat ran %d", fps, s.runs[.Combat])
		// Float frame times can leave the last tick a hair short.
		testing.expectf(t, s.runs[.AI] >= 4 && s.runs[.AI] <= 5, "fps %v: AI ran %d", fps, s.runs[.AI])
	}
}

@(test)
odd_rates_average_out :: proc(t: ^testing.T) {
	s := new(game.State, context.temp_allocator)
	tu := game.DEFAULT_TUNING
	tu.mesh_hz = 7
	game.init(s, game.DEFAULT_SETTINGS, tu)
	run(s, 10, 60)
	testing.expectf(t, abs(int(s.runs[.Mesh]) - 70) <= 1, "mesh ran %d", s.runs[.Mesh])
}

@(test)
a_long_stall_drops_time :: proc(t: ^testing.T) {
	s := new(game.State, context.temp_allocator)
	game.init(s)
	game.update(s, 5, 5) // a 5 s hitch (debugger, background)
	testing.expect_value(t, s.tick, u64(game.MAX_TICKS_PER_FRAME))
}
