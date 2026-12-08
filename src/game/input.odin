/*
Touch input: SDL's finger events (from the app, in points) go through the
gesture recognizer, and recognized gestures come out as commands.

Nothing is mapped to commands yet: docs/gestures.md holds the proposed
grammar, waiting for Mark's review. For now gestures are logged, shown on the
debug overlay, and ticked in the hand.
*/
package game

import "core:log"
import "core:math"

import "../gestures"

Touch_Phase :: gestures.Touch_Phase
Touch_Event :: gestures.Touch

GESTURE_LOG :: 6

Logged_Gesture :: struct {
	gesture: gestures.Gesture,
	phase:   gestures.Phase,
	at:      f64, // frame_time when logged
	pos:     gestures.Vec2,
}

touch :: proc(s: ^State, e: Touch_Event) {
	gestures.feed(&s.recognizer, e)
	handle_gestures(s)
}

cancel_touches :: proc(s: ^State) {
	r := &s.recognizer
	// Lift every finger as cancelled: their real lifts happened while we
	// were in the background and will never arrive.
	for i in 0 ..< r.n {
		f := r.fingers[i]
		if f.down do gestures.feed(r, {id = f.id, phase = .Cancel, pos = f.pos, time = r.now})
	}
	handle_gestures(s)
}

input_update :: proc(s: ^State, now: f64) {
	was_locked := gestures.preview(&s.recognizer).locked
	gestures.update(&s.recognizer, now)
	p := gestures.preview(&s.recognizer)
	if p.locked && !was_locked do haptic(s, 0.25, 0.8) // the count locked: a light tick
	handle_gestures(s)
}

handle_gestures :: proc(s: ^State) {
	for e in gestures.take_events(&s.recognizer) {
		switch e.phase {
		case .Began:
			haptic(s, 0.45, 0.6)
			log_gesture(s, e)
		case .Ended:
			if e.deliberate do haptic(s, 0.9, 0.9)
			else do haptic(s, 0.45, 0.6)
			log_gesture(s, e)
		case .Cancelled:
			log_gesture(s, e)
		case .Changed:
		}
		command(s, e)
	}
}

// Gestures to commands. PROVISIONAL: only the few mappings the Mesh sandbox
// needs, taken from the proposal in docs/gestures.md. The full table gets
// wired once Mark signs off on it.
command :: proc(s: ^State, e: gestures.Event) {
	PICK_PTS :: 22 // how close a tap must land to pick a drone, in points
	switch {
	case e.gesture == {1, .Tap} && e.phase == .Ended:
		p := pts_to_world(s, e.pos)
		hit := nearest_unit(s, p, PICK_PTS / s.camera.zoom, Team.Player)
		if hit != NO_UNIT {
			select_only(s, hit)
		} else {
			order_move(s, p)
		}
	case e.gesture == {2, .Tap} && e.phase == .Ended:
		select_on_screen(s)
	case e.gesture == {2, .Swipe}:
		// Live pan. A swipe that turns out to be an encircle is cancelled;
		// the pan stays where the fingers left it.
		if e.phase != .Cancelled do camera_pan(s, e.delta)
	case e.gesture.digits == 2 && (e.gesture.motion == .Pinch || e.gesture.motion == .Spread):
		if e.phase == .Began || e.phase == .Changed do camera_zoom(s, e.scale_step, e.pos)
	}
}

select_only :: proc(s: ^State, id: Unit_Id) {
	for &u in s.units do u.selected = false
	u := unit(s, id)
	if u != nil && !is_building(u.kind) && !u.feral do u.selected = true
}

select_on_screen :: proc(s: ^State) {
	scr := screen_pts(s)
	for &u in s.units {
		if !u.alive || u.team != .Player || is_building(u.kind) || u.feral {
			u.selected = false
			continue
		}
		p := (u.pos - s.camera.center) * s.camera.zoom + scr / 2
		u.selected = p.x >= 0 && p.y >= 0 && p.x <= scr.x && p.y <= scr.y
	}
}

// Send the selection to `p`, spread out in rings so they don't all aim at
// one point.
order_move :: proc(s: ^State, p: [2]f32) {
	n := 0
	for &u in s.units {
		if !u.alive || !u.selected || u.feral do continue
		u.order = .Move
		u.goal = p + formation_slot(n)
		n += 1
	}
}

formation_slot :: proc(i: int) -> [2]f32 {
	if i == 0 do return {}
	ring := 1
	first := 1
	for i >= first + ring * 6 {
		first += ring * 6
		ring += 1
	}
	k := i - first
	a := f32(k) / f32(ring * 6) * math.TAU
	return f32(ring) * 1.3 * [2]f32{math.cos(a), math.sin(a)}
}

log_gesture :: proc(s: ^State, e: gestures.Event) {
	s.gesture_log[s.log_next] = {e.gesture, e.phase, s.frame_time, e.pos}
	s.log_next = (s.log_next + 1) % GESTURE_LOG
	log.debugf("gesture %s %v", gestures.name(e.gesture), e.phase)
}
