/*
The main menu: TUTORIAL or MATCH, over an AI-vs-AI match playing out
behind it (both sides on the utility AI, whole map in view).

Modes: the menu, a match against the AI, the tutorial, and the Mesh
sandbox. playtest.json5's `scenario` picks the first one ("menu" normally;
"match", "tutorial" or "sandbox" to skip straight there while testing).
The pause screen and the end of a match lead back here.
*/
package game

import "core:math"
import sdl "vendor:sdl3"

Mode :: enum u8 {
	Menu,
	Match,
	Tutorial,
	Sandbox,
}

mode_from_scenario :: proc(scenario: string) -> Mode {
	switch scenario {
	case "menu":     return .Menu
	case "tutorial": return .Tutorial
	case "sandbox":  return .Sandbox
	}
	return .Match
}

Button :: enum u8 {
	None,
	Tutorial,
	Match,
	Menu, // on the pause screen
	Skip, // in the tutorial
}

// A button's rectangle in points: x, y, w, h.
button_rect :: proc(s: ^State, b: Button) -> [4]f32 {
	scr := screen_pts(s)
	w, h: f32 = 200, 48
	switch b {
	case .None:
	case .Tutorial: return {scr.x / 2 - w / 2, scr.y / 2 - 8, w, h}
	case .Match:    return {scr.x / 2 - w / 2, scr.y / 2 + h + 8, w, h}
	case .Menu:     return {scr.x / 2 - 70, scr.y / 2 + 28, 140, 40}
	case .Skip:
		right := (s.safe[0] + s.safe[2]) / max(s.px_per_pt, 0.01)
		if right <= 0 do right = scr.x
		return {right - 92, s.safe[1] / max(s.px_per_pt, 0.01) + 8, 80, 32}
	}
	return {}
}

// Which of the screen's buttons (if any) is at `p`, in points.
button_at :: proc(s: ^State, p: [2]f32) -> Button {
	check :: proc(s: ^State, b: Button, p: [2]f32) -> bool {
		r := button_rect(s, b)
		return p.x >= r.x && p.y >= r.y && p.x <= r.x + r[2] && p.y <= r.y + r[3]
	}
	if s.mode == .Menu {
		if check(s, .Tutorial, p) do return .Tutorial
		if check(s, .Match, p) do return .Match
	} else if s.paused {
		if check(s, .Menu, p) do return .Menu
	} else if s.mode == .Tutorial && !tutorial_done(s) && s.outcome == .Playing {
		if check(s, .Skip, p) do return .Skip
	}
	return .None
}

press :: proc(s: ^State, b: Button) {
	switch b {
	case .None:
	case .Tutorial: start(s, .Tutorial)
	case .Match:    start(s, .Match)
	case .Menu:     start(s, .Menu)
	case .Skip:     tutorial_next(s)
	}
}

// The menu's backdrop keeps going: a finished AI-vs-AI match starts over.
menu_update :: proc(s: ^State) {
	if s.mode == .Menu && s.outcome != .Playing && s.frame_time - s.end_time > 4 do start(s, .Menu)
}

// The whole map in view, every frame (the screen size can change).
menu_camera :: proc(s: ^State) {
	scr := screen_pts(s)
	if scr.x <= 0 || s.map_size.x <= 0 do return
	s.camera.center = s.map_size / 2
	s.camera.zoom = clamp(min(scr.x / s.map_size.x, scr.y / s.map_size.y) * 0.95, ZOOM_MIN, ZOOM_MAX)
}

draw_menu :: proc(r: ^sdl.Renderer, s: ^State) {
	k := s.px_per_pt
	// Dim the match behind.
	set_color(r, with_alpha(GROUND, 0.7))
	sdl.RenderFillRect(r, &sdl.FRect{0, 0, s.screen.x, s.screen.y})
	col := TEAM_COLOR[.Player]
	scr := screen_pts(s)
	text_centered(r, s, scr.x / 2 * k, (scr.y / 2 - 90) * k, "LOST LINK", col, 2)
	text_centered(r, s, scr.x / 2 * k, (scr.y / 2 - 50) * k, "DRONE WAR RTS", with_alpha(col, 0.6))
	draw_button(r, s, .Tutorial, "TUTORIAL")
	draw_button(r, s, .Match, "MATCH VS AI")
	if s.notice != nil && s.frame_time - s.notice_at < 2 {
		text_centered(r, s, scr.x / 2 * k, (scr.y / 2 + 120) * k, s.notice, {1, 0.85, 0.5, 1})
	}
}

draw_button :: proc(r: ^sdl.Renderer, s: ^State, b: Button, label: cstring) {
	k := s.px_per_pt
	rc := button_rect(s, b) * k
	col := TEAM_COLOR[.Player]
	set_color(r, GROUND)
	sdl.RenderFillRect(r, &sdl.FRect{rc.x, rc.y, rc[2], rc[3]})
	set_color(r, with_alpha(col, 0.15))
	sdl.RenderFillRect(r, &sdl.FRect{rc.x, rc.y, rc[2], rc[3]})
	set_color(r, col)
	sdl.RenderRect(r, &sdl.FRect{rc.x, rc.y, rc[2], rc[3]})
	scale := text_scale(s)
	text_centered(r, s, rc.x + rc[2] / 2, rc.y + rc[3] / 2 - sdl.DEBUG_TEXT_FONT_CHARACTER_SIZE * scale / 2, label, col)
}

text_scale :: proc(s: ^State) -> f32 {
	return max(math.round(min(s.screen.x, s.screen.y) * 0.022 / sdl.DEBUG_TEXT_FONT_CHARACTER_SIZE), 1)
}

// Text centred on x (pixels), `big` times the usual size.
text_centered :: proc(r: ^sdl.Renderer, s: ^State, x, y: f32, str: cstring, col: [4]f32, big: f32 = 1) {
	scale := text_scale(s) * big
	w := f32(len(str)) * sdl.DEBUG_TEXT_FONT_CHARACTER_SIZE * scale
	sdl.SetRenderScale(r, scale, scale)
	set_color(r, col)
	sdl.RenderDebugText(r, (x - w / 2) / scale, y / scale, str)
	sdl.SetRenderScale(r, 1, 1)
}
