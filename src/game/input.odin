/*
Touch input: SDL's finger events (from the app, in points) go through the
gesture recognizer, and recognized gestures come out as commands.

Nothing is mapped to commands yet: docs/gestures.md holds the proposed
grammar, waiting for Mark's review. For now gestures are logged, shown on the
debug overlay, and ticked in the hand.
*/
package game

import "core:log"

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
		// TODO(step 2b): map gestures to commands once Mark signs off on
		// docs/gestures.md.
	}
}

log_gesture :: proc(s: ^State, e: gestures.Event) {
	s.gesture_log[s.log_next] = {e.gesture, e.phase, s.frame_time, e.pos}
	s.log_next = (s.log_next + 1) % GESTURE_LOG
	log.debugf("gesture %s %v", gestures.name(e.gesture), e.phase)
}
