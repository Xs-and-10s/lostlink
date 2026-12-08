/*
The touch and gesture debug overlay (playtest.json5 `debug_overlay`, F1 on
desktop): a ring under each finger, the gesture's early feedback while the
fingers are down, and the last few recognized gestures.
*/
package game

import "core:fmt"
import "core:math"
import sdl "vendor:sdl3"

import "../gestures"

OVERLAY_DIM  :: [4]f32{1, 1, 1, 0.45}
OVERLAY_HOT  :: [4]f32{0.35, 0.86, 1.0, 1}
OVERLAY_GOLD :: [4]f32{1.0, 0.78, 0.3, 1}
LOG_FADE     :: 2.5 // s

draw_gesture_overlay :: proc(r: ^sdl.Renderer, s: ^State) {
	k := s.px_per_pt
	p := gestures.preview(&s.recognizer)
	if p.active {
		col := p.locked ? OVERLAY_HOT : OVERLAY_DIM
		for i in 0 ..< p.n do ring(r, p.fingers[i] * k, pt(s, 26), col)
		c := p.pos * k
		// Feedback ring just outside the fingers.
		reach := pt(s, 30)
		for i in 0 ..< p.n do reach = max(reach, length(p.fingers[i] * k - c) + pt(s, 34))
		if p.locked {
			set_color(r, with_alpha(col, 0.5))
			st := p.start * k
			sdl.RenderLine(r, st.x, st.y, c.x, c.y)
		}
		// Early feedback: a filling ring for holds, a growing arc for loops.
		#partial switch p.motion {
		case .Hold:
			arc(r, c, reach, -math.PI / 2, math.TAU * p.progress, p.progress >= 1 ? OVERLAY_GOLD : OVERLAY_HOT)
		case .Encircle_Clock, .Encircle_Counter:
			dir: f32 = p.motion == .Encircle_Clock ? 1 : -1
			arc(r, c, reach, -math.PI / 2, dir * math.TAU * p.progress, p.progress >= 1 ? OVERLAY_GOLD : OVERLAY_HOT)
		}
		label := p.motion == .None ? fmt.ctprintf("%d", p.digits) : fmt.ctprintf("%s", gestures.name({p.digits, p.motion}))
		text(r, s, c.x + reach + pt(s, 8), c.y - pt(s, 6), label, col)
	}

	// The last gestures, newest at the bottom, fading out.
	x := s.safe[0] + pt(s, 12)
	y := s.safe[1] + s.safe[3] - pt(s, 16)
	for i in 0 ..< GESTURE_LOG {
		e := s.gesture_log[(s.log_next - 1 - i + GESTURE_LOG * 2) % GESTURE_LOG]
		if e.gesture.digits == 0 do continue
		age := s.frame_time - e.at
		if age > LOG_FADE do continue
		a := f32(1 - age / LOG_FADE)
		col := e.phase == .Cancelled ? OVERLAY_DIM : OVERLAY_HOT
		text(r, s, x, y, fmt.ctprintf("%s %v", gestures.name(e.gesture), e.phase), with_alpha(col, a))
		y -= pt(s, 14)
	}
}

with_alpha :: proc(c: [4]f32, a: f32) -> [4]f32 {
	return {c.r, c.g, c.b, c.a * a}
}

length :: proc(v: [2]f32) -> f32 {
	return math.sqrt(v.x * v.x + v.y * v.y)
}
