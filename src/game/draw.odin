/*
Rendering. For now: the ground, a dev label, and the touch overlay.
*/
package game

import "core:c"
import "core:fmt"
import "core:math"
import sdl "vendor:sdl3"

GROUND :: [4]f32{0.055, 0.07, 0.085, 1}
GRID   :: [4]f32{0.11, 0.14, 0.16, 1}
SIGNAL :: [4]f32{0.35, 0.86, 1.0, 1}

draw :: proc(s: ^State, r: ^sdl.Renderer) {
	w, h: c.int
	sdl.GetRenderOutputSize(r, &w, &h)
	s.screen = {f32(w), f32(h)}
	sx, sy, sw, sh := safe_area(r, s.screen.x, s.screen.y)
	s.safe = {sx, sy, sw, sh}

	set_color(r, GROUND)
	sdl.RenderClear(r)
	draw_grid(r, s)
	draw_dev_label(r, s)
	if s.settings.debug_overlay do draw_gesture_overlay(r, s)
	sdl.RenderPresent(r)
}

// Points to pixels: 1 point is 2 or 3 pixels on a phone.
pt :: proc(s: ^State, v: f32) -> f32 {
	return v * max(min(s.screen.x, s.screen.y) / 393, 1)
}

draw_grid :: proc(r: ^sdl.Renderer, s: ^State) {
	set_color(r, GRID)
	step := pt(s, 40)
	for x := f32(0); x < s.screen.x; x += step do sdl.RenderLine(r, x, 0, x, s.screen.y)
	for y := f32(0); y < s.screen.y; y += step do sdl.RenderLine(r, 0, y, s.screen.x, y)
}

ring :: proc(r: ^sdl.Renderer, ctr: [2]f32, rad: f32, col: [4]f32) {
	arc(r, ctr, rad, 0, math.TAU, col)
}

// An arc from angle a0 sweeping `sweep` radians (positive is clockwise on
// screen, y down).
arc :: proc(r: ^sdl.Renderer, ctr: [2]f32, rad, a0, sweep: f32, col: [4]f32) {
	N :: 48
	set_color(r, col)
	n := max(int(abs(sweep) / math.TAU * N), 1)
	pts: [N + 1]sdl.FPoint
	for i in 0 ..= n {
		a := a0 + sweep * f32(i) / f32(n)
		pts[i] = {ctr.x + rad * math.cos(a), ctr.y + rad * math.sin(a)}
	}
	sdl.RenderLines(r, &pts[0], c.int(n + 1))
}

text :: proc(r: ^sdl.Renderer, s: ^State, x, y: f32, str: cstring, col: [4]f32) {
	scale := max(math.round(min(s.screen.x, s.screen.y) * 0.022 / sdl.DEBUG_TEXT_FONT_CHARACTER_SIZE), 1)
	sdl.SetRenderScale(r, scale, scale)
	set_color(r, col)
	sdl.RenderDebugText(r, x / scale, y / scale, str)
	sdl.SetRenderScale(r, 1, 1)
}

set_color :: proc(r: ^sdl.Renderer, col: [4]f32) {
	sdl.SetRenderDrawBlendMode(r, {.BLEND})
	sdl.SetRenderDrawColorFloat(r, col.r, col.g, col.b, col.a)
}

// Debug builds only: tick count and the systems' run counts.
draw_dev_label :: proc(r: ^sdl.Renderer, s: ^State) {
	when ODIN_DEBUG {
		scale := max(math.round(min(s.screen.x, s.screen.y) * 0.022 / sdl.DEBUG_TEXT_FONT_CHARACTER_SIZE), 1)
		str := fmt.ctprintf("LOST LINK  t %.1fs  mesh %d  ai %d", sim_time(s), s.runs[.Mesh], s.runs[.AI])
		sdl.SetRenderScale(r, scale, scale)
		sdl.SetRenderDrawColorFloat(r, 1, 1, 1, 0.35)
		sdl.RenderDebugText(r, (s.safe[0] + 8) / scale, (s.safe[1] + 8) / scale, str)
		sdl.SetRenderScale(r, 1, 1)
	} else {
		_ = fmt.ctprintf
	}
}

// The safe area in pixels: the part of the screen not under the notch,
// Dynamic Island, rounded corners, or home indicator. (From Sinefield.)
safe_area :: proc(r: ^sdl.Renderer, fw, fh: f32) -> (x, y, w, h: f32) {
	x, y, w, h = 0, 0, fw, fh
	win := sdl.GetRenderWindow(r)
	if win == nil do return
	ww, wh: c.int
	rect: sdl.Rect
	if !sdl.GetWindowSize(win, &ww, &wh) || ww <= 0 || wh <= 0 do return
	if !sdl.GetWindowSafeArea(win, &rect) do return
	if rect.w <= 0 || rect.h <= 0 do return
	// The safe area is in window points; the renderer draws in pixels.
	sx, sy := fw / f32(ww), fh / f32(wh)
	return f32(rect.x) * sx, f32(rect.y) * sy, f32(rect.w) * sx, f32(rect.h) * sy
}
