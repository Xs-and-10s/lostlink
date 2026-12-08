/*
Buildings, code-drawn like the ruins (Mark, 2026-12-08): each keeps its
silhouette so it reads at a glance, with detail inside it.

	HQ         hexagon: armoured plating, a dish with a turning radar sweep
	Tower      triangle: a lattice mast with a blinking beacon; broadcast
	           arcs pulse while it boosts the mesh
	Factory    square: sawtooth roof, a bay door that lights while building
	Scrapyard  circle: a yard with two crusher gears turning and a scrap heap

A site under construction is a faint silhouette with scaffolding over it;
a building cut off from the mesh gets the amber flicker (its colour comes
in already set). Temporary looks until the visual pass.
*/
package game

import "core:math"
import "core:math/linalg"
import sdl "vendor:sdl3"

draw_building :: proc(r: ^sdl.Renderer, s: ^State, u: ^Unit, c: [2]f32, rad: f32, col: [4]f32) {
	t := f32(s.frame_time)
	dark := [4]f32{col.r * 0.3, col.g * 0.3, col.b * 0.3, col.a}
	line := max(rad * 0.08, 1.5)
	working := u.built >= 1 && u.signal >= s.tuning.mesh.feral_threshold

	switch u.kind {
	case .HQ:
		fill_poly(r, c, rad, 6, 0, with_alpha(dark, 0.95))
		outline(r, c, rad, 6, 0, line * 1.3, col)
		outline(r, c, rad * 0.72, 6, 0, line * 0.6, with_alpha(col, 0.6))
		// Plating seams from the inner hex to the corners.
		for i in 0 ..< 6 {
			a := f32(i) / 6 * math.TAU
			d := [2]f32{math.cos(a), math.sin(a)}
			thick_line(r, c + d * rad * 0.72, c + d * rad * 0.95, line * 0.5, with_alpha(col, 0.5))
		}
		// The dish, and a radar sweep turning over it.
		fill_poly(r, c, rad * 0.38, 16, 0, with_alpha(col, 0.85))
		ring(r, c, rad * 0.5, with_alpha(col, 0.7))
		if working {
			a := t * 1.5
			thick_line(r, c, c + rad * 0.68 * [2]f32{math.cos(a), math.sin(a)}, line * 0.7, with_alpha({1, 1, 1, 1}, 0.7))
		}
		ring(r, c, rad * 1.25, with_alpha(col, 0.5))

	case .Tower:
		top := c + {0, -rad}
		bl := c + rad * [2]f32{-0.866, 0.5}
		br := c + rad * [2]f32{0.866, 0.5}
		fill_poly(r, c, rad, 3, -math.PI / 2, with_alpha(dark, 0.9))
		// Lattice: the frame and cross-bracing up the mast.
		thick_line(r, bl, top, line, col)
		thick_line(r, br, top, line, col)
		thick_line(r, bl, br, line, col)
		for k in 1 ..< 4 {
			f := f32(k) / 4
			a := linalg.lerp(bl, top, f)
			b := linalg.lerp(br, top, f)
			thick_line(r, a, b, line * 0.5, with_alpha(col, 0.7))
			if k < 3 {
				a2 := linalg.lerp(bl, top, f + 0.25)
				thick_line(r, a, linalg.lerp(br, top, f + 0.25), line * 0.4, with_alpha(col, 0.45))
				thick_line(r, b, a2, line * 0.4, with_alpha(col, 0.45))
			}
		}
		// Beacon, and broadcast arcs while it boosts.
		on := !working || math.mod(t + u.pos.x, 1.2) < 0.6
		fill_poly(r, top, max(rad * 0.13, 2), 8, 0, on ? [4]f32{1, 1, 1, col.a} : with_alpha(col, 0.6))
		if working {
			for k in 0 ..< 2 {
				ph := math.mod(t * 0.8 + f32(k) * 0.5, 1)
				arc(r, top, rad * (0.4 + 0.6 * ph), -math.PI * 0.85, math.PI * 0.7, with_alpha(col, 0.6 * (1 - ph)))
			}
		}

	case .Factory:
		h := rad * 0.707 // fill_poly's square at pi/4: half side = rad / sqrt 2
		fill_poly(r, c, rad, 4, math.PI / 4, with_alpha(dark, 0.95))
		outline(r, c, rad, 4, math.PI / 4, line * 1.3, col)
		// Sawtooth roof across the top half.
		N :: 4
		for i in 0 ..< N {
			x0 := c.x - h + f32(i) * 2 * h / N
			x1 := x0 + 2 * h / N
			y0 := c.y - h * 0.15
			thick_line(r, {x0, y0}, {x1, c.y - h * 0.75}, line * 0.6, with_alpha(col, 0.8))
			thick_line(r, {x1, c.y - h * 0.75}, {x1, y0}, line * 0.6, with_alpha(col, 0.8))
		}
		// Bay door: lit while it's making something.
		busy := u.queue_n > 0 && working
		door := sdl.FRect{c.x - h * 0.45, c.y + h * 0.2, h * 0.9, h * 0.75}
		lit := busy ? 0.55 + 0.35 * math.sin(t * 5) : 0.15
		set_color(r, with_alpha(busy ? [4]f32{1, 0.85, 0.5, 1} : col, lit * col.a))
		sdl.RenderFillRect(r, &door)
		set_color(r, col)
		sdl.RenderRect(r, &door)
		// Door slats.
		for k in 1 ..< 4 {
			y := door.y + door.h * f32(k) / 4
			set_color(r, with_alpha(col, 0.5))
			sdl.RenderLine(r, door.x, y, door.x + door.w, y)
		}

	case .Scrapyard:
		fill_poly(r, c, rad, 16, 0, with_alpha(dark, 0.95))
		ring(r, c, rad, col)
		ring(r, c, rad - line, with_alpha(col, 0.6))
		// Two crusher gears, turning while it's linked.
		spin := working ? t * 1.2 : 0
		gear(r, c + {-rad * 0.32, -rad * 0.18}, rad * 0.3, spin, line, col)
		gear(r, c + {rad * 0.3, -rad * 0.18}, rad * 0.3, -spin + 0.4, line, col)
		// The scrap heap waiting at the bottom.
		g := rng_for(u.pos)
		for _ in 0 ..< 6 {
			p := c + {(rnd(&g) - 0.5) * rad * 0.9, rad * (0.35 + 0.25 * rnd(&g))}
			fill_poly(r, p, rad * 0.09, 4, rnd(&g) * 3, with_alpha(SCRAP_COLOR, 0.9 * col.a))
		}

	case .Bumbler, .Wasp, .Relay:
	}

	if u.built < 1 do scaffolding(r, c, rad, line, u.built)
}

// A polygon outline as thick lines (same corners as fill_poly).
outline :: proc(r: ^sdl.Renderer, c: [2]f32, rad: f32, n: int, rot, w: f32, col: [4]f32) {
	for i in 0 ..< n {
		a0 := rot + f32(i) / f32(n) * math.TAU
		a1 := rot + f32(i + 1) / f32(n) * math.TAU
		thick_line(r, c + rad * [2]f32{math.cos(a0), math.sin(a0)}, c + rad * [2]f32{math.cos(a1), math.sin(a1)}, w, col)
	}
}

gear :: proc(r: ^sdl.Renderer, c: [2]f32, rad, angle, w: f32, col: [4]f32) {
	ring(r, c, rad * 0.75, col)
	fill_poly(r, c, rad * 0.25, 8, 0, col)
	for i in 0 ..< 8 {
		a := angle + f32(i) / 8 * math.TAU
		d := [2]f32{math.cos(a), math.sin(a)}
		thick_line(r, c + d * rad * 0.7, c + d * rad, w * 0.9, col)
	}
}

// Construction: a grid of poles and diagonal braces, more of it complete
// as the build goes on.
scaffolding :: proc(r: ^sdl.Renderer, c: [2]f32, rad, w, built: f32) {
	col := [4]f32{0.85, 0.8, 0.6, 0.8}
	h := rad * 0.9
	N :: 4
	shown := int(built * f32(N + 1)) + 1
	for i in 0 ..= N {
		x := c.x - h + f32(i) * 2 * h / N
		thick_line(r, {x, c.y - h}, {x, c.y + h}, w * 0.5, with_alpha(col, i < shown ? 0.8 : 0.3))
	}
	for k in 0 ..< 3 {
		y := c.y - h + f32(k) * h
		thick_line(r, {c.x - h, y}, {c.x + h, y}, w * 0.4, with_alpha(col, 0.6))
		thick_line(r, {c.x - h, y}, {c.x + h, y + h}, w * 0.3, with_alpha(col, 0.4))
	}
}
