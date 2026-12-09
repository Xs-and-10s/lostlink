/*
The enemy commander: a utility AI that thinks every ai_period s
("commanders think slowly; drones act fast"). It can play either team; the
match gives it the Enemy, and the headless tools give it both.

Every think it runs the economy (harvest, Scrapyard, Bumblers, Factory,
army production, Towers toward the middle), then scores five strategies and
carries out the best (design.md §7):

	expand      default: build up, keep the army home
	attack      its army outnumbers yours: push to your HQ and hack it
	defend      your drones near its HQ, or its HQ being hacked
	hunt_mesh   go for your Relays and Towers to cut your mesh
	kamikaze    spare Bumblers and a numbers lead: arm and send them

The army only goes as far as its mesh reaches: Relays fly a chain behind
it, and it stops and waits when its front gets weak.
*/
package game

import "core:math"
import "core:math/linalg"

Strategy :: enum u8 {
	Expand,
	Attack,
	Defend,
	Hunt_Mesh,
	Kamikaze,
}

AI :: struct {
	strategy: Strategy,
	scores:   [Strategy]f32, // last think, for the debug overlay and tuning
}

AI_WANT_BUMBLERS :: 7
AI_MAX_TOWERS    :: 14
AI_LOW_SCRAP     :: 300 // scrap left inside the mesh that starts the next Tower

ai_tick :: proc(s: ^State) {
	if s.outcome != .Playing do return
	for team in s.ai_teams do ai_think(s, team)
}

ai_think :: proc(s: ^State, team: Team) {
	hq := unit(s, s.hq[team])
	if hq == nil do return
	ai_economy(s, team, hq.pos)

	foe := enemy_of(team)
	my_wasps := count_units(s, team, .Wasp)
	their_wasps := count_units(s, foe, .Wasp)
	near_home := 0
	for &u in s.units {
		if u.alive && u.team == foe && is_drone(u.kind) && linalg.distance(u.pos, hq.pos) < 25 do near_home += 1
	}
	their_links := count_units(s, foe, .Relay) + count_units(s, foe, .Tower)
	spare := count_units(s, team, .Bumbler) - AI_WANT_BUMBLERS + 2

	a := &s.ai[team]
	a.scores = {
		.Expand    = 0.5,
		.Attack    = my_wasps >= 5 ? f32(my_wasps) / f32(max(their_wasps, 1)) * 0.5 : 0,
		.Defend    = f32(near_home) * 0.3 + s.hack[foe] / s.tuning.hack.time * 2,
		.Hunt_Mesh = my_wasps >= 3 && their_links > 0 ? 0.45 + 0.05 * f32(their_links) : 0,
		.Kamikaze  = spare > 2 && my_wasps > their_wasps ? 0.15 * f32(spare) : 0,
	}
	best := Strategy.Expand
	for st in Strategy do if a.scores[st] > a.scores[best] do best = st
	a.strategy = best

	army_center, n := army_center(s, team)
	switch best {
	case .Expand:
		// Hold the army just in front of home.
		home := hq.pos + linalg.normalize0(s.map_size / 2 - hq.pos) * 12
		ai_army_to(s, team, home, .Move)
	case .Defend:
		ai_army_to(s, team, hq.pos, .Attack_Move)
	case .Attack:
		foe_hq := unit(s, s.hq[foe])
		if foe_hq != nil {
			ai_forward_tower(s, team, foe_hq.pos)
			ai_push(s, team, foe_hq.pos)
		}
	case .Hunt_Mesh:
		target := NO_UNIT
		best_d: f32 = 1e9
		for &u, i in s.units {
			if !u.alive || u.team != foe || (u.kind != .Relay && u.kind != .Tower) do continue
			if d := linalg.distance(u.pos, n > 0 ? army_center : hq.pos); d < best_d {
				best_d = d
				target = Unit_Id(i)
			}
		}
		if t := unit(s, target); t != nil {
			ai_forward_tower(s, team, t.pos)
			ai_push(s, team, t.pos)
		}
	case .Kamikaze:
		ai_kamikaze(s, team, spare)
	}
	ai_relays(s, team, hq.pos)
}

// --- Economy ------------------------------------------------------------------

ai_economy :: proc(s: ^State, team: Team, home: [2]f32) {
	// Idle Bumblers harvest.
	for &u, i in s.units {
		if !u.alive || u.team != team || !can_work(s, &u) || u.feral || u.order != .None do continue
		if pile := nearest_reachable_scrap(s, team, u.pos); pile != NO_FEATURE do order_harvest(s, Unit_Id(i), pile)
	}
	have := proc(s: ^State, team: Team, k: Kind) -> bool {
		return count_units(s, team, k, built_only = false) > 0
	}
	// Scrapyard first, between home and the nearest ruin.
	if !have(s, team, .Scrapyard) {
		pile := nearest_scrap(s, home, 60)
		spot := home + {0, 6}
		if f := feature(s, pile); f != nil do spot = home + linalg.normalize0(f.pos - home) * 7
		ai_place(s, team, .Scrapyard, spot)
		return
	}
	hq := unit(s, s.hq[team])
	if count_units(s, team, .Bumbler, false) < AI_WANT_BUMBLERS && hq.queue_n < 2 {
		queue_drone(s, s.hq[team], .Bumbler)
	}
	if !have(s, team, .Factory) {
		if s.alloy[team] >= stats(&s.tuning, .Factory).cost do ai_place(s, team, .Factory, home + {0, -7})
		return
	}
	// Expansion: when no scrap is left inside the mesh, a Tower toward the
	// nearest ruin outside it comes before anything else.
	// A Scrapyard next to the scrap being worked, once it's far from home.
	if count_units(s, team, .Scrapyard, false) < 3 && ai_sites(s, team) == 0 && s.alloy[team] >= stats(&s.tuning, .Scrapyard).cost {
		if pile := nearest_reachable_scrap(s, team, home); pile != NO_FEATURE {
			f := feature(s, pile)
			yard := nearest_own(s, team, .Scrapyard, f.pos, false)
			if y := unit(s, yard); y != nil && linalg.distance(y.pos, f.pos) > 18 {
				ai_place(s, team, .Scrapyard, f.pos + linalg.normalize0(home - f.pos) * (f.size + 3))
			}
		}
	}
	// Running low inside the mesh counts as running out: towers take time.
	_, beyond, left := scrap_reach(s, team, home)
	towers := count_units(s, team, .Tower, false)
	low := left < AI_LOW_SCRAP
	if beyond != NO_FEATURE && towers < AI_MAX_TOWERS && (low || towers < 2) {
		if ai_sites(s, team) == 0 && s.alloy[team] >= stats(&s.tuning, .Tower).cost {
			ai_tower_toward(s, team, feature(s, beyond).pos)
		}
		if low do return // save up: no army spending
	}
	// Army.
	fac := nearest_own(s, team, .Factory, home)
	if f := unit(s, fac); f != nil && f.queue_n < 2 {
		wasps := count_units(s, team, .Wasp, false)
		relays := count_units(s, team, .Relay, false)
		queue_drone(s, fac, relays * 3 < wasps ? .Relay : .Wasp)
	}
}

ai_sites :: proc(s: ^State, team: Team) -> int {
	n := 0
	for &u in s.units do if u.alive && u.team == team && u.built < 1 do n += 1
	return n
}

// The nearest scrap the mesh covers, the nearest it doesn't, and how much
// scrap the mesh covers in all.
scrap_reach :: proc(s: ^State, team: Team, home: [2]f32) -> (inside, outside: Feature_Id, total: f32) {
	inside, outside = NO_FEATURE, NO_FEATURE
	di, do_: f32 = 1e9, 1e9
	for &f, i in s.features {
		if !f.alive || f.kind == .Tree || f.amount <= 0 do continue
		d := linalg.distance(f.pos, home)
		if signal_at(s, team, f.pos) >= s.tuning.mesh.feral_threshold + 0.05 {
			total += f.amount
			if d < di { di = d; inside = Feature_Id(i) }
		} else {
			if d < do_ { do_ = d; outside = Feature_Id(i) }
		}
	}
	return
}

// A Tower as far toward `p` as the mesh allows.
ai_tower_toward :: proc(s: ^State, team: Team, p: [2]f32) {
	best: [2]f32
	found := false
	best_d: f32 = 1e9
	for &u in s.units {
		if !u.alive || u.team != team || !is_building(u.kind) || u.built < 1 || u.signal <= 0 do continue
		reach := stats(&s.tuning, u.kind).link_range
		if reach <= 0 do continue
		dir := linalg.normalize0(p - u.pos)
		for d := reach - 1; d >= 3; d -= 1 {
			q := u.pos + dir * d
			if can_place(s, team, .Tower, q) != .None do continue
			if dd := linalg.distance(q, p); dd < best_d {
				best_d = dd
				best = q
				found = true
			}
			break
		}
	}
	if found do place_building(s, team, .Tower, best)
}

ai_place :: proc(s: ^State, team: Team, kind: Kind, near: [2]f32) {
	// Try the spot, then a ring around it.
	for r: f32 = 0; r <= 8; r += 2 {
		for k in 0 ..< 8 {
			a := f32(k) / 8 * 6.2831
			p := near + r * [2]f32{math.cos(a), math.sin(a)}
			if can_place(s, team, kind, p) == .None {
				place_building(s, team, kind, p)
				return
			}
			if r == 0 do break
		}
	}
}

// --- Army ---------------------------------------------------------------------

army_center :: proc(s: ^State, team: Team) -> (c: [2]f32, n: int) {
	for &u in s.units do if u.alive && u.team == team && u.kind == .Wasp && !u.feral {
		c += u.pos
		n += 1
	}
	if n > 0 do c /= f32(n)
	return
}

ai_army_to :: proc(s: ^State, team: Team, p: [2]f32, order: Order) {
	k := 0
	for &u in s.units {
		if !u.alive || u.team != team || u.kind != .Wasp || u.feral do continue
		u.order = order
		u.target = NO_UNIT
		u.goal = p + formation_slot(k)
		k += 1
	}
}

// Push toward p, but never ahead of the mesh: if the army's weakest drones
// are close to going feral, hold where they are so the Relays catch up.
ai_push :: proc(s: ^State, team: Team, p: [2]f32) {
	weakest: f32 = 1
	c, n := army_center(s, team)
	if n == 0 do return
	for &u in s.units do if u.alive && u.team == team && u.kind == .Wasp && !u.feral do weakest = min(weakest, u.signal)
	if weakest < s.tuning.mesh.feral_threshold + 0.08 {
		// Step back toward the mesh a little and wait.
		ai_army_to(s, team, c - linalg.normalize0(p - c) * 2, .Attack_Move)
		return
	}
	step := min(linalg.distance(c, p), 10)
	ai_army_to(s, team, c + linalg.normalize0(p - c) * step, .Attack_Move)
}

// On the offensive, Towers creep forward so the army stays in signal.
ai_forward_tower :: proc(s: ^State, team: Team, target: [2]f32) {
	if count_units(s, team, .Tower, false) >= AI_MAX_TOWERS || ai_sites(s, team) > 0 do return
	if s.alloy[team] < stats(&s.tuning, .Tower).cost do return
	ai_tower_toward(s, team, target)
}

// Relays string out between the nearest strong node and the army.
ai_relays :: proc(s: ^State, team: Team, home: [2]f32) {
	c, n := army_center(s, team)
	if n == 0 do c = home
	// Anchor: the strongest-signal building nearest the army.
	anchor := home
	best_d: f32 = 1e9
	for &u in s.units {
		if !u.alive || u.team != team || !is_building(u.kind) || u.built < 1 || u.signal <= 0 do continue
		if d := linalg.distance(u.pos, c); d < best_d {
			best_d = d
			anchor = u.pos
		}
	}
	total := count_units(s, team, .Relay)
	// The chain leads a little: its last Relay sits just ahead of the army.
	ahead := c
	if foe_hq := unit(s, s.hq[enemy_of(team)]); foe_hq != nil && n > 0 {
		ahead = c + linalg.normalize0(foe_hq.pos - c) * 4
	}
	k := 0
	for &u in s.units {
		if !u.alive || u.team != team || u.kind != .Relay || u.feral do continue
		k += 1
		u.order = .Move
		u.goal = linalg.lerp(anchor, ahead, f32(k) / f32(total))
	}
}

ai_kamikaze :: proc(s: ^State, team: Team, spare: int) {
	foe := enemy_of(team)
	// The juiciest target: a Tower or Factory nearest the enemy's front.
	hq := unit(s, s.hq[team])
	target := NO_UNIT
	best_d: f32 = 1e9
	for &u, i in s.units {
		if !u.alive || u.team != foe || (u.kind != .Tower && u.kind != .Factory && u.kind != .Relay) do continue
		if d := linalg.distance(u.pos, hq.pos); d < best_d {
			best_d = d
			target = Unit_Id(i)
		}
	}
	if target == NO_UNIT do return
	sent := 0
	strikers := make([dynamic]Unit_Id, context.temp_allocator)
	for &u, i in s.units {
		if sent >= spare || !u.alive || u.team != team || u.kind != .Bumbler || u.feral do continue
		if u.armed {
			if u.order != .Kamikaze && u.order != .Escort do append(&strikers, Unit_Id(i))
		} else if !u.arming {
			arm(s, Unit_Id(i))
		}
		sent += 1
	}
	order_strike(s, strikers[:], target)
}

// The nearest scrap a Bumbler can work without going feral.
nearest_reachable_scrap :: proc(s: ^State, team: Team, p: [2]f32) -> Feature_Id {
	best := NO_FEATURE
	best_d: f32 = 1e9
	for &f, i in s.features {
		if !f.alive || f.kind == .Tree || f.amount <= 0 do continue
		if signal_at(s, team, f.pos) < s.tuning.mesh.feral_threshold + 0.05 do continue
		if d := linalg.distance(f.pos, p); d < best_d {
			best_d = d
			best = Feature_Id(i)
		}
	}
	return best
}
