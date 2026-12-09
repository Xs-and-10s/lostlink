/*
The tutorial: ten short lessons on a small, quiet map (Mark approved the
outline 2026-12-08). Each step shows one instruction at the top, a pulsing
marker where to act, and moves on by itself once its condition holds. SKIP
moves on regardless. The enemy has no AI here; the tutorial spawns what
each lesson needs. Their HQ only appears for the last lesson, so until then
their drones have no mesh to fly home to: they're feral and stay to fight.

	1 Camera  2 Select and move  3 Lasso  4 The Mesh  5 Income
	6 Reach   7 Production       8 Fight  9 Bumbler bombs  10 Win

Commands and the camera feed a few counters (Tutorial_Progress) that the
steps read; they're cheap, so they run in every mode.
*/
package game

import "core:math"
import "core:math/linalg"
import sdl "vendor:sdl3"

Tutorial_Progress :: struct {
	step:       int,
	step_time:  f64, // frame_time when the step began
	alloy_mark: f32, // alloy when the step began
	wasp_mark:  int, // Wasps when the step began
	panned:     f32, // points of two-finger pan
	zoomed:     f32, // sum of |log(zoom step)|
	lassos:     int,
	mesh_viewed: bool,
	feral_seen:  bool,
	wasp_start:  [2]f32,
	target:      Unit_Id, // what this step is about (a patrol drone, a target)
	patrol:      [2]Unit_Id,
}

Tutorial_Step :: struct {
	lesson: cstring,
	text:   [2]cstring, // two lines
	enter:  proc(s: ^State),
	done:   proc(s: ^State) -> bool,
	marker: proc(s: ^State) -> ([2]f32, bool), // world position to pulse at
	skip:   proc(s: ^State) -> bool, // leave this step out
}

// The tutorial map: 120x70, your HQ west, a home ruin, a far ruin out of
// reach, and a lone enemy HQ east (no AI) to hack at the end.
TUT_HQ        :: [2]f32{15, 35}
TUT_HOME_RUIN :: [2]f32{25, 47}
TUT_FAR_RUIN  :: [2]f32{40, 20}
TUT_ENEMY_HQ  :: [2]f32{60, 35}
TUT_PAST_EDGE :: [2]f32{45, 38}

setup_tutorial :: proc(s: ^State) {
	s.map_size = {120, 70}
	spawn(s, .HQ, .Player, TUT_HQ)
	spawn(s, .Bumbler, .Player, {19, 40})
	spawn(s, .Bumbler, .Player, {20, 38})
	spawn(s, .Bumbler, .Player, {18, 42})
	spawn(s, .Wasp, .Player, {21, 31})
	s.alloy[.Player] = s.tuning.economy.start_alloy
	add_feature(s, .Ruin, TUT_HOME_RUIN, s.tuning.economy.ruin_scrap)
	add_feature(s, .Ruin, TUT_FAR_RUIN, s.tuning.economy.ruin_scrap)
	for p in ([?][2]f32{{8, 8}, {11, 6}, {9, 62}, {30, 64}, {50, 6}, {80, 60}, {85, 10}}) {
		add_feature(s, .Tree, p, 100)
	}
	s.camera = {center = {30, 35}, zoom = 10}
	s.ai_teams = {}
	s.tut = {target = NO_UNIT, patrol = {NO_UNIT, NO_UNIT}}
	tutorial_enter(s)
}

TUTORIAL_STEPS := [?]Tutorial_Step{
	// 1 Camera
	{"1/10 CAMERA", {"Drag with TWO fingers to move the camera.", ""},
		nil, proc(s: ^State) -> bool { return s.tut.panned >= s.settings.tutorial_pan }, nil, nil},
	{"1/10 CAMERA", {"Pinch or spread two fingers to zoom.", ""},
		nil, proc(s: ^State) -> bool { return s.tut.zoomed >= math.ln(1 + s.settings.tutorial_zoom) }, nil, nil},
	// 2 Select and move
	{"2/10 SELECT AND MOVE", {"Tap your Wasp (the gun drone) to select it.", ""},
		nil, proc(s: ^State) -> bool { return any_own(s, .Wasp, proc(u: ^Unit) -> bool { return u.selected }) },
		proc(s: ^State) -> ([2]f32, bool) { return own_pos(s, .Wasp) }, nil},
	{"2/10 SELECT AND MOVE", {"Now tap open ground to fly it there.", ""},
		proc(s: ^State) { if p, ok := own_pos(s, .Wasp); ok do s.tut.wasp_start = p },
		proc(s: ^State) -> bool {
			p, ok := own_pos(s, .Wasp)
			return ok && linalg.distance(p, s.tut.wasp_start) >= 6
		}, nil, nil},
	// 3 Lasso
	{"3/10 LASSO", {"Draw a loop CLOCKWISE around your Bumblers", "with one finger to select them all."},
		nil, proc(s: ^State) -> bool { return s.tut.lassos > 0 && selected_bumblers(s) >= 2 },
		proc(s: ^State) -> ([2]f32, bool) { return own_pos(s, .Bumbler) }, nil},
	// 4 The Mesh
	{"4/10 THE MESH", {"Hold FOUR fingers to see your mesh:", "every drone's signal strength."},
		nil, proc(s: ^State) -> bool { return s.tut.mesh_viewed && !s.mesh_view }, nil, nil},
	{"4/10 THE MESH", {"Fly your Wasp east, past the marker.", "Below 30% signal a drone goes FERAL."},
		proc(s: ^State) { s.tut.feral_seen = false },
		proc(s: ^State) -> bool { return s.tut.feral_seen },
		proc(s: ^State) -> ([2]f32, bool) { return TUT_PAST_EDGE, true }, nil},
	{"4/10 THE MESH", {"Feral drones ignore you and act on instinct.", "Watch it find its own way back into signal."},
		nil, proc(s: ^State) -> bool { return !any_own_feral(s) }, nil, nil},
	// 5 Income
	{"5/10 INCOME", {"Hold THREE fingers on open ground: a building appears.", "Twist to SCRAPYARD, slide it near the ruin, lift."},
		nil, proc(s: ^State) -> bool { return count_units(s, .Player, .Scrapyard, built_only = false) > 0 },
		proc(s: ^State) -> ([2]f32, bool) { return TUT_HOME_RUIN, true }, nil},
	{"5/10 INCOME", {"Your Bumblers build it: more Bumblers build faster.", "Scrap becomes alloy only at a Scrapyard."},
		nil, proc(s: ^State) -> bool { return count_units(s, .Player, .Scrapyard) > 0 },
		proc(s: ^State) -> ([2]f32, bool) { return own_pos(s, .Scrapyard) }, nil},
	{"5/10 INCOME", {"Select your Bumblers, then tap the ruin to harvest.", "Earn 50 alloy."},
		proc(s: ^State) { s.tut.alloy_mark = s.alloy[.Player] },
		proc(s: ^State) -> bool { return s.alloy[.Player] >= s.tut.alloy_mark + 50 },
		proc(s: ^State) -> ([2]f32, bool) { return TUT_HOME_RUIN, true }, nil},
	// 6 Reach
	{"6/10 REACH", {"That ruin is out of your mesh. Place a TOWER", "toward it (three-finger hold): towers carry signal."},
		proc(s: ^State) { s.alloy[.Player] = max(s.alloy[.Player], 150) },
		proc(s: ^State) -> bool { return count_units(s, .Player, .Tower) > 0 },
		proc(s: ^State) -> ([2]f32, bool) { return TUT_FAR_RUIN, true }, nil},
	{"6/10 REACH", {"Now send Bumblers to harvest the far ruin.", ""},
		nil, proc(s: ^State) -> bool { return any_own(s, .Bumbler, proc(u: ^Unit) -> bool {
			return u.order == .Harvest && u.carry > 0 && linalg.distance(u.pos, TUT_FAR_RUIN) < 5
		}) },
		proc(s: ^State) -> ([2]f32, bool) { return TUT_FAR_RUIN, true }, nil},
	// 7 Production
	{"7/10 PRODUCTION", {"Build a FACTORY: three-finger hold, twist to Factory.", "(We topped up your alloy.)"},
		proc(s: ^State) { s.alloy[.Player] = max(s.alloy[.Player], 400) },
		proc(s: ^State) -> bool { return count_units(s, .Player, .Factory) > 0 }, nil, nil},
	{"7/10 PRODUCTION", {"Hold THREE fingers on the Factory and twist to WASP.", "Then a THREE-finger tap on it queues one."},
		proc(s: ^State) {
			s.tut.wasp_mark = count_units(s, .Player, .Wasp)
			s.alloy[.Player] = max(s.alloy[.Player], 150)
		},
		proc(s: ^State) -> bool { return count_units(s, .Player, .Wasp) > s.tut.wasp_mark },
		proc(s: ^State) -> ([2]f32, bool) { return own_pos(s, .Factory) }, nil},
	// 8 Fight
	{"8/10 FIGHT", {"Feral enemy Wasps (follow the marker)! Select your Wasps,", "tap an enemy to attack, or SWIPE from them to attack-move."},
		proc(s: ^State) {
			a := anchor(s)
			// Far enough off to spot them coming (Mark's playtest: next to a
			// building they were hard to see and caught Bumblers).
			s.tut.patrol = {spawn(s, .Wasp, .Enemy, a + {18, 6}), spawn(s, .Wasp, .Enemy, a + {19, 3})}
			for id in s.tut.patrol do if u := unit(s, id); u != nil do u.hp = 40
		},
		proc(s: ^State) -> bool { return unit(s, s.tut.patrol[0]) == nil && unit(s, s.tut.patrol[1]) == nil },
		proc(s: ^State) -> ([2]f32, bool) {
			for id in s.tut.patrol do if u := unit(s, id); u != nil do return u.pos, true
			return {}, false
		}, nil},
	// 9 Bumbler bombs
	{"9/10 BUMBLER BOMBS", {"Hold ONE finger on a Bumbler, then without lifting", "loop around your Bumblers to ARM them (10 alloy each)."},
		proc(s: ^State) {
			s.alloy[.Player] = max(s.alloy[.Player], 50)
			top_up_bumblers(s)
		},
		proc(s: ^State) -> bool { return any_own(s, .Bumbler, proc(u: ^Unit) -> bool { return u.armed || u.arming }) },
		proc(s: ^State) -> ([2]f32, bool) { return own_pos(s, .Bumbler) },
		proc(s: ^State) -> bool { return s.tuning.combat.always_armed }},
	{"9/10 BUMBLER BOMBS", {"Bumblers have one sting. Select them, loop CLOCKWISE", "around the lost enemy Relay: they dive and blow up."},
		proc(s: ^State) {
			top_up_bumblers(s)
			s.tut.target = spawn(s, .Relay, .Enemy, anchor(s) + {10, -4})
		},
		proc(s: ^State) -> bool { return unit(s, s.tut.target) == nil },
		proc(s: ^State) -> ([2]f32, bool) {
			if u := unit(s, s.tut.target); u != nil do return u.pos, true
			return {}, false
		}, nil},
	// 10 Win
	{"10/10 WIN", {"HACK their HQ: build Towers toward it, then hold its", "ring with linked drones: 30 s, faster with more."},
		proc(s: ^State) {
			s.alloy[.Player] = max(s.alloy[.Player], 300)
			// Leftovers from skipped lessons would link to the new HQ and
			// contest the hack.
			for &u in s.units do if u.alive && u.team == .Enemy do u.alive = false
			spawn(s, .HQ, .Enemy, TUT_ENEMY_HQ)
		},
		proc(s: ^State) -> bool { return s.outcome != .Playing && s.winner == .Player },
		proc(s: ^State) -> ([2]f32, bool) { return TUT_ENEMY_HQ, true }, nil},
}

tutorial_done :: proc(s: ^State) -> bool {
	return s.tut.step >= len(TUTORIAL_STEPS)
}

tutorial_enter :: proc(s: ^State) {
	s.tut.step_time = s.frame_time
	for !tutorial_done(s) && TUTORIAL_STEPS[s.tut.step].skip != nil && TUTORIAL_STEPS[s.tut.step].skip(s) {
		s.tut.step += 1
	}
	if tutorial_done(s) do return
	if f := TUTORIAL_STEPS[s.tut.step].enter; f != nil do f(s)
}

tutorial_next :: proc(s: ^State) {
	if tutorial_done(s) do return
	s.tut.step += 1
	tutorial_enter(s)
	haptic(s, 0.6, 0.5)
	sound(s, .Lesson)
}

// Once a frame in the tutorial: watch for feral drones, advance steps.
tutorial_update :: proc(s: ^State) {
	if s.mode != .Tutorial || tutorial_done(s) do return
	if any_own_feral(s) do s.tut.feral_seen = true
	// A short beat on each step, so one gesture can't clear two steps.
	if s.frame_time - s.tut.step_time < 0.5 do return
	if TUTORIAL_STEPS[s.tut.step].done(s) do tutorial_next(s)
}

any_own :: proc(s: ^State, kind: Kind, pred: proc(u: ^Unit) -> bool) -> bool {
	for &u in s.units do if u.alive && u.team == .Player && u.kind == kind && pred(&u) do return true
	return false
}

// Back to 3 Bumblers by the HQ, so a lost fight can't block the lesson.
top_up_bumblers :: proc(s: ^State) {
	hq := unit(s, s.hq[.Player])
	if hq == nil do return
	for i := count_units(s, .Player, .Bumbler); i < 3; i += 1 {
		spawn(s, .Bumbler, .Player, hq.pos + {4, f32(i) * 1.5 - 1.5})
	}
}

any_own_feral :: proc(s: ^State) -> bool {
	for &u in s.units do if u.alive && u.team == .Player && u.feral do return true
	return false
}

// The middle of your units of `kind`.
own_pos :: proc(s: ^State, kind: Kind) -> ([2]f32, bool) {
	sum: [2]f32
	n := 0
	for &u in s.units do if u.alive && u.team == .Player && u.kind == kind {
		sum += u.pos
		n += 1
	}
	if n == 0 do return {}, false
	return sum / f32(n), true
}

// Where trouble shows up: by your newest Tower, else east of your HQ.
anchor :: proc(s: ^State) -> [2]f32 {
	for i := len(s.units) - 1; i >= 0; i -= 1 {
		u := &s.units[i]
		if u.alive && u.team == .Player && u.kind == .Tower do return u.pos
	}
	return TUT_HQ + {12, 0}
}

// The instruction panel, the marker and SKIP.
draw_tutorial :: proc(r: ^sdl.Renderer, s: ^State) {
	k := s.px_per_pt
	col := TEAM_COLOR[.Player]
	cx := s.screen.x / 2
	y := s.safe[1] + pt(s, 8)
	if tutorial_done(s) {
		text_centered(r, s, cx, y, "TUTORIAL COMPLETE", col)
		text_centered(r, s, cx, y + pt(s, 14), "You're ready for a match. Tap for the menu.", {1, 1, 1, 0.8})
		return
	}
	st := TUTORIAL_STEPS[s.tut.step]
	panel := sdl.FRect{cx - pt(s, 200), y - pt(s, 4), pt(s, 400), pt(s, 46)}
	set_color(r, with_alpha(GROUND, 0.85))
	sdl.RenderFillRect(r, &panel)
	set_color(r, with_alpha(col, 0.5))
	sdl.RenderRect(r, &panel)
	text_centered(r, s, cx, y, st.lesson, col)
	text_centered(r, s, cx, y + pt(s, 13), st.text[0], {1, 1, 1, 0.9})
	if st.text[1] != "" do text_centered(r, s, cx, y + pt(s, 25), st.text[1], {1, 1, 1, 0.9})

	if st.marker != nil {
		if p, ok := st.marker(s); ok {
			c := to_px(s, p)
			pulse := 0.5 + 0.5 * math.sin(f32(s.frame_time) * 6)
			// Off screen: an arrow at the edge, pointing at it.
			m := pt(s, 30)
			lo := [2]f32{s.safe[0] + m, s.safe[1] + m}
			hi := [2]f32{s.safe[0] + s.safe[2] - m, s.safe[1] + s.safe[3] - m}
			if c.x < lo.x || c.y < lo.y || c.x > hi.x || c.y > hi.y {
				mid := s.screen / 2
				d := linalg.normalize(c - mid)
				// Walk from the middle toward it until the edge box.
				tx := d.x != 0 ? ((d.x > 0 ? hi.x : lo.x) - mid.x) / d.x : 1e9
				ty := d.y != 0 ? ((d.y > 0 ? hi.y : lo.y) - mid.y) / d.y : 1e9
				e := mid + d * min(tx, ty)
				side := [2]f32{-d.y, d.x}
				sz := pt(s, 14 + 4 * pulse)
				fill_tri(r, e + d * sz, e - d * sz * 0.5 + side * sz * 0.7, e - d * sz * 0.5 - side * sz * 0.7, with_alpha({1, 0.85, 0.5, 1}, 0.6 + 0.4 * pulse))
				draw_button(r, s, .Skip, "SKIP")
				return
			}
			rad := pt(s, 22 + 6 * pulse)
			ring(r, c, rad, with_alpha({1, 0.85, 0.5, 1}, 0.5 + 0.5 * pulse))
			ring(r, c, rad + pt(s, 3), with_alpha({1, 0.85, 0.5, 1}, 0.3))
		}
	}
	draw_button(r, s, .Skip, "SKIP")
	_ = k
}
