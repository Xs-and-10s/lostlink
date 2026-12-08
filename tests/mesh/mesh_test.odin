/*
The Mesh, headless: signal values along chains, feral drones, coming home.

	odin test tests/mesh
*/
package mesh_test

import "core:math"
import "core:testing"

import game "../../src/game"

empty :: proc() -> ^game.State {
	s := new(game.State, context.temp_allocator)
	game.init(s)
	for &u in s.units do u.alive = false
	s.hq = {.Player = game.NO_UNIT, .Enemy = game.NO_UNIT}
	return s
}

near :: proc(a, b: f32) -> bool { return math.abs(a - b) < 1e-4 }

@(test)
plain_drone_chain_matches_the_design :: proc(t: ^testing.T) {
	s := empty()
	game.spawn(s, .HQ, .Player, {10, 10})
	a := game.spawn(s, .Wasp, .Player, {28, 10}) // 18 u: inside the HQ's 20
	b := game.spawn(s, .Wasp, .Player, {33, 10}) // 5 u: inside a drone's 6
	c := game.spawn(s, .Wasp, .Player, {38, 10})
	game.mesh_tick(s)
	testing.expectf(t, near(s.units[a].signal, 0.6), "a %v", s.units[a].signal)
	testing.expectf(t, near(s.units[b].signal, 0.36), "b %v", s.units[b].signal)
	testing.expectf(t, near(s.units[c].signal, 0.216), "c %v", s.units[c].signal)
	testing.expect(t, !s.units[b].feral, "36% is linked")
	testing.expect(t, s.units[c].feral, "21.6% is feral")
	testing.expect_value(t, s.units[c].source, b)
}

@(test)
strongest_path_wins :: proc(t: ^testing.T) {
	s := empty()
	game.spawn(s, .HQ, .Player, {10, 10})
	tower := game.spawn(s, .Tower, .Player, {28, 10})  // 0.8
	weak := game.spawn(s, .Wasp, .Player, {29, 14})   // from HQ 0.6, from tower 0.48: HQ
	d := game.spawn(s, .Wasp, .Player, {33, 10})      // from tower 0.48, from weak 0.36: tower
	game.mesh_tick(s)
	testing.expect_value(t, s.units[weak].source, s.hq[.Player])
	testing.expect_value(t, s.units[d].source, tower)
	// The tower is linked, so it re-broadcasts at its boost (0.9): 0.54.
	testing.expectf(t, near(s.units[d].signal, 0.9 * 0.6), "via the tower: %v", s.units[d].signal)
}

@(test)
teams_never_share_a_mesh :: proc(t: ^testing.T) {
	s := empty()
	game.spawn(s, .HQ, .Player, {10, 10})
	e := game.spawn(s, .Wasp, .Enemy, {14, 10})
	game.mesh_tick(s)
	testing.expect_value(t, s.units[e].signal, f32(0))
	testing.expect(t, s.units[e].feral, "an enemy drone with no enemy HQ is feral")
}

@(test)
destroying_the_hq_makes_everything_feral :: proc(t: ^testing.T) {
	s := empty()
	game.spawn(s, .HQ, .Player, {10, 10})
	tower := game.spawn(s, .Tower, .Player, {25, 10})
	w := game.spawn(s, .Wasp, .Player, {30, 10})
	game.mesh_tick(s)
	testing.expect(t, !s.units[w].feral, "linked at first")
	game.kill(s, s.hq[.Player])
	game.mesh_tick(s)
	testing.expect(t, s.units[w].feral, "no HQ, no mesh")
	testing.expect_value(t, s.units[tower].signal, f32(0))
}

@(test)
a_feral_drone_flies_home_and_relinks :: proc(t: ^testing.T) {
	s := empty()
	game.spawn(s, .HQ, .Player, {10, 10})
	w := game.spawn(s, .Wasp, .Player, {60, 10})
	game.mesh_tick(s)
	testing.expect(t, s.units[w].feral, "starts out of range")
	for i in 0 ..< 30 * 20 {
		game.update(s, 1.0 / 30, f64(i) / 30)
		if !s.units[w].feral do break
	}
	testing.expect(t, !s.units[w].feral, "back in signal within 20 s")
	testing.expect(t, s.units[w].pos.x < 31, "it flew toward the HQ")
}

@(test)
moving_a_relay_away_cuts_the_drones_behind_it :: proc(t: ^testing.T) {
	s := empty()
	game.spawn(s, .HQ, .Player, {10, 10})
	relay := game.spawn(s, .Relay, .Player, {28, 10})
	w := game.spawn(s, .Wasp, .Player, {38, 10}) // only the relay reaches it
	game.mesh_tick(s)
	testing.expect(t, !s.units[w].feral, "linked through the relay")
	s.units[relay].pos = {28, 40}
	game.mesh_tick(s)
	testing.expect(t, s.units[w].feral, "relay gone: lost link")
}

@(test)
orders_are_ignored_while_feral :: proc(t: ^testing.T) {
	s := empty()
	game.spawn(s, .HQ, .Player, {10, 10})
	w := game.spawn(s, .Wasp, .Player, {60, 10})
	game.mesh_tick(s)
	s.units[w].selected = true
	game.order_move(s, {80, 80}, .Move)
	testing.expect_value(t, s.units[w].order, game.Order.None)
}

@(test)
a_tower_chain_crosses_the_map :: proc(t: ^testing.T) {
	s := empty()
	game.spawn(s, .HQ, .Player, {10, 10})
	last: game.Unit_Id
	for i in 0 ..< 6 do last = game.spawn(s, .Tower, .Player, {28 + f32(i) * 13, 10})
	w := game.spawn(s, .Wasp, .Player, {28 + 5 * 13 + 10, 10})
	game.mesh_tick(s)
	testing.expectf(t, near(s.units[last].signal, 0.9 * 0.8), "6th tower %v", s.units[last].signal)
	testing.expect(t, !s.units[w].feral, "a drone off the 6th tower is linked")
}

@(test)
an_unlinked_tower_does_not_boost :: proc(t: ^testing.T) {
	s := empty()
	game.spawn(s, .HQ, .Player, {10, 10})
	a := game.spawn(s, .Wasp, .Player, {28, 10}) // 0.6
	b := game.spawn(s, .Wasp, .Player, {33, 10}) // 0.36
	tw := game.spawn(s, .Tower, .Player, {38, 10}) // 0.288: under 30%, no boost
	c := game.spawn(s, .Wasp, .Player, {50, 10})
	game.mesh_tick(s)
	_, _ = a, b
	testing.expect(t, s.units[tw].signal < 0.3, "tower weakly linked")
	testing.expect(t, s.units[c].feral, "so it can't rescue what's behind it")
}
