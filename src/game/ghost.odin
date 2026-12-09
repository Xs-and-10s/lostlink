/*
The tutorial's ghost hand: translucent fingertips that act out the step's
gesture, on a loop, where it should happen. It hides while you're
touching the screen, so it never sits on top of your own fingers' feedback.
Temporary looks, like the rest, until the visual pass.
*/
package game

import "core:math"
import "core:math/linalg"
import sdl "vendor:sdl3"

Ghost_Motion :: enum u8 {
	None,
	Tap,
	Hold,
	Drag,      // fingers slide together (pan, swipe)
	Spread,    // fingers move apart (zoom in)
	Loop,      // one finger draws a clockwise loop
	Hold_Twist,// hold still, then turn (pickers)
	Hold_Loop, // hold, then loop (arming)
}

Ghost :: struct {
	digits: int,
	motion: Ghost_Motion,
	degrees: f32,                         // Hold_Twist: how far to turn
	at:     proc(s: ^State) -> ([2]f32, bool), // world position; nil = middle of the screen
}

GHOST_PERIOD :: 2.4 // s per loop of the animation

// One per tutorial step, in order.
TUTORIAL_GHOSTS := [len(TUTORIAL_STEPS)]Ghost{
	{2, .Drag, 0, nil},
	{2, .Spread, 0, nil},
	{1, .Tap, 0, proc(s: ^State) -> ([2]f32, bool) { return own_pos(s, .Wasp) }},
	{1, .Tap, 0, proc(s: ^State) -> ([2]f32, bool) {
		p, ok := own_pos(s, .Wasp)
		return p + {6, 4}, ok
	}},
	{1, .Loop, 0, proc(s: ^State) -> ([2]f32, bool) { return own_pos(s, .Bumbler) }},
	{4, .Hold, 0, nil},
	{1, .Tap, 0, proc(s: ^State) -> ([2]f32, bool) { return TUT_PAST_EDGE + {3, 0}, true }},
	{},
	{3, .Hold_Twist, 80, proc(s: ^State) -> ([2]f32, bool) { return TUT_HOME_RUIN + {-4, -3}, true }},
	{},
	{1, .Tap, 0, proc(s: ^State) -> ([2]f32, bool) { return TUT_HOME_RUIN, true }},
	{3, .Hold, 0, proc(s: ^State) -> ([2]f32, bool) { return linalg.lerp(TUT_FAR_RUIN, TUT_HQ, f32(0.4)), true }},
	{1, .Tap, 0, proc(s: ^State) -> ([2]f32, bool) { return TUT_FAR_RUIN, true }},
	{3, .Hold_Twist, 40, proc(s: ^State) -> ([2]f32, bool) { return TUT_HQ + {8, -10}, true }},
	{3, .Hold_Twist, 40, proc(s: ^State) -> ([2]f32, bool) { return own_pos(s, .Factory) }},
	{1, .Tap, 0, proc(s: ^State) -> ([2]f32, bool) {
		for id in s.tut.patrol do if u := unit(s, id); u != nil do return u.pos, true
		return {}, false
	}},
	{1, .Hold_Loop, 0, proc(s: ^State) -> ([2]f32, bool) { return own_pos(s, .Bumbler) }},
	{1, .Loop, 0, proc(s: ^State) -> ([2]f32, bool) {
		if u := unit(s, s.tut.target); u != nil do return u.pos, true
		return {}, false
	}},
	{1, .Tap, 0, proc(s: ^State) -> ([2]f32, bool) { return TUT_ENEMY_HQ + {-4, 0}, true }},
}

draw_ghost :: proc(r: ^sdl.Renderer, s: ^State) {
	if s.mode != .Tutorial || tutorial_done(s) || s.recognizer.state != .Idle do return
	g := TUTORIAL_GHOSTS[s.tut.step]
	if g.motion == .None do return
	c := s.screen / 2
	if g.at != nil {
		p, ok := g.at(s)
		if !ok do return
		c = to_px(s, p)
	}
	// Stay on screen, clear of the instruction panel.
	c.x = clamp(c.x, pt(s, 80), s.screen.x - pt(s, 80))
	c.y = clamp(c.y, s.safe[1] + pt(s, 120), s.screen.y - pt(s, 80))

	t := f32(math.mod(s.frame_time - s.tut.step_time, GHOST_PERIOD) / GHOST_PERIOD)
	// Down from 0.15 to 0.85 of the loop; fades at both ends.
	down := t >= 0.15 && t <= 0.85
	fade := clamp(min(t / 0.12, (1 - t) / 0.12), 0, 1)
	k := clamp((t - 0.15) / 0.7, 0, 1) // progress while down

	spread := pt(s, 26)
	centre := c
	turn: f32 = 0
	trail: [33][2]f32
	trail_n := 0
	switch g.motion {
	case .None, .Tap, .Hold:
	case .Drag:
		centre = c + {pt(s, 70) * (1 - 2 * smooth(k)), 0}
		trail[0], trail[1] = c + {pt(s, 70), 0}, centre
		trail_n = 2
	case .Spread:
		spread = pt(s, 18) + pt(s, 50) * smooth(k)
	case .Loop, .Hold_Loop:
		start: f32 = g.motion == .Hold_Loop ? 0.3 : 0
		lk := clamp((k - start) / (1 - start), 0, 1)
		rad := pt(s, 60)
		for i in 0 ..= 32 {
			a := -math.PI / 2 + math.TAU * 1.05 * lk * f32(i) / 32
			trail[i] = c + rad * [2]f32{math.cos(a), math.sin(a)}
		}
		trail_n = lk > 0 ? 33 : 0
		a := -math.PI / 2 + math.TAU * 1.05 * lk
		centre = c + rad * [2]f32{math.cos(a), math.sin(a)}
	case .Hold_Twist:
		turn = math.to_radians(g.degrees) * smooth(clamp((k - 0.35) / 0.65, 0, 1))
	}

	white := [4]f32{1, 1, 1, 1}
	// Player blue, paled, so it reads as "you" but not as a unit (Mark).
	tint := linalg.lerp(TEAM_COLOR[.Player], white, s.settings.ghost_pale)
	alpha := s.settings.ghost_alpha
	if trail_n >= 2 {
		set_color(r, with_alpha(tint, alpha * fade))
		for i in 1 ..< trail_n do sdl.RenderLine(r, trail[i - 1].x, trail[i - 1].y, trail[i].x, trail[i].y)
	}
	// A press: the hold ring fills for holds.
	if down && (g.motion == .Hold || g.motion == .Hold_Twist || g.motion == .Hold_Loop) {
		hk := g.motion == .Hold ? k : clamp(k / 0.3, 0, 1)
		arc(r, centre, g.digits == 4 ? pt(s, 80) : spread + pt(s, 24), -math.PI / 2, math.TAU * hk, with_alpha({1, 0.85, 0.5, 1}, 0.7 * fade))
	}
	tap_pulse: f32 = 1
	if g.motion == .Tap {
		down = t >= 0.35 && t <= 0.5
		tap_pulse = down ? 0.8 : 1
	}
	for i in 0 ..< g.digits {
		p := centre
		if g.digits == 4 {
			// Four fingertips side by side in a hand's natural arc, the
			// outer two a little lower (Mark), not a diamond.
			side := f32(i) - 1.5
			off := [2]f32{side * pt(s, 36), (abs(side) - 0.5) * pt(s, 12)}
			c, sn := math.cos(turn), math.sin(turn)
			p += {off.x * c - off.y * sn, off.x * sn + off.y * c}
		} else if g.digits > 1 {
			a := -math.PI / 2 + turn + f32(i) / f32(g.digits) * math.TAU
			p += spread * [2]f32{math.cos(a), math.sin(a)}
		}
		rad := pt(s, 15) * tap_pulse
		if down do fill_poly(r, p, rad, 16, 0, with_alpha(tint, alpha * fade))
		else do fill_poly(r, p, rad, 16, 0, with_alpha(tint, alpha * 0.35 * fade))
		ring(r, p, rad + pt(s, 1), with_alpha(white, (down ? 0.55 : 0.3) * fade)) // soft white rim
	}
}

smooth :: proc(x: f32) -> f32 {
	return x * x * (3 - 2 * x)
}
