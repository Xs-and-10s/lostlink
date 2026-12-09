/*
The vertical slice's systems, headless: economy, production, construction,
combat, kamikaze, both win conditions, and a whole AI-vs-AI match.

	odin test tests/slice
*/
package slice_test

import "core:math/linalg"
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

// Always armed (the default): born armed, still harvest and build, dive
// with no arming step.
@(test)
always_armed_bumblers_work_and_sting :: proc(t: ^testing.T) {
	s := empty()
	yard := game.spawn(s, .Scrapyard, .Player, {26, 50})
	_ = yard
	ruin := game.add_feature(s, .Ruin, {32, 50}, 100)
	b := game.spawn(s, .Bumbler, .Player, {24, 52})
	testing.expect(t, s.units[b].armed, "born armed")
	game.mesh_tick(s)
	game.order_harvest(s, b, ruin)
	run(s, 20)
	testing.expectf(t, s.alloy[.Player] > 0, "still harvests: alloy %v", s.alloy[.Player])
	before := s.alloy[.Player]
	tower := game.spawn(s, .Tower, .Enemy, {38, 50})
	s.units[tower].hp = 50
	game.order_kamikaze(s, b, tower)
	run(s, 6)
	testing.expect(t, game.unit(s, b) == nil && game.unit(s, tower) == nil, "one sting, both gone")
	testing.expect(t, s.alloy[.Player] >= before, "no arming cost")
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
	s.tuning.combat.always_armed = false // the arming rules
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

// Four attackers hack in about 15 s; five against one defender hack at the
// four-drone speed.
@(test)
more_drones_hack_faster_by_their_surplus :: proc(t: ^testing.T) {
	for defenders in 0 ..= 1 {
		s := empty()
		for x := f32(33); x < 175; x += 13 do game.spawn(s, .Tower, .Player, {x, 50})
		for i in 0 ..< 4 + defenders {
			w := game.spawn(s, .Wasp, .Player, {175 + f32(i % 3), 49 + f32(i / 3) * 2})
			s.units[w].stance = .Hold_Fire
		}
		if defenders > 0 do game.spawn(s, .Relay, .Enemy, {178, 54})
		game.mesh_tick(s)
		run(s, 14)
		testing.expectf(t, s.outcome == .Playing, "%d defender(s): not before 15 s", defenders)
		run(s, 2)
		testing.expectf(t, s.outcome == .Hacked, "%d defender(s): hacked by 16 s (progress %v)", defenders, s.hack[.Player])
	}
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

tutorial :: proc() -> ^game.State {
	s := new(game.State, context.temp_allocator)
	st := game.DEFAULT_SETTINGS
	st.scenario = "tutorial"
	game.init(s, st)
	s.screen, s.px_per_pt = {852, 393}, 1
	return s
}

step_of :: proc(s: ^game.State) -> cstring {
	if game.tutorial_done(s) do return "done"
	return game.TUTORIAL_STEPS[s.tut.step].text[0]
}

// No enemy HQ until the last lesson, and that doesn't win the game for you.
@(test)
tutorial_starts_quiet_and_skips_to_the_end :: proc(t: ^testing.T) {
	s := tutorial()
	run(s, 5)
	testing.expect_value(t, s.outcome, game.Outcome.Playing)
	testing.expect_value(t, s.tut.step, 0)
	n := len(game.TUTORIAL_STEPS)
	for s.tut.step < n - 1 {
		game.press(s, .Skip)
		run(s, 0.1)
	}
	testing.expect_value(t, s.tut.step, n - 1)
	testing.expect(t, s.hq[.Enemy] != game.NO_UNIT, "their HQ appears for the last lesson")
	testing.expect_value(t, s.outcome, game.Outcome.Playing)
	game.press(s, .Skip)
	testing.expect(t, game.tutorial_done(s), "done after the last skip")
}

// Lessons 1-7 by the same calls the gestures make.
@(test)
tutorial_lessons_advance :: proc(t: ^testing.T) {
	s := tutorial()
	game.camera_pan(s, {200, 0})
	run(s, 1)
	game.camera_zoom(s, 1.6, {400, 200})
	run(s, 1)
	testing.expectf(t, s.tut.step == 2, "camera lessons: at %v", step_of(s))

	wasp := game.NO_UNIT
	for &u, i in s.units do if u.alive && u.kind == .Wasp do wasp = game.Unit_Id(i)
	game.select_only(s, wasp)
	run(s, 1)
	game.order_move(s, s.units[wasp].pos + {0, 8}, .Move)
	run(s, 4)
	testing.expectf(t, s.tut.step == 4, "select and move: at %v", step_of(s))

	for &u in s.units do u.selected = u.alive && u.kind == .Bumbler
	s.tut.lassos += 1 // lasso() itself is covered by tests/commands
	run(s, 1)
	s.tut.mesh_viewed = true
	run(s, 1)
	testing.expectf(t, s.tut.step == 6, "lasso and mesh view: at %v", step_of(s))

	// Fly the Wasp past the edge: it goes feral, then comes home.
	game.select_only(s, wasp)
	game.order_move(s, game.TUT_PAST_EDGE + {4, 0}, .Move)
	run(s, 60)
	testing.expectf(t, s.tut.step == 8, "feral and home again: at %v", step_of(s))

	// Scrapyard by the home ruin, built, then harvest 50.
	_, err := game.place_building(s, .Player, .Scrapyard, game.TUT_HOME_RUIN + {-4, -3})
	testing.expect_value(t, err, game.Place_Error.None)
	run(s, 30)
	testing.expectf(t, s.tut.step == 10, "scrapyard: at %v", step_of(s))
	ruin := game.nearest_scrap(s, game.TUT_HOME_RUIN, 1)
	for &u, i in s.units do if u.alive && u.kind == .Bumbler do game.order_harvest(s, game.Unit_Id(i), ruin)
	run(s, 60)
	testing.expectf(t, s.tut.step == 11, "income: at %v", step_of(s))

	// A Tower toward the far ruin makes it reachable.
	_, err = game.place_building(s, .Player, .Tower, {30, 28})
	testing.expect_value(t, err, game.Place_Error.None)
	run(s, 30)
	testing.expectf(t, s.tut.step == 12, "tower: at %v", step_of(s))
	far := game.nearest_scrap(s, game.TUT_FAR_RUIN, 1)
	for &u, i in s.units do if u.alive && u.kind == .Bumbler do game.order_harvest(s, game.Unit_Id(i), far)
	run(s, 30)
	testing.expectf(t, s.tut.step == 13, "far ruin: at %v", step_of(s))
}

// The patrol and the Relay target stay to be fought, rather than flying off.
@(test)
tutorial_enemies_stay :: proc(t: ^testing.T) {
	s := tutorial()
	for s.tut.step < 15 do game.press(s, .Skip)
	start: [2][2]f32
	for id, i in s.tut.patrol do start[i] = s.units[id].pos
	run(s, 10)
	for id, i in s.tut.patrol {
		u := game.unit(s, id)
		if u == nil do continue
		testing.expectf(t, linalg.distance(u.pos, start[i]) < 3, "patrol drone wandered from %v to %v", start[i], u.pos)
	}
	// Lost every Bumbler in the fight: lesson 9 gives you 3 again.
	for &u in s.units do if u.alive && u.team == .Player && u.kind == .Bumbler do u.alive = false
	game.press(s, .Skip) // always armed: straight to the dive (arming is skipped)
	testing.expect_value(t, game.count_units(s, .Player, .Bumbler), 3)
	r := game.unit(s, s.tut.target)
	testing.expect(t, r != nil, "the Relay target exists")
	rs := r.pos
	run(s, 10)
	if r = game.unit(s, s.tut.target); r != nil do testing.expectf(t, linalg.distance(r.pos, rs) < 3, "the Relay flew off to %v", r.pos)
}

// Wasps stop at range to shoot, and no drone flies over a building.
@(test)
wasps_stand_off_and_drones_go_around_buildings :: proc(t: ^testing.T) {
	s := empty()
	w := game.spawn(s, .Wasp, .Player, {24, 50})
	foe := game.spawn(s, .Tower, .Enemy, {38, 50}) // stays put
	s.units[foe].hp = 1e6
	s.units[w].hp = 1e6
	game.mesh_tick(s)
	s.units[w].order = .Attack
	s.units[w].target = foe
	run(s, 8)
	d := linalg.distance(s.units[w].pos, s.units[foe].pos)
	testing.expectf(t, d > 3 && d <= s.tuning.wasp.weapon_range, "wasp at %v u from its target", d)

	// Through the HQ and out the other side: it goes around.
	b := game.spawn(s, .Bumbler, .Player, {10, 50})
	game.mesh_tick(s)
	s.units[b].order = .Move
	s.units[b].goal = {30, 50}
	closest: f32 = 1e9
	for _ in 0 ..< 300 {
		run(s, 1.0 / 30)
		closest = min(closest, linalg.distance(s.units[b].pos, s.units[s.hq[.Player]].pos))
	}
	testing.expectf(t, closest >= s.tuning.hq.size, "came within %v u of the HQ's middle", closest)
}

// The last lesson can be won: two Towers east, then hold their HQ's ring.
@(test)
tutorial_hack_is_reachable :: proc(t: ^testing.T) {
	s := tutorial()
	for s.tut.step < len(game.TUTORIAL_STEPS) - 1 do game.press(s, .Skip)
	_, e1 := game.place_building(s, .Player, .Tower, {30, 33})
	testing.expect_value(t, e1, game.Place_Error.None)
	run(s, 25)
	_, e2 := game.place_building(s, .Player, .Tower, {43, 35})
	testing.expect_value(t, e2, game.Place_Error.None)
	run(s, 35)
	game.spawn(s, .Wasp, .Player, {20, 35})
	game.spawn(s, .Wasp, .Player, {20, 37})
	for &u in s.units do u.selected = u.alive && u.team == .Player && u.kind == .Wasp
	game.order_move(s, game.TUT_ENEMY_HQ + {-5, 0}, .Move)
	run(s, 50)
	testing.expectf(t, game.tutorial_done(s), "hack lesson: at %v, hack %v", step_of(s), s.hack[.Player])
}

// Sound cues: named by the game, silent behind the menu.
@(test)
sound_cues_fire :: proc(t: ^testing.T) {
	s := empty()
	s.alloy[.Player] = 500
	_, err := game.place_building(s, .Player, .Tower, {28, 50}, {game.spawn(s, .Bumbler, .Player, {26, 50})})
	testing.expect_value(t, err, game.Place_Error.None)
	heard: bit_set[game.Sfx]
	for _ in 0 ..< 30 * 20 {
		run(s, 1.0 / 30)
		heard += game.take_sounds(s)
	}
	testing.expectf(t, heard >= {.Built}, "heard %v", heard)
	s.mode = .Menu
	game.sound(s, .Shot)
	testing.expect_value(t, game.take_sounds(s), bit_set[game.Sfx]{})
}

// Mark's playtest: builders pulled off a half-built site can be sent back
// by tapping the site with them selected.
@(test)
tapping_a_site_with_bumblers_resumes_building :: proc(t: ^testing.T) {
	s := tutorial()
	b := game.NO_UNIT
	for &u, i in s.units do if u.alive && u.kind == .Bumbler do b = game.Unit_Id(i)
	site, err := game.place_building(s, .Player, .Tower, {28, 35}, {b})
	testing.expect_value(t, err, game.Place_Error.None)
	run(s, 4)
	game.select_only(s, b)
	game.order_move(s, {15, 50}, .Move) // pulled away mid-build
	run(s, 6)
	left := s.units[site].built
	testing.expect(t, left < 1, "unfinished")
	game.tap_command(s, game.world_to_pts(s, s.units[site].pos))
	testing.expect_value(t, s.units[b].order, game.Order.Build)
	run(s, 20)
	testing.expect_value(t, s.units[site].built, f32(1))
}

// A drone's signal doesn't count for placing buildings: a Tower placed off
// a drone went dead when the drone left, and nearby drones went feral.
@(test)
buildings_need_signal_from_buildings :: proc(t: ^testing.T) {
	s := empty()
	s.alloy[.Player] = 500
	b := game.spawn(s, .Bumbler, .Player, {38, 50}) // 18 u out: linked by the HQ
	game.mesh_tick(s)
	testing.expect(t, !s.units[b].feral, "the drone is linked")
	// 6 u beyond it: inside the drone's reach, outside the HQ's.
	testing.expect_value(t, game.can_place(s, .Player, .Tower, {43, 50}), game.Place_Error.No_Signal)
	testing.expect_value(t, game.can_place(s, .Player, .Tower, {36, 50}), game.Place_Error.None)
}

// A match starts with a finished Scrapyard per side, in the mesh, clear of
// the ruins; the tutorial starts without one (lesson 5 builds it).
@(test)
matches_start_with_a_scrapyard :: proc(t: ^testing.T) {
	s := new(game.State, context.temp_allocator)
	game.init(s)
	for team in game.Team {
		yard := game.nearest_own(s, team, .Scrapyard, s.units[s.hq[team]].pos)
		testing.expectf(t, yard != game.NO_UNIT, "%v has a Scrapyard", team)
		if yard == game.NO_UNIT do continue
		testing.expect(t, s.units[yard].signal >= s.tuning.mesh.feral_threshold, "linked")
		for &f in s.features do if f.alive && f.kind == .Ruin {
			testing.expect(t, linalg.distance(f.pos, s.units[yard].pos) > f.size + s.tuning.scrapyard.size, "clear of ruins")
		}
	}
	testing.expect_value(t, game.count_units(tutorial(), .Player, .Scrapyard, built_only = false), 0)
}

// Every tutorial step that asks for a gesture has a ghost hand, and the
// table lines up with the steps (only the two "watch" steps have none).
@(test)
every_gesture_step_has_a_ghost :: proc(t: ^testing.T) {
	none := 0
	for g in game.TUTORIAL_GHOSTS do if g.motion == .None do none += 1
	testing.expect_value(t, none, 2)
	testing.expect_value(t, game.TUTORIAL_GHOSTS[len(game.TUTORIAL_GHOSTS) - 1].motion, game.Ghost_Motion.Tap)
	testing.expect_value(t, game.TUTORIAL_GHOSTS[8].motion, game.Ghost_Motion.Hold_Twist) // place a Scrapyard
}

// More builders build faster, with diminishing returns: a Tower (8 s) takes
// ~8 s with one Bumbler and ~4 s with four.
@(test)
more_bumblers_build_faster_with_diminishing_returns :: proc(t: ^testing.T) {
	for crew in ([2]int{1, 4}) {
		s := empty()
		s.alloy[.Player] = 500
		list: [dynamic]game.Unit_Id
		defer delete(list)
		for i in 0 ..< crew do append(&list, game.spawn(s, .Bumbler, .Player, {28, 48 + f32(i)}))
		game.mesh_tick(s)
		site, err := game.place_building(s, .Player, .Tower, {30, 50}, list[:])
		testing.expect_value(t, err, game.Place_Error.None)
		// They start beside it, so building starts at once.
		want := f64(s.tuning.tower.build_time) / f64(game.build_speedup(s, crew))
		run(s, want - 0.6)
		testing.expectf(t, s.units[site].built < 1, "crew %d: not done before %.1f s", crew, want)
		run(s, 1.2)
		testing.expectf(t, s.units[site].built >= 1, "crew %d: done by %.1f s (at %v)", crew, want, s.units[site].built)
	}
	s := empty()
	testing.expect_value(t, game.build_speedup(s, 4), f32(2))
	testing.expect_value(t, game.build_speedup(s, 9), f32(2.5))
}

// Three Bumblers at a 50 hp target: one sting does it, the other two hover
// clear of the blast and stay armed.
@(test)
strike_sends_one_sting_at_a_time :: proc(t: ^testing.T) {
	s := empty()
	game.spawn(s, .Tower, .Player, {28, 58})
	bs := [3]game.Unit_Id{
		game.spawn(s, .Bumbler, .Player, {30, 52}),
		game.spawn(s, .Bumbler, .Player, {29, 50}),
		game.spawn(s, .Bumbler, .Player, {30, 48}),
	}
	relay := game.spawn(s, .Scrapyard, .Enemy, {40, 50}) // holds still, no gun
	s.units[relay].hp = 50
	game.mesh_tick(s)
	game.order_strike(s, bs[:], relay)
	dives := 0
	for b in bs do if s.units[b].order == .Kamikaze do dives += 1
	testing.expect_value(t, dives, 1)
	run(s, 8)
	testing.expect(t, game.unit(s, relay) == nil, "the target is gone")
	testing.expect_value(t, game.count_units(s, .Player, .Bumbler), 2)
	for b in bs {
		if u := game.unit(s, b); u != nil {
			testing.expect(t, u.armed, "survivors keep their sting")
			testing.expect_value(t, u.order, game.Order.None)
		}
	}
}

// A tougher target: the next one dives when the last went off, until it dies.
@(test)
strike_keeps_diving_until_the_target_dies :: proc(t: ^testing.T) {
	s := empty()
	game.spawn(s, .Tower, .Player, {28, 58})
	bs: [5]game.Unit_Id
	for &b, i in bs do b = game.spawn(s, .Bumbler, .Player, {28, 46 + 2 * f32(i)})
	tower := game.spawn(s, .Factory, .Enemy, {40, 50})
	s.units[tower].hp = 150 // three stings' worth
	game.mesh_tick(s)
	game.order_strike(s, bs[:], tower)
	run(s, 20)
	testing.expect(t, game.unit(s, tower) == nil, "the Tower is gone")
	left := game.count_units(s, .Player, .Bumbler)
	testing.expectf(t, left == 2, "three stings, no more: %v of 5 left", left)
}

// Tutorial lesson 9: all three selected and looped round the Relay.
@(test)
tutorial_dive_with_all_three :: proc(t: ^testing.T) {
	s := tutorial()
	for s.tut.step < 17 do game.press(s, .Skip)
	r := game.unit(s, s.tut.target)
	testing.expect(t, r != nil, "the Relay target exists")
	strikers: [dynamic]game.Unit_Id
	strikers.allocator = context.temp_allocator
	for &u, i in s.units do if u.alive && u.team == .Player && u.kind == .Bumbler && u.armed do append(&strikers, game.Unit_Id(i))
	testing.expect_value(t, len(strikers), 3)
	game.order_strike(s, strikers[:], s.tut.target)
	run(s, 15)
	testing.expectf(t, s.tut.step > 17, "the dive lesson: at %v", step_of(s))
	testing.expect_value(t, game.count_units(s, .Player, .Bumbler), 2)
}

// Escorts wait out of reach of the target's guns (and Towers covering it),
// so a Tower can't pick them off while they wait.
@(test)
escorts_wait_out_of_gun_range :: proc(t: ^testing.T) {
	s := empty()
	game.spawn(s, .Tower, .Player, {20, 58})
	bs := [3]game.Unit_Id{
		game.spawn(s, .Bumbler, .Player, {26, 52}),
		game.spawn(s, .Bumbler, .Player, {25, 50}),
		game.spawn(s, .Bumbler, .Player, {26, 48}),
	}
	tower := game.spawn(s, .Tower, .Enemy, {40, 50})
	s.units[tower].hp = 1e6 // survives every sting
	cover := game.spawn(s, .Tower, .Enemy, {44, 56}) // covers it
	s.units[cover].hp = 1e6
	game.mesh_tick(s)
	game.order_strike(s, bs[:], tower)
	run(s, 2.5)
	reach := s.tuning.tower.weapon_range
	waiting := 0
	for b in bs {
		u := game.unit(s, b)
		if u == nil || u.order != .Escort do continue
		waiting += 1
		testing.expectf(t, linalg.distance(u.goal, s.units[tower].pos) > reach, "waits in the Tower's reach at %v", u.goal)
		testing.expectf(t, linalg.distance(u.goal, s.units[cover].pos) > reach, "waits in the cover's reach at %v", u.goal)
		testing.expectf(t, u.hp == s.tuning.bumbler.hp, "shot while waiting: hp %v", u.hp)
	}
	testing.expect_value(t, waiting, 2)
}

// With no gun near, Escorts wait just clear of the blast.
@(test)
escorts_wait_close_with_no_guns :: proc(t: ^testing.T) {
	s := empty()
	game.spawn(s, .Tower, .Player, {28, 58})
	bs := [2]game.Unit_Id{game.spawn(s, .Bumbler, .Player, {30, 52}), game.spawn(s, .Bumbler, .Player, {30, 48})}
	yard := game.spawn(s, .Scrapyard, .Enemy, {40, 50})
	s.units[yard].hp = 1e6
	game.mesh_tick(s)
	game.order_strike(s, bs[:], yard)
	run(s, 0.5)
	for b in bs do if u := game.unit(s, b); u != nil && u.order == .Escort {
		d := linalg.distance(u.goal, s.units[yard].pos)
		testing.expectf(t, d < game.escort_distance(s, .Scrapyard) + 0.1, "waits close: %v", d)
	}
}

// Lesson 1 through real touches: a modest pan, then a modest zoom. Touch
// times come from the game's own clock (the shared `clock` races between tests).
drag2 :: proc(s: ^game.State, a0, b0, a1, b1: [2]f32) {
	game.touch(s, {id = 1, phase = .Down, pos = a0, time = s.frame_time})
	game.touch(s, {id = 2, phase = .Down, pos = b0, time = s.frame_time + 0.01})
	for i in 1 ..= 24 {
		u := f32(i) / 24
		game.update(s, DT, s.frame_time + DT)
		game.touch(s, {id = 1, phase = .Move, pos = linalg.lerp(a0, a1, u), time = s.frame_time})
		game.touch(s, {id = 2, phase = .Move, pos = linalg.lerp(b0, b1, u), time = s.frame_time})
	}
	game.touch(s, {id = 1, phase = .Up, pos = a1, time = s.frame_time})
	game.touch(s, {id = 2, phase = .Up, pos = b1, time = s.frame_time + 0.01})
	for _ in 0 ..< 6 do game.update(s, DT, s.frame_time + DT)
}

@(test)
tutorial_camera_lesson_takes_a_modest_pan_and_zoom :: proc(t: ^testing.T) {
	s := tutorial()
	for _ in 0 ..< 20 do game.update(s, DT, s.frame_time + DT)
	drag2(s, {400, 200}, {440, 200}, {490, 200}, {530, 200}) // 90 pt pan
	testing.expectf(t, s.tut.step == 1, "a 90 pt pan: at %v", step_of(s))
	drag2(s, {400, 200}, {460, 200}, {390, 200}, {470, 200}) // fingers 60 -> 80 pt apart
	testing.expectf(t, s.tut.step == 2, "a third bigger zoom: at %v", step_of(s))
}
