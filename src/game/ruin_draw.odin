/*
Ruins drawn so they read as salvage without the tutorial (Mark,
2026-12-08): a cracked foundation, broken wall stubs with jagged ends,
rubble around it, glinting scrap metal, and the scrap left shown on top.
With Bumblers selected, ruins pulse to say "harvest me". Plain SDL 2D,
temporary until the visual pass. Every ruin looks different but the same
every frame: the shapes come from a hash of its position.
*/
package game

import "core:fmt"
import "core:math"
import "core:math/linalg"
import sdl "vendor:sdl3"

RUBBLE_COLOR :: [4]f32{0.36, 0.35, 0.33, 1}
WALL_COLOR   :: [4]f32{0.62, 0.6, 0.55, 1}
SLAB_COLOR   :: [4]f32{0.2, 0.2, 0.19, 1}
GLINT_COLOR  :: [4]f32{1.0, 0.92, 0.65, 1}

Rng :: struct { h: u32 }

rng_for :: proc(p: [2]f32) -> Rng {
	return {u32(i32(p.x * 73.1)) * 2654435761 ~ u32(i32(p.y * 91.7)) * 40503 + 1}
}

// 0..1
rnd :: proc(g: ^Rng) -> f32 {
	g.h = g.h * 1664525 + 1013904223
	return f32(g.h >> 8) / f32(1 << 24)
}

draw_ruin :: proc(r: ^sdl.Renderer, s: ^State, f: ^Feature, harvestable: bool) {
	c := to_px(s, f.pos)
	rad := f.size * s.camera.zoom * s.px_per_pt
	g := rng_for(f.pos)
	full := clamp(f.amount / s.tuning.economy.ruin_scrap, 0, 2)

	// The footprint of a wrecked building: a square slab, a little askew.
	rot := rnd(&g) * math.TAU
	ax := [2]f32{math.cos(rot), math.sin(rot)}
	ay := [2]f32{-ax.y, ax.x}
	h := rad * 0.8 // half side
	corners: [4][2]f32
	for i in 0 ..< 4 {
		sx: f32 = i == 1 || i == 2 ? 1 : -1
		sy: f32 = i >= 2 ? 1 : -1
		corners[i] = c + ax * sx * h * (1 + 0.12 * rnd(&g)) + ay * sy * h * (1 + 0.12 * rnd(&g))
	}
	fill_fan(r, c, corners[:], with_alpha(SLAB_COLOR, 0.95))

	// Rubble spilling out past the walls, fewer chunks as it's picked over.
	chunks := 5 + int(8 * min(full, 1))
	for _ in 0 ..< chunks {
		a := rnd(&g) * math.TAU
		d := rad * (0.5 + 0.7 * rnd(&g))
		sz := rad * (0.07 + 0.09 * rnd(&g))
		fill_poly(r, c + d * [2]f32{math.cos(a), math.sin(a)}, sz, 4 + int(rnd(&g) * 3), rnd(&g) * 3, with_alpha(RUBBLE_COLOR, 0.95))
	}

	// Walls: what's left of the four sides, with gaps and jagged breaks.
	w := max(rad * 0.15, 2)
	for i in 0 ..< 4 {
		a, b := corners[i], corners[(i + 1) % 4]
		if i == 0 {
			// One side mostly standing.
			t1 := 0.7 + 0.3 * rnd(&g)
			wall_stub(r, a, linalg.lerp(a, b, t1), w, t1 < 0.98, &g)
			continue
		}
		if rnd(&g) < 0.25 do continue // this side is gone
		// A stub from each corner, broken partway.
		t0 := 0.15 + 0.3 * rnd(&g)
		wall_stub(r, a, linalg.lerp(a, b, t0), w, true, &g)
		if rnd(&g) < 0.6 {
			t1 := 0.6 + 0.25 * rnd(&g)
			wall_stub(r, b, linalg.lerp(a, b, t1), w, true, &g)
		}
	}

	// Twisted girders inside: metal worth salvaging.
	for _ in 0 ..< 2 {
		a := c + (ax * (rnd(&g) - 0.5) + ay * (rnd(&g) - 0.5)) * h * 1.2
		b := c + (ax * (rnd(&g) - 0.5) + ay * (rnd(&g) - 0.5)) * h * 1.2
		thick_line(r, a, b, max(w * 0.45, 1.5), with_alpha(SCRAP_COLOR, 0.8))
	}

	// Scrap metal: bright bits, one glinting now and then.
	bits := 2 + int(3 * min(full, 1))
	for i in 0 ..< bits {
		a := rnd(&g) * math.TAU
		p := c + rad * 0.55 * rnd(&g) * [2]f32{math.cos(a), math.sin(a)}
		fill_poly(r, p, max(rad * 0.12, 2.5), 4, rnd(&g) * 3, SCRAP_COLOR)
		phase := f32(math.mod(s.frame_time * 0.6 + f64(rnd(&g)) * 7 + f64(i), 3.0))
		if phase < 0.25 {
			k := math.sin(phase / 0.25 * math.PI)
			arm := max(rad * 0.35, 4) * k
			set_color(r, with_alpha(GLINT_COLOR, 0.9 * k))
			sdl.RenderLine(r, p.x - arm, p.y, p.x + arm, p.y)
			sdl.RenderLine(r, p.x, p.y - arm, p.x, p.y + arm)
		}
	}

	// With Bumblers selected: a slow pulse says "harvest me".
	if harvestable {
		pulse := 0.5 + 0.5 * math.sin(f32(s.frame_time) * 4)
		ring(r, c, rad * (1.35 + 0.1 * pulse), with_alpha(SCRAP_COLOR, 0.35 + 0.4 * pulse))
	}

	// What's left, on top, with a scrap chip beside the number.
	if s.camera.zoom >= 4 {
		y := c.y - rad * 1.3 - pt(s, 12)
		label := fmt.ctprintf("SCRAP %d", int(f.amount + 0.5))
		text_centered(r, s, c.x, y, label, SCRAP_COLOR)
	}
}

// A wall from `a` toward `b`; a broken one ends in a jagged chunk.
wall_stub :: proc(r: ^sdl.Renderer, a, b: [2]f32, w: f32, broken: bool, g: ^Rng) {
	thick_line(r, a, b, w, WALL_COLOR)
	fill_poly(r, a, w * 0.6, 4, 0.78, WALL_COLOR) // the corner post
	if broken do fill_poly(r, b, w * 0.85, 3, rnd(g) * 6, WALL_COLOR)
}

// A filled polygon from a centre and its rim points.
fill_fan :: proc(r: ^sdl.Renderer, ctr: [2]f32, rim: [][2]f32, col: [4]f32) {
	MAX :: 16
	n := min(len(rim), MAX)
	verts: [MAX + 1]sdl.Vertex
	idx: [MAX * 3]i32
	fc := sdl.FColor{col.r, col.g, col.b, col.a}
	verts[0] = {position = {ctr.x, ctr.y}, color = fc}
	for i in 0 ..< n {
		verts[i + 1] = {position = {rim[i].x, rim[i].y}, color = fc}
		idx[i * 3 + 0] = 0
		idx[i * 3 + 1] = i32(i + 1)
		idx[i * 3 + 2] = i32((i + 1) % n + 1)
	}
	sdl.SetRenderDrawBlendMode(r, {.BLEND})
	sdl.RenderGeometry(r, nil, &verts[0], i32(n + 1), &idx[0], i32(n * 3))
}

// A line `w` pixels thick.
thick_line :: proc(r: ^sdl.Renderer, a, b: [2]f32, w: f32, col: [4]f32) {
	d := b - a
	l := linalg.length(d)
	if l < 0.01 do return
	n := [2]f32{-d.y, d.x} / l * (w / 2)
	fc := sdl.FColor{col.r, col.g, col.b, col.a}
	q := [4][2]f32{a + n, b + n, b - n, a - n}
	verts: [4]sdl.Vertex
	for p, i in q do verts[i] = {position = {p.x, p.y}, color = fc}
	idx := [6]i32{0, 1, 2, 0, 2, 3}
	sdl.SetRenderDrawBlendMode(r, {.BLEND})
	sdl.RenderGeometry(r, nil, &verts[0], 4, &idx[0], 6)
}
