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

	if s.paused {
		text(r, s, s.screen.x / 2 - pt(s, 30), s.screen.y / 2, "PAUSED", {1, 1, 1, 0.9})
	}
}
