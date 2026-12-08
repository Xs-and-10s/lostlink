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

	// Info card, while one finger holds a unit: a panel at the top left,
	// under the alloy, never under the finger.
	if u := unit(s, s.info_unit); u != nil {
		st := stats(&s.tuning, u.kind)
		x := s.safe[0] + pt(s, 12)
		y := s.safe[1] + pt(s, 64)
		lines: [5]cstring
		n := 0
		lines[n] = fmt.ctprintf("%v", u.kind); n += 1
		lines[n] = fmt.ctprintf("HP %d / %d", int(u.hp), int(st.hp)); n += 1
		lines[n] = fmt.ctprintf("signal %d%%%s", int(u.signal * 100 + 0.5), u.feral ? "  FERAL" : ""); n += 1
		if is_drone(u.kind) {
			lines[n] = u.stance == .Hold_Fire ? "hold fire" : "fire at will"; n += 1
		}
		if u.kind == .Bumbler {
			armed := u.armed && !s.tuning.combat.always_armed
			lines[n] = armed ? "ARMED" : u.arming ? "arming..." : fmt.ctprintf("carrying %d", int(u.carry)); n += 1
		}
		lh := pt(s, 15)
		panel := sdl.FRect{x - pt(s, 6), y - pt(s, 6), pt(s, 170), lh * f32(n) + pt(s, 8)}
		set_color(r, with_alpha(GROUND, 0.9))
		sdl.RenderFillRect(r, &panel)
		set_color(r, with_alpha(col, 0.6))
		sdl.RenderRect(r, &panel)
		for i in 0 ..< n {
			c := i == 0 ? col : [4]f32{1, 1, 1, 0.95}
			if i == 2 && u.feral do c = FERAL_COLOR
			text(r, s, x, y + lh * f32(i), lines[i], c)
		}
		// And a ring on the unit itself.
		ring(r, to_px(s, u.pos), pt(s, 18), with_alpha({1, 1, 1, 1}, 0.6))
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

		if s.place_kind == .Tower {
			ring(r, c, stats(&s.tuning, .Tower).link_range * s.camera.zoom * k, with_alpha(gc, 0.25))
		}
	}

	// The picker strip: what the three-finger twist picks, at the top of the
	// screen where the hand isn't.
	if s.placing {
		kinds := PLACEABLE
		picker_strip(r, s, "BUILD", kinds[:], s.place_kind)
	} else if b := unit(s, s.dial_shown); b != nil && s.frame_time < s.dial_until {
		opts := [3]Kind{.Bumbler, .Wasp, .Relay}
		n := b.kind == .HQ ? 1 : 3
		picker_strip(r, s, b.kind == .HQ ? "HQ MAKES" : "FACTORY MAKES", opts[:n], b.dial)
	}

	if s.notice != nil && s.frame_time - s.notice_at < 2 {
		ny := s.safe[1] + pt(s, s.mode == .Tutorial ? 100 : 60)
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

// A row of choices with the current one boxed, and each one's cost.
picker_strip :: proc(r: ^sdl.Renderer, s: ^State, title: cstring, kinds: []Kind, current: Kind) {
	col := TEAM_COLOR[.Player]
	cw := pt(s, 104)
	top := s.safe[1] + pt(s, s.mode == .Tutorial ? 66 : 22)
	h := pt(s, 36)
	total := cw * f32(len(kinds))
	x0 := s.screen.x / 2 - total / 2
	panel := sdl.FRect{x0 - pt(s, 4), top - pt(s, 14), total + pt(s, 8), h + pt(s, 18)}
	set_color(r, with_alpha(GROUND, 0.9))
	sdl.RenderFillRect(r, &panel)
	text_centered(r, s, s.screen.x / 2, top - pt(s, 12), title, with_alpha(col, 0.7))
	for k, i in kinds {
		x := x0 + cw * f32(i)
		on := k == current
		box := sdl.FRect{x + pt(s, 2), top, cw - pt(s, 4), h}
		if on {
			set_color(r, with_alpha(col, 0.3))
			sdl.RenderFillRect(r, &box)
		}
		set_color(r, with_alpha(col, on ? 1 : 0.35))
		sdl.RenderRect(r, &box)
		tc: [4]f32 = on ? {1, 1, 1, 1} : {1, 1, 1, 0.5}
		text_centered(r, s, x + cw / 2, top + pt(s, 6), fmt.ctprintf("%v", k), tc)
		afford := s.alloy[.Player] >= stats(&s.tuning, k).cost
		text_centered(r, s, x + cw / 2, top + pt(s, 20), fmt.ctprintf("%d", int(stats(&s.tuning, k).cost)), afford ? with_alpha(SCRAP_COLOR, on ? 1 : 0.5) : [4]f32{1, 0.3, 0.2, 0.9})
	}
}
