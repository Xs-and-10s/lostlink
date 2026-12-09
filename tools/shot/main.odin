/*
Renders a frame of the real game headless (SDL's offscreen video driver and
software renderer) and saves it as a BMP. For checking visuals on a machine
with no display, such as CI or a cloud session. (Pattern from Tiny Monopole.)

	odin run tools/shot -- <out.bmp> [<W>x<H>] [seconds] [touches]

touches is a list of x:y points in pixels that land at `seconds` and are held
for HOLD seconds (default 0.3) before the capture, e.g. "900:600,1100:650".
*/
package shot

import "core:c"
import "core:fmt"
import "core:os"
import "core:strconv"
import "core:strings"
import sdl "vendor:sdl3"

import game "../../src/game"

main :: proc() {
	if len(os.args) < 2 {
		fmt.eprintln("usage: shot <out.bmp> [WxH] [seconds] [x:y,...]")
		os.exit(2)
	}
	out := os.args[1]
	w, h := 2556, 1179 // iPhone 15 Pro, landscape, in pixels
	if len(os.args) > 2 {
		dims := strings.split(os.args[2], "x")
		w, _ = strconv.parse_int(dims[0])
		h, _ = strconv.parse_int(dims[1])
	}
	secs := 1.0
	if len(os.args) > 3 do secs, _ = strconv.parse_f64(os.args[3])

	sdl.SetHint(sdl.HINT_VIDEO_DRIVER, "offscreen")
	if !sdl.Init({.VIDEO}) {
		fmt.eprintln("SDL_Init:", sdl.GetError())
		os.exit(1)
	}
	win := sdl.CreateWindow("shot", c.int(w), c.int(h), {})
	r := sdl.CreateRenderer(win, "software")
	if win == nil || r == nil {
		fmt.eprintln("window/renderer:", sdl.GetError())
		os.exit(1)
	}

	s := new(game.State)
	settings := game.DEFAULT_SETTINGS
	settings.debug_overlay = true
	if sc := os.get_env("SCENARIO", context.temp_allocator); sc != "" do settings.scenario = sc
	game.init(s, settings)
	// SELECT_BUMBLERS=1: start with your Bumblers selected.
	if os.get_env("SELECT_BUMBLERS", context.temp_allocator) != "" {
		for &u in s.units do u.selected = u.alive && u.team == .Player && u.kind == .Bumbler
	}
	// BUILDINGS=1: a showcase of every building near your HQ (a busy
	// Factory, a Tower, a site half built, a Tower cut off from the mesh).
	if os.get_env("BUILDINGS", context.temp_allocator) != "" {
		hq := s.units[s.hq[.Player]].pos
		f := game.spawn(s, .Factory, .Player, hq + {9, -8})
		s.units[f].queue[0] = .Wasp
		s.units[f].queue_n = 1
		game.spawn(s, .Tower, .Player, hq + {12, 2})
		site := game.spawn(s, .Tower, .Player, hq + {2, -11})
		s.units[site].built = 0.45
		game.spawn(s, .Tower, .Player, hq + {40, 0}) // far out: no link
		game.mesh_tick(s)
		// ZOOM=z: close in on the showcase.
		if z := strconv.atof(os.get_env("ZOOM", context.temp_allocator)); z > 0 {
			s.camera = {center = hq + {8, 0}, zoom = f32(z)}
		}
	}
	// TUT_STEP=n: skip the tutorial ahead to step n.
	if n := strconv.atoi(os.get_env("TUT_STEP", context.temp_allocator)); n > 0 {
		for s.tut.step < n do game.press(s, .Skip)
	}

	// MESH=1: the four-finger mesh view; MESH=old: as it looked before the
	// brighter view and pulses.
	if m := os.get_env("MESH", context.temp_allocator); m != "" {
		s.mesh_view = true
		if m == "old" {
			s.settings.mesh_view_brightness = 1
			s.settings.mesh_pulse = 0
		}
	}

	// Points are pixels / 3 on this fake phone.
	s.px_per_pt = 3
	DT :: 1.0 / 60.0
	t := 0.0
	for ; t < secs; t += DT do game.update(s, DT, t)

	// Fingers land and stay put for HOLD seconds (default 0.3): the hold
	// ring is part full.
	if len(os.args) > 4 {
		for p, i in strings.split(os.args[4], ",") {
			xy := strings.split(p, ":")
			x, _ := strconv.parse_f32(xy[0])
			y, _ := strconv.parse_f32(xy[1])
			game.touch(s, {id = u64(i + 1), phase = .Down, pos = {x, y} / 3, time = t})
		}
		hold := 0.3
		if v := os.get_env("HOLD", context.temp_allocator); v != "" do hold, _ = strconv.parse_f64(v)
		for end := t + hold; t < end; t += DT do game.update(s, DT, t)
	}

	game.draw(s, r)
	surf := sdl.RenderReadPixels(r, nil)
	if surf == nil || !sdl.SaveBMP(surf, strings.clone_to_cstring(out)) {
		fmt.eprintln("save:", sdl.GetError())
		os.exit(1)
	}
	fmt.println("wrote", out)
}
