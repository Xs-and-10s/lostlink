/*
Renders a frame of the real game headless (SDL's offscreen video driver and
software renderer) and saves it as a BMP. For checking visuals on a machine
with no display, such as CI or a cloud session. (Pattern from Tiny Monopole.)

	odin run tools/shot -- <out.bmp> [<W>x<H>] [seconds] [touches]

touches is a list of x:y points in pixels held down at capture time, e.g.
"300:200,500:220". SAFE=top,bottom,left,right fakes a phone's safe-area
insets in pixels, which a headless window doesn't have.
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
	game.init(s, settings)

	DT :: 1.0 / 60.0
	for t := 0.0; t < secs; t += DT do game.update(s, DT)

	if len(os.args) > 4 {
		for p, i in strings.split(os.args[4], ",") {
			xy := strings.split(p, ":")
			x, _ := strconv.parse_f32(xy[0])
			y, _ := strconv.parse_f32(xy[1])
			game.touch(s, {id = u64(i + 1), phase = .Down, pos = {x * 0.8, y * 0.9}, time = secs})
			game.touch(s, {id = u64(i + 1), phase = .Move, pos = {x, y}, time = secs})
		}
	}

	game.draw(s, r)
	surf := sdl.RenderReadPixels(r, nil)
	if surf == nil || !sdl.SaveBMP(surf, strings.clone_to_cstring(out)) {
		fmt.eprintln("save:", sdl.GetError())
		os.exit(1)
	}
	fmt.println("wrote", out)
}
