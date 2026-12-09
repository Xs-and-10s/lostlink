/*
Buildings, code-drawn like the ruins (Mark, 2026-12-08): each keeps its
silhouette so it reads at a glance, with detail inside it.

	HQ         hexagon: armoured plating, a dish with a turning radar sweep
	Tower      triangle: a lattice mast with a blinking beacon; broadcast
	           arcs pulse while it boosts the mesh
	Factory    square: sawtooth roof with lit windows, smokestacks that puff
	           and a hazard-striped bay door that glows while producing
	Scrapyard  circle: a walled yard full of scrap, a crusher that chews,
	           a conveyor, and a magnet crane at the rim swinging between them

A site under construction is a faint silhouette with scaffolding over it;
a building cut off from the mesh gets the amber flicker (its colour comes
in already set). Temporary looks until the visual pass.
*/
package game

import "core:fmt"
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
		busy := u.queue_n > 0 && working
		glow := [4]f32{1, 0.85, 0.5, col.a}
		// Smokestacks behind the roof, puffing while it's making something.
		for k in 0 ..< 2 {
			x := c.x + h * (0.35 + 0.3 * f32(k))
			stack := sdl.FRect{x - h * 0.09, c.y - h * 1.35, h * 0.18, h * 0.5}
			set_color(r, dark)
			sdl.RenderFillRect(r, &stack)
			set_color(r, col)
			sdl.RenderRect(r, &stack)
			if busy {
				for j in 0 ..< 3 {
					ph := math.mod(t * 0.7 + f32(j) / 3 + f32(k) * 0.5, 1)
					p := [2]f32{x + h * 0.25 * ph, c.y - h * 1.35 - h * 0.9 * ph}
					fill_poly(r, p, h * (0.08 + 0.12 * ph), 10, 0, with_alpha({0.7, 0.72, 0.75, 1}, 0.5 * (1 - ph)))
				}
			}
		}
		fill_poly(r, c, rad, 4, math.PI / 4, with_alpha(dark, 0.97))
		// Sawtooth roof: three bays, each with a glowing north-light window.
		N :: 3
		roof_lo := c.y - h * 0.05
		roof_hi := c.y - h * 0.8
		for i in 0 ..< N {
			x0 := c.x - h + f32(i) * 2 * h / N
			x1 := x0 + 2 * h / N
			fill_tri(r, {x0, roof_lo}, {x1, roof_hi}, {x1, roof_lo}, with_alpha(col, 0.35))
			// The window on the steep face.
			wx := x1 - h * 0.08
			win := sdl.FRect{wx - h * 0.1, roof_hi + h * 0.12, h * 0.1, (roof_lo - roof_hi) * 0.7}
			set_color(r, with_alpha(working ? glow : col, working ? 0.85 : 0.3))
			sdl.RenderFillRect(r, &win)
			thick_line(r, {x0, roof_lo}, {x1, roof_hi}, line * 0.7, col)
			thick_line(r, {x1, roof_hi}, {x1, roof_lo}, line * 0.7, col)
		}
		thick_line(r, {c.x - h, roof_lo}, {c.x + h, roof_lo}, line * 0.8, col)
		// The bay door, hazard stripes along its top, lit while producing.
		door := sdl.FRect{c.x - h * 0.6, c.y + h * 0.25, h * 1.2, h * 0.75}
		lit: f32 = busy ? 0.55 + 0.3 * math.sin(t * 5) : 0.12
		set_color(r, with_alpha(busy ? glow : col, lit * col.a))
		sdl.RenderFillRect(r, &door)
		for k in 1 ..< 4 {
			y := door.y + door.h * f32(k) / 4
			set_color(r, with_alpha(col, 0.45))
			sdl.RenderLine(r, door.x, y, door.x + door.w, y)
		}
		band := door.y - h * 0.12
		M :: 6
		for k in 0 ..< M {
			x0 := door.x + door.w * f32(k) / M
			x1 := door.x + door.w * f32(k + 1) / M
			stripe := k % 2 == 0 ? [4]f32{0.95, 0.75, 0.2, col.a} : [4]f32{0.1, 0.1, 0.1, col.a}
			fill_tri(r, {x0, band}, {x1, band}, {x0, door.y}, stripe)
			fill_tri(r, {x1, band}, {x1, door.y}, {x0, door.y}, stripe)
		}
		set_color(r, col)
		sdl.RenderRect(r, &door)
		outline(r, c, rad, 4, math.PI / 4, line * 1.3, col)
		// Corner bolts.
		for i in 0 ..< 4 {
			sx: f32 = i % 2 == 0 ? -1 : 1
			sy: f32 = i < 2 ? -1 : 1
			fill_poly(r, c + {sx, sy} * h * 0.86, max(line * 0.7, 1.5), 6, 0, col)
		}

	case .Scrapyard:
		// A walled yard: a double rim with a gate gap at the bottom left.
		fill_poly(r, c, rad, 20, 0, with_alpha(dark, 0.97))
		arc(r, c, rad, math.PI * 0.8, math.PI * 1.75, col)
		arc(r, c, rad * 0.92, math.PI * 0.8, math.PI * 1.75, with_alpha(col, 0.5))
		// Scrap heaps filling the bottom of the yard.
		g := rng_for(u.pos)
		for _ in 0 ..< 18 {
			a := math.PI * (0.1 + 0.8 * rnd(&g))
			d := rad * (0.25 + 0.55 * rnd(&g))
			p := c + d * [2]f32{math.cos(a), math.sin(a)}
			fill_poly(r, p, rad * (0.05 + 0.07 * rnd(&g)), 4 + int(rnd(&g) * 2), rnd(&g) * 3, with_alpha(rnd(&g) < 0.35 ? RUBBLE_COLOR : SCRAP_COLOR, 0.95 * col.a))
		}
		// The crusher, top left, with a conveyor running down to the heaps.
		hc := c + {-rad * 0.38, -rad * 0.32}
		hs := rad * 0.22
		thick_line(r, hc + {hs * 0.6, hs}, c + {-rad * 0.05, rad * 0.25}, line * 1.6, with_alpha(col, 0.35))
		thick_line(r, hc + {hs * 0.6, hs}, c + {-rad * 0.05, rad * 0.25}, line * 0.5, with_alpha(col, 0.8))
		hop := sdl.FRect{hc.x - hs, hc.y - hs, hs * 2, hs * 2}
		set_color(r, with_alpha(col, 0.3))
		sdl.RenderFillRect(r, &hop)
		set_color(r, col)
		sdl.RenderRect(r, &hop)
		chew := working ? 0.5 + 0.5 * math.sin(t * 8) : 0
		for k in 0 ..< 3 {
			x := hop.x + hop.w * (f32(k) + 0.5) / 3
			fill_tri(r, {x - hs * 0.25, hop.y + hs * 0.3 * chew}, {x + hs * 0.25, hop.y + hs * 0.3 * chew}, {x, hc.y + hs * 0.4}, col)
		}
		// A magnet crane standing at the rim (right), its lattice boom
		// swinging between the heaps and the crusher while linked.
		pivot := c + {rad * 0.62, -rad * 0.2}
		swing := working ? 0.5 + 0.5 * math.sin(t * 0.9) : 0.5
		a := linalg.lerp(f32(math.PI * 0.75), f32(math.PI * 1.12), swing)
		dir := [2]f32{math.cos(a), math.sin(a)}
		side := [2]f32{-dir.y, dir.x} * rad * 0.05
		tip := pivot + dir * rad * 0.95
		thick_line(r, pivot + side, tip + side * 0.4, line * 0.6, col)
		thick_line(r, pivot - side, tip - side * 0.4, line * 0.6, col)
		for k in 1 ..< 5 {
			f0 := f32(k - 1) / 5
			f1 := f32(k) / 5
			thick_line(r, pivot + dir * rad * 0.95 * f0 + side * (1 - 0.6 * f0), pivot + dir * rad * 0.95 * f1 - side * (1 - 0.6 * f1), line * 0.35, with_alpha(col, 0.7))
		}
		cab := sdl.FRect{pivot.x - rad * 0.1, pivot.y - rad * 0.1, rad * 0.2, rad * 0.2}
		set_color(r, col)
		sdl.RenderFillRect(r, &cab)
		// The magnet on its cable, carrying a chunk on the way to the crusher.
		thick_line(r, tip, tip + {0, rad * 0.1}, line * 0.4, col)
		mag := tip + {0, rad * 0.16}
		fill_poly(r, mag, rad * 0.09, 12, 0, col)
		if working && math.cos(t * 0.9) > 0 do fill_poly(r, mag + {0, rad * 0.11}, rad * 0.06, 4, t, SCRAP_COLOR)

	case .Bumbler, .Wasp, .Relay:
	}

	if u.built < 1 {
		scaffolding(r, c, rad, line, u.built)
		// The crew's speed, beside the site: more Bumblers, faster.
		if n := builders_at(s, Unit_Id((uintptr(u) - uintptr(&s.units[0])) / size_of(Unit))); n > 0 {
			text(r, s, c.x + rad + pt(s, 4), c.y - rad, fmt.ctprintf("x%.1f", build_speedup(s, n)), {0.85, 0.8, 0.6, 1})
		}
	}
}

// A polygon outline as thick lines (same corners as fill_poly).
outline :: proc(r: ^sdl.Renderer, c: [2]f32, rad: f32, n: int, rot, w: f32, col: [4]f32) {
	for i in 0 ..< n {
		a0 := rot + f32(i) / f32(n) * math.TAU
		a1 := rot + f32(i + 1) / f32(n) * math.TAU
		thick_line(r, c + rad * [2]f32{math.cos(a0), math.sin(a0)}, c + rad * [2]f32{math.cos(a1), math.sin(a1)}, w, col)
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
