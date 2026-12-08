/*
Gestures to commands, end to end: synthetic touches into game.State, orders
and selections out. Runs on the Mesh sandbox with a fake 852x393-point
landscape iPhone screen.

	odin test tests/commands
*/
package commands_test

import "core:math"
import "core:testing"

import game "../../src/game"

Vec2 :: [2]f32
FPS :: 60.0

setup :: proc() -> ^game.State {
	s := new(game.State, context.temp_allocator)
	st := game.DEFAULT_SETTINGS
	st.scenario = "sandbox"
	game.init(s, st)
	s.px_per_pt = 3
	s.screen = {2556, 1179}
	game.update(s, 0.2, 0.2) // a few ticks: the mesh is up
	return s
}

pts :: proc(s: ^game.State, world: Vec2) -> Vec2 {
	return (world - s.camera.center) * s.camera.zoom + game.screen_pts(s) / 2
}

@(thread_local) clock: f64 // per test thread; starts at 0

Path :: #type proc(i, n: int, u: f32, data: rawptr) -> Vec2

// n fingers follow `path` for `secs`, landing and lifting together.
gesture :: proc(s: ^game.State, n: int, secs: f64, path: Path, data: rawptr) {
	clock += 1
	for i in 0 ..< n do game.touch(s, {id = u64(i + 1), phase = .Down, pos = path(i, n, 0, data), time = clock})
	steps := max(int(secs * FPS), 1)
	for k in 1 ..= steps {
		clock += 1 / FPS
		u := f32(k) / f32(steps)
		for i in 0 ..< n do game.touch(s, {id = u64(i + 1), phase = .Move, pos = path(i, n, u, data), time = clock})
		game.update(s, 1 / FPS, clock)
	}
	for i in 0 ..< n do game.touch(s, {id = u64(i + 1), phase = .Up, pos = path(i, n, 1, data), time = clock})
	game.update(s, 1 / FPS, clock)
}

ring :: proc(i, n: int, c: Vec2, rad, a0: f32) -> Vec2 {
	if n == 1 do return c
	a := a0 + f32(i) / f32(n) * math.TAU
	return c + rad * Vec2{math.cos(a), math.sin(a)}
}

Still :: struct { at: Vec2 }
still :: proc(i, n: int, u: f32, data: rawptr) -> Vec2 {
	return ring(i, n, (^Still)(data).at, 30, 0.3)
}

tap :: proc(s: ^game.State, n: int, at: Vec2) {
	d := Still{at}
	gesture(s, n, 0.1, still, &d)
}

Loop :: struct { center: Vec2, radius: f32, degrees: f32 }
loop :: proc(i, n: int, u: f32, data: rawptr) -> Vec2 {
	l := (^Loop)(data)
	a := math.to_radians(l.degrees) * u - math.PI / 2
	return ring(i, n, l.center + l.radius * Vec2{math.cos(a), math.sin(a)}, 30, 0.3)
}

encircle :: proc(s: ^game.State, n: int, center: Vec2, radius: f32, clockwise: bool) {
	d := Loop{center, radius, clockwise ? 370 : -370}
	gesture(s, n, 0.8, loop, &d)
}

Turn :: struct { at: Vec2, degrees: f32 }
turn :: proc(i, n: int, u: f32, data: rawptr) -> Vec2 {
	t := (^Turn)(data)
	return ring(i, n, t.at, 40, 0.3 + math.to_radians(t.degrees) * u)
}

Scale :: struct { at: Vec2, factor: f32 }
scale :: proc(i, n: int, u: f32, data: rawptr) -> Vec2 {
	p := (^Scale)(data)
	return ring(i, n, p.at, 40 * (1 + (p.factor - 1) * u), 0.3)
}

first_of :: proc(s: ^game.State, kind: game.Kind, team: game.Team) -> game.Unit_Id {
	for &u, i in s.units do if u.alive && u.kind == kind && u.team == team && !u.feral do return game.Unit_Id(i)
	return game.NO_UNIT
}

selected_count :: proc(s: ^game.State) -> int {
	n := 0
	for &u in s.units do if u.alive && u.selected do n += 1
	return n
}

@(test)
tap_selects_then_moves :: proc(t: ^testing.T) {
	s := setup()
	w := first_of(s, .Wasp, .Player)
	tap(s, 1, pts(s, s.units[w].pos))
	testing.expect(t, s.units[w].selected && selected_count(s) == 1, "tap selects one drone")
	target := Vec2{40, 60}
	tap(s, 1, pts(s, target))
	testing.expect_value(t, s.units[w].order, game.Order.Move)
	testing.expectf(t, abs(s.units[w].goal.x - 40) < 0.1 && abs(s.units[w].goal.y - 60) < 0.1, "goal %v", s.units[w].goal)
}

@(test)
tap_on_enemy_attacks :: proc(t: ^testing.T) {
	s := setup()
	w := first_of(s, .Wasp, .Player)
	e := first_of(s, .Tower, .Enemy)
	s.camera.center = {80, 45}
	s.camera.zoom = 5
	tap(s, 1, pts(s, s.units[w].pos))
	tap(s, 1, pts(s, s.units[e].pos))
	testing.expect_value(t, s.units[w].order, game.Order.Attack)
	testing.expect_value(t, s.units[w].target, e)
}

@(test)
lasso_selects_own_drones_only :: proc(t: ^testing.T) {
	s := setup()
	// The three Bumblers sit around (27, 53).
	encircle(s, 1, pts(s, {26, 53}), 70, true)
	n := 0
	for &u in s.units do if u.selected {
		n += 1
		testing.expect_value(t, u.kind, game.Kind.Bumbler)
	}
	testing.expect_value(t, n, 3)
}

@(test)
lasso_around_enemies_only_attacks :: proc(t: ^testing.T) {
	s := setup()
	w := first_of(s, .Wasp, .Player)
	s.camera.center = {80, 45}
	s.camera.zoom = 5
	tap(s, 1, pts(s, s.units[w].pos))
	e := first_of(s, .Relay, .Enemy)
	encircle(s, 1, pts(s, s.units[e].pos), 40, true)
	testing.expect_value(t, s.units[w].order, game.Order.Attack)
	testing.expect_value(t, s.units[w].target, e)
}

@(test)
reverse_lasso_deselects :: proc(t: ^testing.T) {
	s := setup()
	tap(s, 2, {426, 196}) // select everything on screen
	before := selected_count(s)
	encircle(s, 1, pts(s, {26, 53}), 70, false) // around the Bumblers
	testing.expect_value(t, selected_count(s), before - 3)
}

@(test)
groups_save_and_badge_tap :: proc(t: ^testing.T) {
	s := setup()
	encircle(s, 1, pts(s, {26, 53}), 70, true) // the Bumblers
	encircle(s, 2, {426, 196}, 80, true)       // save as group 1
	for &u in s.units do if u.selected do testing.expect_value(t, u.group, 1)
	tap(s, 2, {426, 196})                      // select everything
	testing.expect(t, selected_count(s) > 3, "all selected")
	p, ok := game.badge_pos(s, 1)
	testing.expect(t, ok, "group 1 has a badge")
	tap(s, 1, p)
	testing.expect_value(t, selected_count(s), 3)
}

@(test)
two_finger_counter_loop_cancels_orders :: proc(t: ^testing.T) {
	s := setup()
	w := first_of(s, .Wasp, .Player)
	tap(s, 1, pts(s, s.units[w].pos))
	tap(s, 1, pts(s, {30, 70}))
	testing.expect_value(t, s.units[w].order, game.Order.Move)
	encircle(s, 2, {426, 196}, 80, false)
	testing.expect_value(t, s.units[w].order, game.Order.None)
}

@(test)
three_finger_rotate_toggles_stance :: proc(t: ^testing.T) {
	s := setup()
	w := first_of(s, .Wasp, .Player)
	tap(s, 1, pts(s, s.units[w].pos))
	d := Turn{{700, 100}, 60} // open ground, not a Factory
	gesture(s, 3, 0.4, turn, &d)
	testing.expect_value(t, s.units[w].stance, game.Stance.Hold_Fire)
	gesture(s, 3, 0.4, turn, &d)
	testing.expect_value(t, s.units[w].stance, game.Stance.Fire_At_Will)
}

@(test)
four_finger_tap_pauses :: proc(t: ^testing.T) {
	s := setup()
	tap(s, 4, {426, 196})
	testing.expect(t, s.paused, "paused")
	tick := s.tick
	game.update(s, 0.5, clock + 0.5)
	testing.expect_value(t, s.tick, tick)
	tap(s, 4, {426, 196})
	testing.expect(t, !s.paused, "unpaused")
}

@(test)
four_finger_pinch_shows_the_whole_map :: proc(t: ^testing.T) {
	s := setup()
	before := s.camera
	d := Scale{{426, 196}, 0.5}
	gesture(s, 4, 0.3, scale, &d)
	testing.expect(t, s.overview && s.camera.zoom < before.zoom, "zoomed out to the map")
	d = Scale{{426, 196}, 1.8}
	gesture(s, 4, 0.3, scale, &d)
	testing.expect(t, !s.overview && s.camera == before, "back where it was")
}

@(test)
two_finger_hold_area_selects :: proc(t: ^testing.T) {
	s := setup()
	c := pts(s, {26, 53})
	d := Still{c}
	// Two fingers 60 pt apart (radius 30): 3 u at zoom 10. Widen it.
	s.camera.zoom = 6
	c = pts(s, {26, 53})
	d = Still{c}
	gesture(s, 2, 0.6, still, &d)
	n := 0
	for &u in s.units do if u.selected do n += 1
	testing.expectf(t, n >= 2, "area select got %d", n)
}

// Three fingers held on a Factory, then twisted: the dial follows.
Hold_Turn :: struct { at: Vec2, degrees: f32 }
hold_turn :: proc(i, n: int, u: f32, data: rawptr) -> Vec2 {
	t := (^Hold_Turn)(data)
	k := max((u - 0.5) * 2, 0) // still for the first half, then turn
	return ring(i, n, t.at, 40, 0.3 + math.to_radians(t.degrees) * k)
}

@(test)
hold_then_twist_on_a_factory_turns_its_dial :: proc(t: ^testing.T) {
	s := setup()
	f := game.spawn(s, .Factory, .Player, s.camera.center + {2, 2})
	// A drone parked right beside it, as at a rally point.
	game.spawn(s, .Wasp, .Player, s.units[f].pos + {0, 1.5})
	testing.expect_value(t, s.units[f].dial, game.Kind.Wasp)
	d := Hold_Turn{pts(s, s.units[f].pos), 45}
	gesture(s, 3, 1.2, hold_turn, &d)
	testing.expect_value(t, s.units[f].dial, game.Kind.Relay)
	// A quick twist (no hold) still steps it too.
	q := Turn{pts(s, s.units[f].pos), -45}
	gesture(s, 3, 0.3, turn, &q)
	testing.expect_value(t, s.units[f].dial, game.Kind.Wasp)
}
