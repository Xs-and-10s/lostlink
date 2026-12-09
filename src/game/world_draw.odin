/*
Drawing the map: ground grid, the mesh's lightning lines, units.

The mesh is drawn as a jagged, flickering line from each node to the node it
gets its signal from, as bright as the signal is strong. The jags are
re-rolled about 14 times a second from a hash of the node and the frame
clock, never from the simulation's state, so drawing can't change a match.
*/
package game

import "core:c"
import "core:fmt"
import "core:math"
import "core:math/linalg"
import sdl "vendor:sdl3"

TEAM_COLOR := [Team][4]f32{
	.Player = {0.35, 0.86, 1.0, 1},
	.Enemy  = {1.0, 0.42, 0.32, 1},
}
FERAL_COLOR :: [4]f32{1.0, 0.75, 0.2, 1}
FLICKER_HZ  :: 14

RUIN_COLOR  :: [4]f32{0.45, 0.45, 0.42, 1}
SCRAP_COLOR :: [4]f32{0.75, 0.68, 0.5, 1}
TREE_COLOR  :: [4]f32{0.16, 0.36, 0.2, 1}
ARMED_COLOR :: [4]f32{1.0, 0.2, 0.15, 1}

draw_world :: proc(r: ^sdl.Renderer, s: ^State) {
	if s.mode == .Menu do menu_camera(s)
	draw_world_grid(r, s)
	draw_features(r, s)
	draw_mesh(r, s)
	for &u in s.units do if u.alive && is_building(u.kind) do draw_unit(r, s, &u)
	for &u in s.units do if u.alive && !is_building(u.kind) do draw_unit(r, s, &u)
	draw_shots(r, s)
	draw_effects(r, s)
	if s.mode == .Menu do draw_menu(r, s)
	else do draw_hud(r, s)
	if s.mode == .Tutorial {
		draw_ghost(r, s)
		draw_tutorial(r, s)
	}
}

draw_world_grid :: proc(r: ^sdl.Renderer, s: ^State) {
	STEP :: 10
	set_color(r, GRID)
	for x := f32(0); x <= s.map_size.x; x += STEP {
		a, b := to_px(s, {x, 0}), to_px(s, {x, s.map_size.y})
		sdl.RenderLine(r, a.x, a.y, b.x, b.y)
	}
	for y := f32(0); y <= s.map_size.y; y += STEP {
		a, b := to_px(s, {0, y}), to_px(s, {s.map_size.x, y})
		sdl.RenderLine(r, a.x, a.y, b.x, b.y)
	}
}

draw_mesh :: proc(r: ^sdl.Renderer, s: ^State) {
	frame := u32(s.frame_time * FLICKER_HZ)
	view := s.mesh_view && s.mode != .Menu
	bright: f32 = view ? s.settings.mesh_view_brightness : 1
	// Mesh view: pulses run outward from each HQ along the links, like the
	// signal flowing, one every mesh_pulse_every seconds.
	front := f32(math.mod(s.frame_time, f64(max(s.settings.mesh_pulse_every, 0.1)))) * s.settings.mesh_pulse_speed
	pulse := view ? s.settings.mesh_pulse : 0
	for &u, i in s.units {
		if !u.alive || u.source == NO_UNIT do continue
		src := &s.units[u.source]
		// Brightness follows signal, from faint just above the feral line to
		// full at 100%, and weak links shade toward feral amber.
		thr := s.tuning.mesh.feral_threshold
		k := clamp((u.signal - thr) / max(1 - thr, 0.01), 0, 1)
		col := linalg.lerp(FERAL_COLOR, TEAM_COLOR[u.team], min(k * 2.5, 1))
		a := 0.12 + 0.88 * k * k
		if view do a = min(max(a * bright, 0.45 + 0.55 * k), 1) // even weak links read
		seed := u32(i) * 2654435761 ~ frame * 40503
		lightning(r, s, src.pos, u.pos, with_alpha(col, a), seed)
		if u.signal > 0.6 || view {
			// Strong links get a second, fainter strand (every link in mesh view).
			lightning(r, s, src.pos, u.pos, with_alpha(col, a * 0.4), seed ~ 0x9E3779B9)
		}
		if pulse > 0 {
			// Where the pulse front crosses this link, a bright bead.
			d0 := hops_from_hq(s, u.source)
			l := linalg.distance(src.pos, u.pos)
			if front >= d0 && front <= d0 + l && l > 0.01 {
				p := to_px(s, linalg.lerp(src.pos, u.pos, (front - d0) / l))
				glow := linalg.lerp(col, [4]f32{1, 1, 1, 1}, 0.5)
				fill_poly(r, p, pt(s, 7), 12, 0, with_alpha(glow, pulse * 0.25))
				fill_poly(r, p, pt(s, 4), 12, 0, with_alpha(glow, pulse * 0.6))
				fill_poly(r, p, pt(s, 2), 12, 0, with_alpha({1, 1, 1, 1}, pulse))
			}
		}
	}
}

// How far the signal has travelled to reach `id`, along its chain of
// sources back to the HQ (map units).
hops_from_hq :: proc(s: ^State, id: Unit_Id) -> f32 {
	d: f32
	cur := id
	for _ in 0 ..< 64 {
		u := &s.units[cur]
		if u.source == NO_UNIT do break
		d += linalg.distance(u.pos, s.units[u.source].pos)
		cur = u.source
	}
	return d
}

// A jagged line from a to b (map units), jags across the line up to ~0.6 u.
lightning :: proc(r: ^sdl.Renderer, s: ^State, a, b: [2]f32, col: [4]f32, seed: u32) {
	MAX :: 24
	d := b - a
	l := linalg.length(d)
	if l < 0.01 do return
	n := clamp(int(l / 1.5), 2, MAX)
	normal := [2]f32{-d.y, d.x} / l
	pts: [MAX + 1]sdl.FPoint
	h := seed
	for i in 0 ..= n {
		t := f32(i) / f32(n)
		p := a + d * t
		if i > 0 && i < n {
			h = h * 1664525 + 1013904223
			jag := (f32(h >> 8) / f32(1 << 24) - 0.5) * 1.2
			p += normal * jag * math.sin(t * math.PI) // calm at both ends
		}
		q := to_px(s, p)
		pts[i] = {q.x, q.y}
	}
	// Thickness: a line per pixel across, about 1 point wide, so it reads
	// on a Retina screen.
	set_color(r, col)
	nx, ny := normal.x, normal.y
	w := max(int(s.px_per_pt), 1)
	for k in 0 ..< w {
		off := f32(k) - f32(w - 1) / 2
		shifted: [MAX + 1]sdl.FPoint
		for i in 0 ..= n do shifted[i] = {pts[i].x + nx * off, pts[i].y + ny * off}
		sdl.RenderLines(r, &shifted[0], c.int(n + 1))
	}
}

draw_unit :: proc(r: ^sdl.Renderer, s: ^State, u: ^Unit) {
	st := stats(&s.tuning, u.kind)
	c := to_px(s, u.pos)
	rad := max(st.size * s.camera.zoom * s.px_per_pt, 3)
	col := TEAM_COLOR[u.team]
	if u.feral {
		// Flickers between amber and dim: out of signal.
		on := int(s.frame_time * 6 + f64(u.pos.x)) % 2 == 0
		col = on ? FERAL_COLOR : with_alpha(FERAL_COLOR, 0.4)
	}
	if is_building(u.kind) && u.kind != .HQ && u.built >= 1 && u.signal < s.tuning.mesh.feral_threshold {
		// Cut off from the mesh: flickers amber like a feral drone.
		on := int(s.frame_time * 3) % 2 == 0
		col = on ? FERAL_COLOR : with_alpha(col, 0.6)
	}
	if u.built < 1 {
		// A building site: faint, with its progress around it.
		col = with_alpha(col, 0.35)
		arc(r, c, rad * 1.4, -math.PI / 2, math.TAU * u.built, TEAM_COLOR[u.team])
	}
	switch u.kind {
	case .HQ, .Tower, .Factory, .Scrapyard:
		draw_building(r, s, u, c, rad, col)
	case .Bumbler, .Wasp, .Relay:
		draw_drone(r, s, c, rad, col, u)
	}
	if u.kind == .Bumbler {
		if u.carry > 0 do fill_poly(r, c + {0, rad * 0.9}, rad * 0.3, 4, 0, SCRAP_COLOR)
		if u.arming {
			// Visible to the enemy: a pulsing red ring while it arms.
			pulse := f32(0.5 + 0.5 * math.sin(s.frame_time * 12))
			ring(r, c, rad * (1.4 + 0.3 * pulse), with_alpha(ARMED_COLOR, 0.5 + 0.5 * pulse))
		}
		if u.armed && !s.tuning.combat.always_armed do fill_poly(r, c, rad * 0.5, 8, 0, ARMED_COLOR)
	}
	if hpf := u.hp / st.hp; hpf < 0.999 && u.built >= 1 {
		w := rad * 2
		y := c.y + rad * 1.5
		set_color(r, {0, 0, 0, 0.6})
		sdl.RenderFillRect(r, &sdl.FRect{c.x - w / 2, y, w, max(s.px_per_pt * 1.5, 2)})
		set_color(r, hpf > 0.35 ? [4]f32{0.4, 0.9, 0.4, 0.9} : [4]f32{1, 0.3, 0.2, 0.9})
		sdl.RenderFillRect(r, &sdl.FRect{c.x - w / 2, y, w * hpf, max(s.px_per_pt * 1.5, 2)})
	}
	if u.selected do ring(r, c, rad * 1.9, with_alpha({1, 1, 1, 1}, 0.8))
	if u.stance == .Hold_Fire && !u.feral {
		// Hold fire: a slash through the drone.
		set_color(r, with_alpha({1, 1, 1, 1}, 0.7))
		sdl.RenderLine(r, c.x - rad * 1.3, c.y + rad * 1.3, c.x + rad * 1.3, c.y - rad * 1.3)
	}
	if s.mesh_view && st.link_range > 0 && !u.feral {
		ring(r, c, st.link_range * s.camera.zoom * s.px_per_pt, with_alpha(col, min(0.15 * s.settings.mesh_view_brightness, 0.6)))
	}
	if (s.settings.debug_overlay || s.mesh_view) && u.kind != .HQ && s.mode != .Menu {
		text(r, s, c.x + rad * 1.4, c.y - rad * 1.4, fmt.ctprintf("%d%%", int(u.signal * 100 + 0.5)), with_alpha(col, s.mesh_view ? 0.95 : 0.7))
	}
}

// Drones, temporary looks until the visual pass. Each kind has its own
// silhouette and drawn size (gameplay size stays in tuning):
//
//	Bumbler  small, fat round striped body, short arms (a bee)
//	Wasp     big, long arrow body pointing where it flies, gun barrel
//	Relay    medium, thin frame, antenna mast and a halo
DRAW_SCALE := [Kind]f32{.Bumbler = 1.0, .Wasp = 1.6, .Relay = 1.15, .HQ = 1, .Tower = 1, .Factory = 1, .Scrapyard = 1}

draw_drone :: proc(r: ^sdl.Renderer, s: ^State, ctr: [2]f32, rad0: f32, col: [4]f32, u: ^Unit) {
	rad := rad0 * DRAW_SCALE[u.kind]
	// Facing: where it's flying, else east for us and west for them.
	dir := [2]f32{u.team == .Player ? 1 : -1, 0}
	if l := linalg.length(u.vel); l > 0.05 do dir = u.vel / l
	side := [2]f32{-dir.y, dir.x}
	set_color(r, col)
	arms := u.kind == .Bumbler ? f32(0.7) : 1
	for k in 0 ..< 4 {
		a := math.PI / 4 + f32(k) * math.PI / 2
		tip := ctr + rad * arms * [2]f32{math.cos(a), math.sin(a)}
		sdl.RenderLine(r, ctr.x, ctr.y, tip.x, tip.y)
		ring(r, tip, rad * (u.kind == .Wasp ? 0.35 : 0.4), col)
	}
	#partial switch u.kind {
	case .Bumbler:
		fill_poly(r, ctr, rad * 0.6, 10, 0, col)
		// Two dark stripes across the body.
		set_color(r, GROUND)
		for k in ([2]f32{-0.2, 0.2}) {
			a := ctr + dir * rad * k
			sdl.RenderLine(r, a.x - side.x * rad * 0.55, a.y - side.y * rad * 0.55, a.x + side.x * rad * 0.55, a.y + side.y * rad * 0.55)
		}
	case .Wasp:
		// An arrow body and a gun barrel out front.
		nose := ctr + dir * rad * 0.9
		tail := ctr - dir * rad * 0.6
		fill_tri(r, nose, tail + side * rad * 0.35, tail - side * rad * 0.35, col)
		gun := ctr + dir * rad * 1.5
		set_color(r, col)
		sdl.RenderLine(r, nose.x, nose.y, gun.x, gun.y)
	case .Relay:
		fill_poly(r, ctr, rad * 0.25, 6, 0, col)
		ring(r, ctr, rad * 1.5, with_alpha(col, 0.6))
		ring(r, ctr, rad * 1.8, with_alpha(col, 0.25))
	}
}

fill_tri :: proc(r: ^sdl.Renderer, a, b, d: [2]f32, col: [4]f32) {
	fc := sdl.FColor{col.r, col.g, col.b, col.a}
	verts := [3]sdl.Vertex{{position = {a.x, a.y}, color = fc}, {position = {b.x, b.y}, color = fc}, {position = {d.x, d.y}, color = fc}}
	sdl.SetRenderDrawBlendMode(r, {.BLEND})
	sdl.RenderGeometry(r, nil, &verts[0], 3, nil, 0)
}

fill_poly :: proc(r: ^sdl.Renderer, ctr: [2]f32, rad: f32, sides: int, rot: f32, col: [4]f32) {
	MAX :: 12
	n := clamp(sides, 3, MAX)
	verts: [MAX + 1]sdl.Vertex
	idx: [MAX * 3]c.int
	fc := sdl.FColor{col.r, col.g, col.b, col.a}
	verts[0] = {position = {ctr.x, ctr.y}, color = fc}
	for i in 0 ..< n {
		a := rot + f32(i) / f32(n) * math.TAU
		verts[i + 1] = {position = {ctr.x + rad * math.cos(a), ctr.y + rad * math.sin(a)}, color = fc}
		idx[i * 3 + 0] = 0
		idx[i * 3 + 1] = c.int(i + 1)
		idx[i * 3 + 2] = c.int((i + 1) % n + 1)
	}
	sdl.SetRenderDrawBlendMode(r, {.BLEND})
	sdl.RenderGeometry(r, nil, &verts[0], c.int(n + 1), &idx[0], c.int(n * 3))
}

draw_features :: proc(r: ^sdl.Renderer, s: ^State) {
	harvestable := s.mode != .Menu && selected_bumblers(s) > 0
	for &f in s.features {
		if !f.alive do continue
		c := to_px(s, f.pos)
		rad := f.size * s.camera.zoom * s.px_per_pt
		switch f.kind {
		case .Ruin:
			draw_ruin(r, s, &f, harvestable)
		case .Scrap:
			fill_poly(r, c, rad, 5, f.pos.x, with_alpha(SCRAP_COLOR, 0.7))
			if harvestable do ring(r, c, rad * 1.5, with_alpha(SCRAP_COLOR, 0.35 + 0.3 * (0.5 + 0.5 * math.sin(f32(s.frame_time) * 4))))
			if s.camera.zoom >= 4 do text_centered(r, s, c.x, c.y - rad - pt(s, 12), fmt.ctprintf("SCRAP %d", int(f.amount + 0.5)), with_alpha(SCRAP_COLOR, 0.7))
		case .Tree:
			fill_poly(r, c, rad, 7, f.pos.y, with_alpha(TREE_COLOR, 0.9))
		}
	}
}

// A short tracer for each shot fired in the last tenth of a second.
draw_shots :: proc(r: ^sdl.Renderer, s: ^State) {
	for &u in s.units {
		if !u.alive || u.shot_age > 0.1 do continue
		t := unit(s, u.shot_at)
		if t == nil do continue
		a, b := to_px(s, u.pos), to_px(s, t.pos)
		set_color(r, with_alpha(u.team == .Player ? [4]f32{0.8, 1, 1, 1} : [4]f32{1, 0.8, 0.6, 1}, 0.9))
		sdl.RenderLine(r, a.x, a.y, b.x, b.y)
	}
}

draw_effects :: proc(r: ^sdl.Renderer, s: ^State) {
	LIFE :: 0.5
	for &e in s.effects {
		age := f32(s.frame_time - e.born)
		if e.born == 0 || age > LIFE || age < 0 do continue
		k := age / LIFE
		c := to_px(s, e.pos)
		rad := e.size * s.camera.zoom * s.px_per_pt * (0.4 + k)
		col := e.kind == .Blast ? ARMED_COLOR : FERAL_COLOR
		fill_poly(r, c, rad * 0.7, 10, 0, with_alpha(col, 0.5 * (1 - k)))
		ring(r, c, rad, with_alpha(col, 1 - k))
	}
}
