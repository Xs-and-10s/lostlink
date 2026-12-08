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
			alive  = true,
			kind   = kind,
			team   = team,
			pos    = pos,
			hp     = stats(&s.tuning, kind).hp,
			source = NO_UNIT,
			target = NO_UNIT,
			goal   = pos,
			feral_goal = pos,
		}
		if kind == .HQ do s.hq[team] = Unit_Id(i)
		return Unit_Id(i)
	}
	return NO_UNIT
}

unit :: proc(s: ^State, id: Unit_Id) -> ^Unit {
	if id < 0 || int(id) >= MAX_UNITS do return nil
	u := &s.units[id]
	return u.alive ? u : nil
}

kill :: proc(s: ^State, id: Unit_Id) {
	u := unit(s, id)
	if u == nil do return
	if u.kind == .HQ do s.hq[u.team] = NO_UNIT
	u.alive = false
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
