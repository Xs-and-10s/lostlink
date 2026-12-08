/*
The one central game state, and the fixed-tick clock that drives it.

State is plain data that every system reads and writes, so it is easy to
save, replay and later sync for multiplayer. Nothing in it points at SDL.

The simulation advances in fixed ticks of 1/sim_hz seconds, whatever the
frame rate. Each system runs every Nth tick at its own rate (tuning.json5):
movement every tick, mesh and combat at about 10 Hz, the enemy commander
about every 2 s. Rendering and UI run every frame, outside the tick.
*/
package game

import "core:math"

MAX_TICKS_PER_FRAME :: 8 // after a long stall, drop time rather than spiral

State :: struct {
	settings: Settings,
	tuning:   Tuning,

	// Clock.
	tick:        u64, // fixed ticks since the match started
	accumulator: f64, // seconds not yet simulated
	frame_time:  f64, // seconds of wall time seen by update (UI animation)

	// Systems run counts: placeholders until the systems exist; the tests
	// check the schedule with them.
	runs: [System]u64,

	// Screen, in render pixels. draw() fills these in.
	screen: [2]f32,
	safe:   [4]f32, // safe area x, y, w, h

	// Raw touches, for the debug overlay until the gesture module owns them.
	touches: [MAX_TOUCHES]Touch,

	haptics: [dynamic]Haptic,
}

System :: enum {
	Movement,
	Mesh,
	Combat,
	AI,
}

init :: proc(s: ^State, settings := DEFAULT_SETTINGS, tuning := DEFAULT_TUNING) {
	s.settings = settings
	s.tuning = sanitize_tuning(tuning)
}

// Called once per frame with the real elapsed time.
update :: proc(s: ^State, dt: f64) {
	s.frame_time += dt
	step := 1.0 / f64(s.tuning.sim_hz)
	s.accumulator += dt
	n := 0
	for s.accumulator >= step {
		s.accumulator -= step
		sim_tick(s)
		n += 1
		if n >= MAX_TICKS_PER_FRAME {
			s.accumulator = 0
			break
		}
	}
}

// One fixed tick. The order is fixed so a replay of the same inputs gives the
// same match.
sim_tick :: proc(s: ^State) {
	t := &s.tuning
	s.tick += 1
	s.runs[.Movement] += 1
	if every(s.tick, f64(t.sim_hz) / f64(t.mesh_hz)) do s.runs[.Mesh] += 1
	if every(s.tick, f64(t.sim_hz) / f64(t.combat_hz)) do s.runs[.Combat] += 1
	if every(s.tick, t.ai_period * f64(t.sim_hz)) do s.runs[.AI] += 1
}

// True on the ticks where a system with a period of `period` ticks runs.
// Periods that aren't whole ticks (sim 30 Hz, mesh 7 Hz) still average out.
every :: proc(tick: u64, period: f64) -> bool {
	p := max(period, 1)
	return math.floor(f64(tick) / p) != math.floor(f64(tick - 1) / p)
}

// Seconds of simulated time.
sim_time :: proc(s: ^State) -> f64 {
	return f64(s.tick) / f64(s.tuning.sim_hz)
}

// ---------------------------------------------------------------------------
// Touches. The app hands every SDL finger event here, in render pixels.

MAX_TOUCHES :: 10

Touch_Phase :: enum u8 {
	Down,
	Move,
	Up,
	Cancel,
}

Touch_Event :: struct {
	id:    u64,
	phase: Touch_Phase,
	pos:   [2]f32, // render pixels
	time:  f64,    // seconds, SDL's clock
}

Touch :: struct {
	active: bool,
	id:     u64,
	pos:    [2]f32,
	start:  [2]f32,
}

touch :: proc(s: ^State, e: Touch_Event) {
	switch e.phase {
	case .Down:
		for &t in s.touches {
			if !t.active {
				t = {active = true, id = e.id, pos = e.pos, start = e.pos}
				return
			}
		}
	case .Move:
		for &t in s.touches do if t.active && t.id == e.id do t.pos = e.pos
	case .Up, .Cancel:
		for &t in s.touches do if t.active && t.id == e.id do t.active = false
	}
}

cancel_touches :: proc(s: ^State) {
	for &t in s.touches do t.active = false
}

// ---------------------------------------------------------------------------
// Haptics: queued by the game, played by the platform layer (src/platform.odin).

Haptic :: struct {
	intensity: f32, // 0..1
	sharpness: f32, // 0 dull .. 1 crisp
}

haptic :: proc(s: ^State, intensity, sharpness: f32) {
	if !s.settings.haptics do return
	append(&s.haptics, Haptic{clamp(intensity * s.settings.haptic_strength, 0, 1), sharpness})
}

// The haptics queued since the last call. Valid until the next call.
take_haptics :: proc(s: ^State) -> []Haptic {
	out := make([]Haptic, len(s.haptics), context.temp_allocator)
	copy(out, s.haptics[:])
	clear(&s.haptics)
	return out
}
