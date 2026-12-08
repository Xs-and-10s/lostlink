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

import "../gestures"

MAX_TICKS_PER_FRAME :: 8 // after a long stall, drop time rather than spiral

State :: struct {
	settings: Settings,
	tuning:   Tuning,
	mode:     Mode, // menu, match, tutorial, sandbox (menu.odin)
	tut:      Tutorial_Progress, // tutorial.odin

	// Clock.
	tick:        u64, // fixed ticks since the match started
	accumulator: f64, // seconds not yet simulated
	frame_time:  f64, // seconds of wall time seen by update (UI animation)

	// Systems run counts: placeholders until the systems exist; the tests
	// check the schedule with them.
	runs: [System]u64,

	// The world.
	map_size: [2]f32, // u
	units:    [MAX_UNITS]Unit,
	features: [MAX_FEATURES]Feature,
	hq:       [Team]Unit_Id,
	had_hq:   [Team]bool, // the tutorial's enemy gets its HQ late

	// Per team.
	alloy:    [Team]f32,
	hack:     [Team]f32, // s of hack progress each team has on the *other* team's HQ
	ai:       [Team]AI,
	ai_teams: bit_set[Team], // teams the utility AI plays

	// The match.
	outcome:  Outcome,
	winner:   Team,
	end_time: f64, // frame_time when it ended

	// Effects for drawing only (explosions, tracers). Never read by the sim.
	effects:  [MAX_EFFECTS]Effect,
	effect_next: int,

	camera: Camera,

	// UI state driven by commands (commands.odin).
	paused:     bool,
	mesh_view:  bool,    // 4-finger hold: signal on every node
	info_unit:  Unit_Id, // 1-finger hold: info card
	overview:   bool,    // 4-finger pinch: whole map
	saved_camera: Camera, // where the overview returns to
	area:       [3]f32,  // 2-finger hold: x, y, radius in points while held (radius 0 = none)
	placing:    bool,    // 3-finger hold on open ground: a building ghost follows
	place_kind: Kind,
	place_at:   [2]f32,  // points
	dial_base:  Kind,    // the dial when a three-finger hold on it began
	dial_shown: Unit_Id, // a building whose dial the picker strip shows...
	dial_until: f64,     // ...until this frame_time
	notice:     cstring, // a short message (can't place: no alloy...)
	notice_at:  f64,

	// Screen, in render pixels. draw() fills these in.
	screen: [2]f32,
	safe:   [4]f32, // safe area x, y, w, h

	// Input (input.odin).
	px_per_pt:  f32, // render pixels per point
	recognizer: gestures.Recognizer,
	gesture_log: [GESTURE_LOG]Logged_Gesture,
	log_next:    int,

	haptics: [dynamic]Haptic,
	sounds:  bit_set[Sfx], // sound.odin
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
	s.px_per_pt = 1
	gestures.init(&s.recognizer, s.tuning.gestures)
	s.hq = {.Player = NO_UNIT, .Enemy = NO_UNIT}
	s.info_unit = NO_UNIT
	s.dial_shown = NO_UNIT
	s.place_kind = .Tower
	s.mode = mode_from_scenario(settings.scenario)
	switch s.mode {
	case .Sandbox:  setup_sandbox(s)
	case .Match:    setup_match(s)
	case .Tutorial: setup_tutorial(s)
	case .Menu:
		setup_match(s)
		s.ai_teams = {.Player, .Enemy} // AI vs AI behind the menu
	}
	mesh_tick(s)
}

// Start `mode` afresh, with the same settings and tuning.
start :: proc(s: ^State, mode: Mode) {
	settings, tuning, px, screen, safe := s.settings, s.tuning, s.px_per_pt, s.screen, s.safe
	gestures.destroy(&s.recognizer)
	delete(s.haptics)
	s^ = {}
	settings.scenario = MODE_SCENARIO[mode]
	init(s, settings, tuning)
	s.px_per_pt, s.screen, s.safe = px, screen, safe
}

MODE_SCENARIO := [Mode]string{
	.Menu     = "menu",
	.Match    = "match",
	.Tutorial = "tutorial",
	.Sandbox  = "sandbox",
}

// The same mode again.
restart :: proc(s: ^State) {
	start(s, s.mode)
}

// Called once per frame with the real elapsed time, and the clock touches
// are stamped with (seconds).
update :: proc(s: ^State, dt: f64, now: f64) {
	s.frame_time += dt
	input_update(s, now)
	menu_update(s)
	tutorial_update(s)
	if s.paused {
		s.accumulator = 0
		return
	}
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
	dt := 1 / f32(t.sim_hz)
	s.tick += 1
	if every(s.tick, f64(t.sim_hz) / f64(t.mesh_hz)) {
		s.runs[.Mesh] += 1
		mesh_tick(s)
	}
	if every(s.tick, f64(t.sim_hz) / f64(t.combat_hz)) {
		s.runs[.Combat] += 1
		cdt := f32(t.combat_hz) > 0 ? 1 / f32(t.combat_hz) : dt
		combat_tick(s, cdt)
		victory_tick(s, cdt)
	}
	if every(s.tick, t.ai_period * f64(t.sim_hz)) {
		s.runs[.AI] += 1
		ai_tick(s)
	}
	feral_tick(s, dt)
	economy_tick(s, dt)
	s.runs[.Movement] += 1
	movement_tick(s, dt)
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
