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

draw_world :: proc(r: ^sdl.Renderer, s: ^State) {
	draw_world_grid(r, s)
	draw_mesh(r, s)
	for &u in s.units do if u.alive && is_building(u.kind) do draw_unit(r, s, &u)
	for &u in s.units do if u.alive && !is_building(u.kind) do draw_unit(r, s, &u)
	draw_hud(r, s)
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
	for &u, i in s.units {
		if !u.alive || u.source == NO_UNIT do continue
		src := &s.units[u.source]
		col := TEAM_COLOR[u.team]
		a := clamp(u.signal, 0.08, 1)
		seed := u32(i) * 2654435761 ~ frame * 40503
		lightning(r, s, src.pos, u.pos, with_alpha(col, a), seed)
		if u.signal > 0.6 {
			// Strong links get a second, fainter strand.
			lightning(r, s, src.pos, u.pos, with_alpha(col, a * 0.4), seed ~ 0x9E3779B9)
		}
	}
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
	switch u.kind {
	case .HQ:
		fill_poly(r, c, rad, 6, 0, with_alpha(col, 0.85))
		ring(r, c, rad * 1.25, with_alpha(col, 0.5))
	case .Tower:
		fill_poly(r, c, rad, 3, -math.PI / 2, with_alpha(col, 0.85))
	case .Factory:
		fill_poly(r, c, rad, 4, math.PI / 4, with_alpha(col, 0.85))
	case .Scrapyard:
		fill_poly(r, c, rad, 5, -math.PI / 2, with_alpha(col, 0.6))
	case .Bumbler, .Wasp, .Relay:
		draw_quad(r, c, rad, col, u.kind)
	}
	if u.selected do ring(r, c, rad * 1.9, with_alpha({1, 1, 1, 1}, 0.8))
	if u.stance == .Hold_Fire && !u.feral {
		// Hold fire: a slash through the drone.
		set_color(r, with_alpha({1, 1, 1, 1}, 0.7))
		sdl.RenderLine(r, c.x - rad * 1.3, c.y + rad * 1.3, c.x + rad * 1.3, c.y - rad * 1.3)
	}
	if s.mesh_view && st.link_range > 0 && !u.feral {
		ring(r, c, st.link_range * s.camera.zoom * s.px_per_pt, with_alpha(col, 0.15))
	}
	if (s.settings.debug_overlay || s.mesh_view) && u.kind != .HQ {
		text(r, s, c.x + rad * 1.4, c.y - rad * 1.4, fmt.ctprintf("%d%%", int(u.signal * 100 + 0.5)), with_alpha(col, 0.7))
	}
}

// A quadcopter from above: an X frame with four rotors.
draw_quad :: proc(r: ^sdl.Renderer, ctr: [2]f32, rad: f32, col: [4]f32, kind: Kind) {
	set_color(r, col)
	for k in 0 ..< 4 {
		a := math.PI / 4 + f32(k) * math.PI / 2
		tip := ctr + rad * [2]f32{math.cos(a), math.sin(a)}
		sdl.RenderLine(r, ctr.x, ctr.y, tip.x, tip.y)
		ring(r, tip, rad * 0.45, col)
	}
	switch kind {
	case .Wasp:  fill_poly(r, ctr, rad * 0.45, 3, -math.PI / 2, col) // gun drone: a pointed body
	case .Relay: ring(r, ctr, rad * 1.5, with_alpha(col, 0.6))      // antenna halo
	case .Bumbler, .HQ, .Tower, .Factory, .Scrapyard: fill_poly(r, ctr, rad * 0.35, 8, 0, col)
	}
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
