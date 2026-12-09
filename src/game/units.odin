/*
Units: every drone and building is one Unit in a fixed pool, indexed by
Unit_Id. Plain data, no pointers, so the state saves and syncs as is.
*/
package game

import "core:math/linalg"

MAX_UNITS :: 512

Unit_Id :: distinct i32
NO_UNIT :: Unit_Id(-1)

Team :: enum u8 {
	Player,
	Enemy,
}

Kind :: enum u8 {
	HQ,
	Tower,
	Factory,
	Scrapyard,
	Bumbler,
	Wasp,
	Relay,
}

Order :: enum u8 {
	None,
	Move,        // fly to goal
	Attack,      // chase and fight `target`
	Attack_Move, // fly to goal, fighting whatever is met on the way
	Harvest,     // Bumbler: scrap from `pile` to the nearest Scrapyard, repeat
	Build,       // Bumbler: fly to the building `target` and build it
	Kamikaze,    // armed Bumbler: dive on `target` and explode
	Escort,      // armed Bumbler: hover just outside the blast near `target`, dive if needed
}

Stance :: enum u8 {
	Fire_At_Will, // engage anything in range (the default; feral drones always do)
	Hold_Fire,    // never start a fight
}

MAX_GROUPS :: 9

Feral_Choice :: enum u8 {
	Hold,
	Fight,
	Return,
}

Unit :: struct {
	alive: bool,
	kind:  Kind,
	team:  Team,
	pos:   [2]f32, // u
	vel:   [2]f32, // u/s
	hp:    f32,

	// Orders (only while linked; a feral drone ignores them).
	order:  Order,
	goal:   [2]f32,
	target: Unit_Id,
	stance: Stance,
	group:  int, // 0 = none, else 1..MAX_GROUPS; one group per drone

	// Mesh (mesh.odin), rebuilt every mesh tick.
	signal: f32,     // 0..1
	source: Unit_Id, // where its signal comes from; NO_UNIT for the HQ or unlinked
	feral:  bool,

	// Feral instincts (feral.odin).
	feral_choice: Feral_Choice,
	feral_timer:  f32,
	feral_goal:   [2]f32,

	selected: bool,

	// Buildings (production.odin).
	built:      f32, // 0..1; under 1 means under construction (no signal, no production)
	queue:      [8]Kind,
	queue_n:    int,
	prod_timer: f32, // s spent on queue[0]
	dial:       Kind, // what a 3-finger tap queues
	rally:      [2]f32,

	// Bumblers (economy.odin, combat.odin).
	pile:      Feature_Id, // what it harvests
	carry:     f32,        // scrap on board
	armed:     bool,
	arm_timer: f32,        // s until armed; counting down while arming
	arming:    bool,

	// Weapons (combat.odin).
	cooldown: f32,
	shot_at:  Unit_Id, // last target, for drawing tracers
	shot_age: f32,     // s since the last shot
}

is_building :: proc(k: Kind) -> bool {
	return k == .HQ || k == .Tower || k == .Factory || k == .Scrapyard
}

stats :: proc(t: ^Tuning, k: Kind) -> ^Kind_Stats {
	switch k {
	case .HQ:        return &t.hq
	case .Tower:     return &t.tower
	case .Factory:   return &t.factory
	case .Scrapyard: return &t.scrapyard
	case .Bumbler:   return &t.bumbler
	case .Wasp:      return &t.wasp
	case .Relay:     return &t.relay
	}
	return &t.bumbler
}

spawn :: proc(s: ^State, kind: Kind, team: Team, pos: [2]f32) -> Unit_Id {
	for &u, i in s.units {
		if u.alive do continue
		u = Unit{
			alive      = true,
			kind       = kind,
			team       = team,
			pos        = pos,
			hp         = stats(&s.tuning, kind).hp,
			source     = NO_UNIT,
			target     = NO_UNIT,
			shot_at    = NO_UNIT,
			pile       = NO_FEATURE,
			goal       = pos,
			feral_goal = pos,
			built      = 1,
			rally      = pos + {0, 4},
			dial       = kind == .HQ ? .Bumbler : .Wasp,
		}
		if kind == .Bumbler && s.tuning.combat.always_armed do s.units[i].armed = true
		if kind == .HQ {
			s.hq[team] = Unit_Id(i)
			s.had_hq[team] = true
		}
		return Unit_Id(i)
	}
	return NO_UNIT
}

unit :: proc(s: ^State, id: Unit_Id) -> ^Unit {
	if id < 0 || int(id) >= MAX_UNITS do return nil
	u := &s.units[id]
	return u.alive ? u : nil
}

// Removes a unit. Its wreck leaves shrapnel: scrap worth a fraction of
// what it cost.
kill :: proc(s: ^State, id: Unit_Id) {
	u := unit(s, id)
	if u == nil do return
	if s.hq[u.team] == id do s.hq[u.team] = NO_UNIT
	st := stats(&s.tuning, u.kind)
	worth := st.cost * u.built + u.carry
	if u.kind == .HQ do worth = 500
	if scrap := worth * s.tuning.economy.shrapnel; scrap >= 1 {
		add_feature(s, .Scrap, u.pos, scrap)
	}
	add_effect(s, .Explosion, u.pos, st.size * 2)
	sound(s, .Death)
	u.alive = false
	u.selected = false
}

damage :: proc(s: ^State, id: Unit_Id, amount: f32) {
	u := unit(s, id)
	if u == nil do return
	u.hp -= amount
	if u.hp <= 0 do kill(s, id)
}

// A Bumbler free to harvest and build: not mid-arming, and not set aside
// as a bomb (always-armed Bumblers work anyway).
can_work :: proc(s: ^State, u: ^Unit) -> bool {
	return u.kind == .Bumbler && !u.arming && (!u.armed || s.tuning.combat.always_armed)
}

is_drone :: proc(k: Kind) -> bool {
	return !is_building(k)
}

count_units :: proc(s: ^State, team: Team, kind: Kind, built_only := true) -> int {
	n := 0
	for &u in s.units do if u.alive && u.team == team && u.kind == kind && (!built_only || u.built >= 1) do n += 1
	return n
}

// ---------------------------------------------------------------------------
// Map features: ruins and scrap piles (harvested for alloy), trees (wood,
// later; scenery for now).

MAX_FEATURES :: 256

Feature_Id :: distinct i32
NO_FEATURE :: Feature_Id(-1)

Feature_Kind :: enum u8 {
	Ruin,  // half-destroyed building: lots of scrap, runs out
	Scrap, // shrapnel from a fight
	Tree,
}

Feature :: struct {
	alive:  bool,
	kind:   Feature_Kind,
	pos:    [2]f32,
	amount: f32, // scrap left (ruins, scrap); trees: wood, unused yet
	size:   f32, // u
}

add_feature :: proc(s: ^State, kind: Feature_Kind, pos: [2]f32, amount: f32) -> Feature_Id {
	for &f, i in s.features {
		if f.alive do continue
		f = {alive = true, kind = kind, pos = pos, amount = amount}
		f.size = feature_size(f)
		return Feature_Id(i)
	}
	return NO_FEATURE
}

feature :: proc(s: ^State, id: Feature_Id) -> ^Feature {
	if id < 0 || int(id) >= MAX_FEATURES do return nil
	f := &s.features[id]
	return f.alive ? f : nil
}

feature_size :: proc(f: Feature) -> f32 {
	switch f.kind {
	case .Ruin:  return 1.0 + min(f.amount / 400, 1.2)
	case .Scrap: return 0.4 + min(f.amount / 80, 0.8)
	case .Tree:  return 1.0
	}
	return 1
}

// The nearest scrap source (ruin or scrap pile) to p within radius.
nearest_scrap :: proc(s: ^State, p: [2]f32, radius: f32) -> Feature_Id {
	best := NO_FEATURE
	best_d := radius
	for &f, i in s.features {
		if !f.alive || f.kind == .Tree || f.amount <= 0 do continue
		d := linalg.distance(f.pos, p) - f.size
		if d <= best_d {
			best_d = d
			best = Feature_Id(i)
		}
	}
	return best
}

// The nearest live unit to `p` within `radius` u matching `team` (any if nil).
nearest_unit :: proc(s: ^State, p: [2]f32, radius: f32, team: Maybe(Team) = nil, drones_only := false) -> Unit_Id {
	best := NO_UNIT
	best_d := radius
	for &u, i in s.units {
		if !u.alive do continue
		if t, ok := team.?; ok && u.team != t do continue
		if drones_only && is_building(u.kind) do continue
		d := linalg.distance(u.pos, p) - stats(&s.tuning, u.kind).size
		if d <= best_d {
			best_d = d
			best = Unit_Id(i)
		}
	}
	return best
}

enemy_of :: proc(t: Team) -> Team {
	return t == .Player ? .Enemy : .Player
}
