/*
The HUD: group badges, the info card, the area-select circle, the pause
banner. Text uses SDL's debug font until there is a real one.
*/
package game

import "core:fmt"
import sdl "vendor:sdl3"

draw_hud :: proc(r: ^sdl.Renderer, s: ^State) {
	k := s.px_per_pt
	col := TEAM_COLOR[.Player]

	// Group badges: a numbered disc at the NE edge of each group.
	for grp in 1 ..= MAX_GROUPS {
		p, ok := badge_pos(s, grp)
		if !ok do continue
		c := p * k
		fill_poly(r, c, pt(s, 9), 10, 0, with_alpha(GROUND, 0.9))
		ring(r, c, pt(s, 9), col)
		text(r, s, c.x - pt(s, 3), c.y - pt(s, 4), fmt.ctprintf("%d", grp), col)
	}

	// Area select, while two fingers hold.
	if s.area.z > 0 do ring(r, s.area.xy * k, s.area.z * k, with_alpha(col, 0.8))

	// Info card, while one finger holds a unit.
	if u := unit(s, s.info_unit); u != nil {
		st := stats(&s.tuning, u.kind)
		c := to_px(s, u.pos)
		x := c.x + pt(s, 24)
		y := c.y - pt(s, 40)
		text(r, s, x, y, fmt.ctprintf("%v", u.kind), col)
		text(r, s, x, y + pt(s, 12), fmt.ctprintf("HP %d/%d", int(u.hp), int(st.hp)), col)
		text(r, s, x, y + pt(s, 24), fmt.ctprintf("signal %d%%%s", int(u.signal * 100 + 0.5), u.feral ? " FERAL" : ""), u.feral ? FERAL_COLOR : col)
		text(r, s, x, y + pt(s, 36), u.stance == .Hold_Fire ? "hold fire" : "fire at will", col)
	}

	// Alloy and hack progress, top left inside the safe area.
	x0 := s.safe[0] + pt(s, 12)
	y0 := s.safe[1] + pt(s, 22)
	text(r, s, x0, y0, fmt.ctprintf("ALLOY %d", int(s.alloy[.Player])), col)
	hack_bar(r, s, x0, y0 + pt(s, 14), s.hack[.Player], "HACK", col)
	hack_bar(r, s, x0, y0 + pt(s, 26), s.hack[.Enemy], "THEIRS", TEAM_COLOR[.Enemy])
	if s.settings.debug_overlay && .Enemy in s.ai_teams {
		text(r, s, x0, y0 + pt(s, 38), fmt.ctprintf("AI %v", s.ai[.Enemy].strategy), with_alpha(TEAM_COLOR[.Enemy], 0.7))
	}

	// Production: dial and queue next to each HQ / Factory of yours.
	for &u in s.units {
		if !u.alive || u.team != .Player || (u.kind != .HQ && u.kind != .Factory) || u.built < 1 do continue
		c := to_px(s, u.pos)
		rad := stats(&s.tuning, u.kind).size * s.camera.zoom * k
		line := fmt.ctprintf("%v x%d", u.dial, u.queue_n)
		text_centered(r, s, c.x, c.y + rad * 1.5 + pt(s, 4), line, with_alpha(col, 0.8)) // under it, clear of drones' labels
		if u.queue_n > 0 {
			f := u.prod_timer / stats(&s.tuning, u.queue[0]).build_time
			arc(r, c, rad * 1.5, -1.5708, 6.2832 * f, with_alpha(col, 0.7))
		}
	}

	// Building placement ghost.
	if s.placing {
		p := pts_to_world(s, s.place_at)
		ok := can_place(s, .Player, s.place_kind, p) == .None
		gc: [4]f32 = ok ? col : {1, 0.3, 0.2, 1}
		c := s.place_at * k
		rad := stats(&s.tuning, s.place_kind).size * s.camera.zoom * k
		ring(r, c, rad, gc)
		text(r, s, c.x + rad + pt(s, 6), c.y - pt(s, 4), fmt.ctprintf("%v %d", s.place_kind, int(stats(&s.tuning, s.place_kind).cost)), gc)
		if s.place_kind == .Tower {
			ring(r, c, stats(&s.tuning, .Tower).link_range * s.camera.zoom * k, with_alpha(gc, 0.25))
		}
	}

	if s.notice != nil && s.frame_time - s.notice_at < 2 {
		ny := s.safe[1] + pt(s, s.mode == .Tutorial ? 62 : 22)
		text_centered(r, s, s.screen.x / 2, ny, s.notice, {1, 0.85, 0.5, 1})
	}

	if s.outcome != .Playing {
		won := s.winner == .Player
		msg: cstring
		switch s.outcome {
		case .Playing:
		case .Hacked:    msg = won ? "HACKED: THEIR ARMY DEFECTS" : "HACKED: YOUR ARMY DEFECTS"
		case .Destroyed: msg = won ? "THEIR HQ IS DOWN: LOST LINK" : "YOUR HQ IS DOWN: LOST LINK"
		}
		text(r, s, s.screen.x / 2 - pt(s, 110), s.screen.y / 2 - pt(s, 20), won ? "VICTORY" : "DEFEAT", won ? col : TEAM_COLOR[.Enemy])
		text(r, s, s.screen.x / 2 - pt(s, 110), s.screen.y / 2, msg, {1, 1, 1, 0.9})
		if s.frame_time - s.end_time > 1.5 do text(r, s, s.screen.x / 2 - pt(s, 110), s.screen.y / 2 + pt(s, 20), "tap for the menu", {1, 1, 1, 0.6})
	}

	if s.paused {
		text_centered(r, s, s.screen.x / 2, s.screen.y / 2 - pt(s, 10), "PAUSED", {1, 1, 1, 0.9})
		text_centered(r, s, s.screen.x / 2, s.screen.y / 2 + pt(s, 6), "four-finger tap to resume", {1, 1, 1, 0.5})
		draw_button(r, s, .Menu, "MENU")
	}
}

hack_bar :: proc(r: ^sdl.Renderer, s: ^State, x, y, progress: f32, label: cstring, col: [4]f32) {
	f := clamp(progress / s.tuning.hack.time, 0, 1)
	if f <= 0 do return
	text(r, s, x, y, label, col)
	w := pt(s, 80)
	bx := x + pt(s, 50)
	set_color(r, with_alpha(col, 0.25))
	sdl.RenderFillRect(r, &sdl.FRect{bx, y, w, pt(s, 7)})
	set_color(r, col)
	sdl.RenderFillRect(r, &sdl.FRect{bx, y, w * f, pt(s, 7)})
}
