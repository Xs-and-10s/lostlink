/*
The vertical slice's systems, headless: economy, production, construction,
combat, kamikaze, both win conditions, and a whole AI-vs-AI match.

	odin test tests/slice
*/
package slice_test

import "core:testing"

import game "../../src/game"

DT :: 1.0 / 30.0

// An empty map with one HQ per side, far apart, and no AI.
empty :: proc() -> ^game.State {
	s := new(game.State, context.temp_allocator)
	st := game.DEFAULT_SETTINGS
	st.scenario = "sandbox"
	game.init(s, st)
	for &u in s.units do u.alive = false
	s.hq = {.Player = game.NO_UNIT, .Enemy = game.NO_UNIT}
	s.ai_teams = {}
	s.map_size = {200, 100}
	game.spawn(s, .HQ, .Player, {20, 50})
	game.spawn(s, .HQ, .Enemy, {180, 50})
	game.mesh_tick(s)
	return s
}

clock: f64
run :: proc(s: ^game.State, seconds: f64) {
	for t := 0.0; t < seconds; t += DT {
		clock += DT
		game.update(s, DT, clock)
	}
}

@(test)
bumblers_turn_ruins_into_alloy :: proc(t: ^testing.T) {
	s := empty()
	yard := game.spawn(s, .Scrapyard, .Player, {26, 50})
	_ = yard
	ruin := game.add_feature(s, .Ruin, {32, 50}, 100)
	b := game.spawn(s, .Bumbler, .Player, {24, 52})
	game.mesh_tick(s)
	game.order_harvest(s, b, ruin)
	run(s, 60)
	testing.expectf(t, s.alloy[.Player] >= 60, "alloy %v after a minute", s.alloy[.Player])
	testing.expect(t, game.feature(s, ruin) == nil || game.feature(s, ruin).amount < 40, "the ruin runs down")
}

@(test)
no_scrapyard_no_income :: proc(t: ^testing.T) {
	s := empty()
	ruin := game.add_feature(s, .Ruin, {30, 50}, 100)
	b := game.spawn(s, .Bumbler, .Player, {24, 52})
	game.mesh_tick(s)
	game.order_harvest(s, b, ruin)
	run(s, 30)
	testing.expect_value(t, s.alloy[.Player], f32(0))
	testing.expect_value(t, s.units[b].carry, s.tuning.economy.carry) // full, waiting
}

@(test)
queue_cancel_refund_and_produce :: proc(t: ^testing.T) {
	s := empty()
	s.alloy[.Player] = 500
	fac := game.spawn(s, .Factory, .Player, {28, 50})
	game.mesh_tick(s)
	testing.expect(t, game.queue_drone(s, fac, .Wasp), "queue a Wasp")
	testing.expect(t, game.queue_drone(s, fac, .Relay), "queue a Relay")
	testing.expect_value(t, s.alloy[.Player], f32(500 - 150 - 75))
	testing.expect(t, game.cancel_last(s, fac), "cancel the Relay")
	testing.expect_value(t, s.alloy[.Player], f32(500 - 150))
	hq := s.hq[.Player]
	testing.expect(t, !game.queue_drone(s, hq, .Wasp), "the HQ makes Bumblers only")
	run(s, f64(s.tuning.wasp.build_time) + 0.5)
	testing.expect_value(t, game.count_units(s, .Player, .Wasp), 1)
}

@(test)
buildings_need_mesh_alloy_and_a_builder :: proc(t: ^testing.T) {
	s := empty()
	s.alloy[.Player] = 1000
	_, err := game.place_building(s, .Player, .Tower, {30, 50})
	testing.expect_value(t, err, game.Place_Error.No_Builder)
	b := game.spawn(s, .Bumbler, .Player, {24, 52})
	game.mesh_tick(s)
	_, err = game.place_building(s, .Player, .Tower, {90, 50})
	testing.expect_value(t, err, game.Place_Error.No_Signal)
	site, err2 := game.place_building(s, .Player, .Tower, {32, 50})
	testing.expect_value(t, err2, game.Place_Error.None)
	testing.expect_value(t, s.alloy[.Player], f32(900))
	testing.expect_value(t, s.units[b].order, game.Order.Build)
	run(s, f64(s.tuning.tower.build_time) + 5)
	testing.expectf(t, s.units[site].built >= 1, "built %v", s.units[site].built)
	s.alloy[.Player] = 10
	_, err = game.place_building(s, .Player, .Tower, {20, 40})
	testing.expect_value(t, err, game.Place_Error.No_Alloy)
}

@(test)
wasps_fight_and_leave_shrapnel :: proc(t: ^testing.T) {
	s := empty()
	game.spawn(s, .Tower, .Player, {33, 50})
	game.spawn(s, .Tower, .Enemy, {167, 50}) // keeps the enemy drone linked
	w := game.spawn(s, .Wasp, .Player, {30, 50})
	e := game.spawn(s, .Bumbler, .Enemy, {34, 50})
	game.mesh_tick(s)
	_ = w
	run(s, 10)
	testing.expect(t, game.unit(s, e) == nil, "the Wasp kills an enemy in range on its own (fire at will)")
	scrap := 0
	for &f in s.features do if f.alive && f.kind == .Scrap do scrap += 1
	testing.expect(t, scrap >= 1, "a wreck leaves scrap")
}

@(test)
hold_fire_holds :: proc(t: ^testing.T) {
	s := empty()
	w := game.spawn(s, .Wasp, .Player, {30, 50})
	e := game.spawn(s, .Bumbler, .Enemy, {33, 50})
	s.units[w].stance = .Hold_Fire
	game.mesh_tick(s)
	run(s, 5)
	testing.expect(t, game.unit(s, e) != nil, "no shots on hold fire")
}

@(test)
armed_bumbler_detonates_on_its_target :: proc(t: ^testing.T) {
	s := empty()
	s.alloy[.Player] = 100
	game.spawn(s, .Tower, .Player, {33, 50})
	b := game.spawn(s, .Bumbler, .Player, {30, 52})
	tower := game.spawn(s, .Tower, .Enemy, {40, 50})
	s.units[tower].hp = 50
	game.mesh_tick(s)
	testing.expect(t, game.arm(s, b), "arming starts")
	testing.expect_value(t, s.alloy[.Player], f32(100) - s.tuning.combat.arm_cost)
	game.order_kamikaze(s, b, tower)
	testing.expect(t, s.units[b].order != .Kamikaze, "can't dive before it's armed")
	run(s, f64(s.tuning.combat.arm_time) + 0.2)
	testing.expect(t, s.units[b].armed, "armed after arm_time")
	game.order_kamikaze(s, b, tower)
	run(s, 6)
	testing.expect(t, game.unit(s, b) == nil, "the Bumbler is spent")
	testing.expect(t, game.unit(s, tower) == nil, "and the tower is gone")
}

@(test)
destroying_the_hq_wins_and_their_army_goes_feral :: proc(t: ^testing.T) {
	s := empty()
	e := game.spawn(s, .Wasp, .Enemy, {175, 50})
	game.mesh_tick(s)
	game.kill(s, s.hq[.Enemy])
	run(s, 0.5)
	testing.expect_value(t, s.outcome, game.Outcome.Destroyed)
	testing.expect_value(t, s.winner, game.Team.Player)
	testing.expect(t, s.units[e].feral, "their drones lost link")
}

@(test)
holding_the_hq_zone_hacks_it :: proc(t: ^testing.T) {
	s := empty()
	// A tower chain right up to the enemy HQ, then a linked Wasp in its zone.
	for x := f32(33); x < 175; x += 13 do game.spawn(s, .Tower, .Player, {x, 50})
	enemy_hq := s.hq[.Enemy]
	w := game.spawn(s, .Wasp, .Player, {176, 50})
	s.units[w].stance = .Hold_Fire
	game.mesh_tick(s)
	testing.expect(t, !s.units[w].feral, "linked in the zone")
	run(s, f64(s.tuning.hack.time) - 2)
	testing.expect_value(t, s.outcome, game.Outcome.Playing)
	run(s, 3)
	testing.expect_value(t, s.outcome, game.Outcome.Hacked)
	testing.expect_value(t, s.units[enemy_hq].team, game.Team.Player)
}

@(test)
a_defender_contests_the_hack :: proc(t: ^testing.T) {
	s := empty()
	for x := f32(33); x < 175; x += 13 do game.spawn(s, .Tower, .Player, {x, 50})
	w := game.spawn(s, .Wasp, .Player, {176, 50})
	d := game.spawn(s, .Relay, .Enemy, {178, 54})
	s.units[w].stance = .Hold_Fire
	game.mesh_tick(s)
	_ = d
	run(s, f64(s.tuning.hack.time) + 5)
	testing.expect_value(t, s.outcome, game.Outcome.Playing)
	testing.expect_value(t, s.hack[.Player], f32(0))
}

@(test)
an_ai_vs_ai_match_ends :: proc(t: ^testing.T) {
	s := new(game.State, context.temp_allocator)
	game.init(s)
	s.ai_teams = {.Player, .Enemy}
	for i := 0; i < 30 * 60 * 30 && s.outcome == .Playing; i += 1 {
		game.update(s, DT, f64(i) * DT)
	}
	testing.expectf(t, s.outcome != .Playing, "no result in 30 minutes")
}

// Mark's playtest: tapping a ruin with Bumblers already next to it must
// order a harvest, not reselect the nearby drone, and say when there's no
// Scrapyard to take the scrap.
@(test)
tapping_a_ruin_with_drones_beside_it_harvests :: proc(t: ^testing.T) {
	s := empty()
	ruin := game.add_feature(s, .Ruin, {30, 50}, 400)
	a := game.spawn(s, .Bumbler, .Player, {24, 50})
	b := game.spawn(s, .Bumbler, .Player, {31.5, 52.2}) // hovering at the ruin's edge
	game.mesh_tick(s)
	s.units[a].selected = true
	s.units[b].selected = true
	f := game.feature(s, ruin)
	// Tap on the ruin's body, between its centre and the hovering drone.
	tap := f.pos + {0.6, 0.8}
	game.tap_command(s, game.world_to_pts(s, tap))
	testing.expect_value(t, s.units[a].order, game.Order.Harvest)
	testing.expect_value(t, s.units[b].order, game.Order.Harvest)
	testing.expect(t, s.notice != nil && string(s.notice) == "no Scrapyard yet: they'll fill up and wait", "explains the missing Scrapyard")
}

// The menu: MATCH starts a match against the AI; pause → MENU goes back.
@(test)
menu_starts_a_match_and_pause_returns_to_it :: proc(t: ^testing.T) {
	s := new(game.State, context.temp_allocator)
	st := game.DEFAULT_SETTINGS
	st.scenario = "menu"
	game.init(s, st)
	s.screen, s.px_per_pt = {852, 393}, 1
	testing.expect_value(t, s.mode, game.Mode.Menu)
	testing.expect_value(t, s.ai_teams, bit_set[game.Team]{.Player, .Enemy})
	r := game.button_rect(s, .Match)
	testing.expect_value(t, game.button_at(s, r.xy + r.zw / 2), game.Button.Match)
	game.press(s, .Match)
	testing.expect_value(t, s.mode, game.Mode.Match)
	testing.expect_value(t, s.ai_teams, bit_set[game.Team]{.Enemy})
	testing.expect_value(t, s.screen, [2]f32{852, 393}) // kept across the restart
	s.paused = true
	m := game.button_rect(s, .Menu)
	testing.expect_value(t, game.button_at(s, m.xy + m.zw / 2), game.Button.Menu)
	game.press(s, .Menu)
	testing.expect_value(t, s.mode, game.Mode.Menu)
	testing.expect(t, !s.paused, "the menu isn't paused")
}
