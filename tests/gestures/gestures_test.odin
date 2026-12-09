/*
The gesture recognizer, driven by synthetic touch sequences: every motion at
every finger count it applies to, plus the edge cases (sloppy chords, late
fingers, cancels, a swipe that becomes a loop).

	odin test tests/gestures
*/
package gestures_test

import "core:math"
import "core:testing"

import g "../../src/gestures"

Vec2 :: g.Vec2
FPS  :: 60.0
CENTER :: Vec2{400, 200}
SPREAD :: f32(40) // pt from the centroid to each finger

// Where each of n fingers is at u in 0..1 of the gesture.
Path :: #type proc(i, n: int, u: f32, data: rawptr) -> Vec2

// Fingers n around `c` at distance `rad`, starting at angle `a0`.
ring :: proc(i, n: int, c: Vec2, rad, a0: f32) -> Vec2 {
	if n == 1 do return c
	a := a0 + f32(i) / f32(n) * math.TAU
	return c + rad * Vec2{math.cos(a), math.sin(a)}
}

// Plays one gesture: fingers land `stagger` s apart, move along `path` for
// `secs`, lift together. Returns every event, in order.
play :: proc(n: int, secs: f64, path: Path, data: rawptr = nil, stagger := 0.01, lift_stagger := 0.01, cfg := g.DEFAULT_CONFIG) -> [dynamic]g.Event {
	r: g.Recognizer
	g.init(&r, cfg)
	out: [dynamic]g.Event
	collect :: proc(r: ^g.Recognizer, out: ^[dynamic]g.Event) {
		for e in g.take_events(r) do append(out, e)
	}
	t := 1.0
	for i in 0 ..< n {
		g.feed(&r, {id = u64(i + 1), phase = .Down, pos = path(i, n, 0, data), time = t + f64(i) * stagger})
		collect(&r, &out)
	}
	t += f64(n - 1) * stagger
	steps := max(int(secs * FPS), 1)
	for s in 1 ..= steps {
		t += 1 / FPS
		u := f32(s) / f32(steps)
		for i in 0 ..< n {
			g.feed(&r, {id = u64(i + 1), phase = .Move, pos = path(i, n, u, data), time = t})
		}
		g.update(&r, t)
		collect(&r, &out)
	}
	for i in 0 ..< n {
		g.feed(&r, {id = u64(i + 1), phase = .Up, pos = path(i, n, 1, data), time = t + f64(i) * lift_stagger})
		collect(&r, &out)
	}
	g.destroy(&r)
	return out
}

still :: proc(i, n: int, u: f32, data: rawptr) -> Vec2 {
	return ring(i, n, CENTER, SPREAD, 0.3)
}

Swipe :: struct { dir: Vec2, dist: f32 }
swipe :: proc(i, n: int, u: f32, data: rawptr) -> Vec2 {
	s := (^Swipe)(data)
	return ring(i, n, CENTER + s.dir * s.dist * u, SPREAD, 0.3)
}

Circle :: struct { radius: f32, degrees: f32 } // degrees > 0: clockwise on screen (y down)
circle :: proc(i, n: int, u: f32, data: rawptr) -> Vec2 {
	c := (^Circle)(data)
	a := math.to_radians(c.degrees) * u - math.PI / 2
	centre := CENTER + c.radius * Vec2{math.cos(a), math.sin(a)} - c.radius * Vec2{0, -1}
	return ring(i, n, centre, SPREAD, 0.3)
}

Pinch :: struct { factor: f32 }
pinch :: proc(i, n: int, u: f32, data: rawptr) -> Vec2 {
	p := (^Pinch)(data)
	return ring(i, n, CENTER, SPREAD * (1 + (p.factor - 1) * u), 0.3)
}

Rotate :: struct { degrees: f32 }
rotate :: proc(i, n: int, u: f32, data: rawptr) -> Vec2 {
	p := (^Rotate)(data)
	return ring(i, n, CENTER, SPREAD, 0.3 + math.to_radians(p.degrees) * u)
}

// The single Ended (discrete or continuous) gesture in `evs`, if exactly one.
ended :: proc(evs: [dynamic]g.Event) -> (g.Gesture, bool) {
	found: g.Gesture
	count := 0
	for e in evs do if e.phase == .Ended {
		found = e.gesture
		count += 1
	}
	return found, count == 1
}

expect_gesture :: proc(t: ^testing.T, evs: [dynamic]g.Event, want: g.Gesture, loc := #caller_location) {
	got, ok := ended(evs)
	testing.expectf(t, ok && got == want, "want %s, got %v (events %v)", g.name(want), got, len(evs), loc = loc)
	delete(evs)
}

@(test)
names :: proc(t: ^testing.T) {
	testing.expect_value(t, g.name({2, .Encircle_Counter}), "TwoDigitEncircleCounter")
	testing.expect_value(t, g.name({3, .Spread}), "ThreeDigitSpread")
	testing.expect_value(t, g.name({1, .Tap}), "OneDigitTap")
}

@(test)
taps :: proc(t: ^testing.T) {
	for n in 1 ..= 4 do expect_gesture(t, play(n, 0.1, still), {n, .Tap})
}

@(test)
holds :: proc(t: ^testing.T) {
	for n in 1 ..= 4 {
		evs := play(n, 0.8, still)
		began := false
		for e in evs do if e.phase == .Began && e.gesture == {n, .Hold} {
			began = true
			testing.expectf(t, e.duration >= g.DEFAULT_CONFIG.hold_min, "%d-finger hold began early: %v", n, e.duration)
		}
		testing.expectf(t, began, "%d-finger hold never began while held", n)
		expect_gesture(t, evs, {n, .Hold})
	}
}

@(test)
between_tap_and_hold_is_nothing :: proc(t: ^testing.T) {
	evs := play(1, 0.32, still)
	testing.expect_value(t, len(evs), 0)
	delete(evs)
}

@(test)
swipes :: proc(t: ^testing.T) {
	for n in 1 ..= 4 {
		for dir in ([]Vec2{{1, 0}, {-1, 0}, {0, 1}, {0.7, -0.7}}) {
			s := Swipe{dir, 150}
			evs := play(n, 0.25, swipe, &s)
			// Live: it began and changed before it ended.
			testing.expectf(t, len(evs) >= 3, "%d-finger swipe: %d events", n, len(evs))
			if len(evs) > 0 do testing.expect_value(t, evs[0].phase, g.Phase.Began)
			expect_gesture(t, evs, {n, .Swipe})
		}
	}
}

@(test)
encircles :: proc(t: ^testing.T) {
	for n in 1 ..= 4 {
		cw := Circle{80, 360}
		evs := play(n, 0.8, circle, &cw)
		e := evs[len(evs) - 1]
		testing.expect(t, e.deliberate, "encircles are deliberate")
		expect_gesture(t, evs, {n, .Encircle_Clock})
		ccw := Circle{80, -360}
		expect_gesture(t, play(n, 0.8, circle, &ccw), {n, .Encircle_Counter})
	}
}

@(test)
a_half_circle_is_only_a_swipe :: proc(t: ^testing.T) {
	half := Circle{80, 180}
	expect_gesture(t, play(1, 0.5, circle, &half), {1, .Swipe})
}

@(test)
a_swipe_that_loops_is_cancelled_then_encircles :: proc(t: ^testing.T) {
	cw := Circle{80, 360}
	evs := play(2, 0.8, circle, &cw)
	saw_cancel := false
	for e in evs do if e.gesture == {2, .Swipe} && e.phase == .Cancelled do saw_cancel = true
	testing.expect(t, saw_cancel, "the live swipe should be cancelled so a pan can undo itself")
	expect_gesture(t, evs, {2, .Encircle_Clock})
}

@(test)
pinches_and_spreads :: proc(t: ^testing.T) {
	for n in 2 ..= 4 {
		in_ := Pinch{0.5}
		expect_gesture(t, play(n, 0.3, pinch, &in_), {n, .Pinch})
		out := Pinch{1.8}
		expect_gesture(t, play(n, 0.3, pinch, &out), {n, .Spread})
	}
}

@(test)
a_small_pinch_only_zooms :: proc(t: ^testing.T) {
	small := Pinch{0.85}
	evs := play(2, 0.3, pinch, &small)
	_, any_end := ended(evs)
	testing.expect(t, !any_end, "a 15% pinch shouldn't end as a discrete Pinch")
	began := false
	for e in evs do if e.gesture == {2, .Pinch} && e.phase == .Began do began = true
	testing.expect(t, began, "but it should zoom live")
	delete(evs)
}

@(test)
rotates :: proc(t: ^testing.T) {
	for n in 2 ..= 4 {
		cw := Rotate{60}
		expect_gesture(t, play(n, 0.4, rotate, &cw), {n, .Rotate_Clock})
		ccw := Rotate{-60}
		expect_gesture(t, play(n, 0.4, rotate, &ccw), {n, .Rotate_Counter})
	}
}

@(test)
sloppy_chord_still_counts_every_finger :: proc(t: ^testing.T) {
	// Three fingers landing 50 ms apart: inside the 80 ms chord window
	// from the first? No: 0, 50, 100 ms. The count locks at 150 ms or the
	// first movement, so all three join while nothing moves.
	expect_gesture(t, play(3, 0.1, still, stagger = 0.05), {3, .Tap})
}

@(test)
uneven_lift_is_one_gesture :: proc(t: ^testing.T) {
	s := Swipe{{1, 0}, 150}
	expect_gesture(t, play(3, 0.25, swipe, &s, lift_stagger = 0.06), {3, .Swipe})
}

@(test)
late_finger_is_ignored :: proc(t: ^testing.T) {
	r: g.Recognizer
	g.init(&r)
	defer g.destroy(&r)
	g.feed(&r, {id = 1, phase = .Down, pos = {100, 100}, time = 0})
	for i in 1 ..= 20 {
		tm := f64(i) / FPS
		g.feed(&r, {id = 1, phase = .Move, pos = {100 + f32(i) * 8, 100}, time = tm})
		if i == 10 do g.feed(&r, {id = 2, phase = .Down, pos = {300, 300}, time = tm})
		g.update(&r, tm)
	}
	g.feed(&r, {id = 2, phase = .Up, pos = {300, 300}, time = 0.4})
	g.feed(&r, {id = 1, phase = .Up, pos = {260, 100}, time = 0.4})
	last: g.Event
	for e in g.take_events(&r) do last = e
	testing.expect_value(t, last.gesture, g.Gesture{1, .Swipe})
	testing.expect_value(t, last.phase, g.Phase.Ended)
}

@(test)
system_cancel_cancels :: proc(t: ^testing.T) {
	r: g.Recognizer
	g.init(&r)
	defer g.destroy(&r)
	g.feed(&r, {id = 1, phase = .Down, pos = {100, 100}, time = 0})
	g.feed(&r, {id = 1, phase = .Move, pos = {160, 100}, time = 0.05})
	g.update(&r, 0.05)
	g.feed(&r, {id = 1, phase = .Cancel, pos = {160, 100}, time = 0.1})
	evs := g.take_events(&r)
	testing.expect_value(t, len(evs), 2)
	if len(evs) == 2 do testing.expect_value(t, evs[1].phase, g.Phase.Cancelled)
	// And the next touch starts fresh.
	g.feed(&r, {id = 2, phase = .Down, pos = {100, 100}, time = 1})
	g.feed(&r, {id = 2, phase = .Up, pos = {100, 100}, time = 1.05})
	evs = g.take_events(&r)
	testing.expect(t, len(evs) == 1 && evs[0].gesture == {1, .Tap}, "tap after cancel")
}

@(test)
preview_fills_a_hold_ring :: proc(t: ^testing.T) {
	r: g.Recognizer
	g.init(&r)
	defer g.destroy(&r)
	g.feed(&r, {id = 1, phase = .Down, pos = {100, 100}, time = 0})
	g.update(&r, 0.05)
	testing.expect_value(t, g.preview(&r).progress, 0)
	g.update(&r, 0.3)
	p := g.preview(&r)
	testing.expect(t, p.motion == .Hold && p.progress > 0.3 && p.progress < 1, "hold ring part full")
	g.update(&r, 0.5)
	testing.expect_value(t, g.preview(&r).progress, 1)
}

// Mark, 2026-12-08: a two-finger pan left then right without lifting was
// read as an encircle, which would cancel orders or save a group.
Zigzag :: struct { legs: int, dist: f32, wobble: f32 }
zigzag :: proc(i, n: int, u: f32, data: rawptr) -> Vec2 {
	z := (^Zigzag)(data)
	// Triangle wave across `legs` legs, with a slight vertical wobble like a real hand.
	t := u * f32(z.legs)
	leg := int(t)
	f := t - f32(leg)
	x := leg % 2 == 0 ? f : 1 - f
	y := z.wobble * math.sin(u * math.TAU * 3)
	return ring(i, n, CENTER + {x * z.dist, y}, SPREAD, 0.3)
}

@(test)
back_and_forth_pan_is_not_an_encircle :: proc(t: ^testing.T) {
	for legs in 2 ..= 6 {
		for n in 1 ..= 2 {
			z := Zigzag{legs, 200, 6}
			evs := play(n, 0.4 * f64(legs), zigzag, &z)
			for e in evs {
				testing.expectf(t, e.gesture.motion != .Encircle_Clock && e.gesture.motion != .Encircle_Counter,
					"%d legs, %d fingers: read as %s", legs, n, g.name(e.gesture))
				testing.expectf(t, e.phase != .Cancelled, "%d legs, %d fingers: the pan was cancelled", legs, n)
			}
			expect_gesture(t, evs, {n, .Swipe})
		}
	}
}

@(test)
a_loose_oval_still_encircles :: proc(t: ^testing.T) {
	// Real loops are lopsided: an oval twice as wide as it is tall.
	Oval :: struct {}
	oval :: proc(i, n: int, u: f32, data: rawptr) -> Vec2 {
		a := math.TAU * 1.05 * u - math.PI / 2
		return ring(i, n, CENTER + {120 * math.cos(a), 60 * math.sin(a)}, SPREAD, 0.3)
	}
	for n in 1 ..= 3 do expect_gesture(t, play(n, 0.8, oval), {n, .Encircle_Clock})
}

@(test)
hold_then_loop_is_an_encircle_after_hold :: proc(t: ^testing.T) {
	// Still for 0.5 s, then a full loop, without lifting.
	HL :: struct {}
	hl :: proc(i, n: int, u: f32, data: rawptr) -> Vec2 {
		if u < 0.4 do return CENTER
		v := (u - 0.4) / 0.6
		a := math.TAU * 1.05 * v - math.PI / 2
		return CENTER + 70 * Vec2{math.cos(a), math.sin(a)} + {0, 70}
	}
	evs := play(1, 1.3, hl)
	last := evs[len(evs) - 1]
	testing.expect_value(t, last.gesture, g.Gesture{1, .Encircle_Clock})
	testing.expect(t, last.after_hold, "flagged as after a hold")
	delete(evs)
}

// Mark's playtest: a real three-finger twist wobbles the spread a little.
// It must still read as a rotate, not a pinch (pinch_live is for 2 fingers).
Wobbly :: struct { degrees, wobble: f32 }
wobbly_twist :: proc(i, n: int, u: f32, data: rawptr) -> Vec2 {
	p := (^Wobbly)(data)
	rad := SPREAD * (1 + p.wobble * math.sin(u * math.PI))
	// The twist starts slowly while the fingers settle: the spread changes
	// first.
	return ring(i, n, CENTER, rad, 0.3 + math.to_radians(p.degrees) * u * u)
}

@(test)
three_finger_twist_with_a_wobble_rotates :: proc(t: ^testing.T) {
	w := Wobbly{50, 0.15}
	expect_gesture(t, play(3, 0.4, wobbly_twist, &w), {3, .Rotate_Clock})
}

// Four fingers laid side by side, straight or in a hand's natural arc (outer
// fingers a little lower), hold and tap like any other four.
hand :: proc(i, n: int, u: f32, data: rawptr) -> Vec2 {
	drop := (^f32)(data)^
	x := (f32(i) - f32(n - 1) / 2) * 45
	edge := abs(f32(i) - f32(n - 1) / 2) / (f32(n - 1) / 2)
	return CENTER + {x, drop * edge * edge}
}

@(test)
four_fingers_in_a_line_or_arc :: proc(t: ^testing.T) {
	for drop in ([]f32{0, 25}) {
		d := drop
		expect_gesture(t, play(4, 0.8, hand, &d), {4, .Hold})
		expect_gesture(t, play(4, 0.1, hand, &d), {4, .Tap})
	}
}
