/*
Combat, at combat_hz. Hits are instant (no projectiles): a drone fires at
the best target in range whenever its cooldown allows, while it keeps
moving. Gun drones firing on the move is a design decision (design.md §0).

Who shoots what:
- An Attack order's target, when in range.
- Otherwise, with Fire at will (or feral), the nearest enemy in range;
  drones before buildings.
- Towers always fire at will.

Bumblers: arming takes arm_time and costs arm_cost; while arming they glow,
so the opponent sees it coming. An armed Bumbler with a Kamikaze order dives
on its target and explodes within blast_reach, hitting everything (both
teams) within blast_radius.

Strikes (order_strike): when several armed Bumblers are sent at one target,
only the nearest dives. The rest Escort: they hover clear of the blast and
out of reach of guns covering the target (escort_spot), and, while the target lives and nobody on their team is diving at it, the
nearest of them dives next. So one sting per dive, never overkill, and the
friendly blast never catches the others (design.md §0.1).
*/
package game

import "core:math"
import "core:math/linalg"

combat_tick :: proc(s: ^State, dt: f32) {
	c := &s.tuning.combat
	for &u, i in s.units {
		if !u.alive || u.built < 1 do continue
		id := Unit_Id(i)
		u.shot_age += dt

		// Arming.
		if u.arming {
			u.arm_timer -= dt
			if u.arm_timer <= 0 {
				u.arming = false
				u.armed = true
			}
		}

		// Kamikaze dive.
		if u.order == .Kamikaze && u.armed && !u.feral {
			t := unit(s, u.target)
			if t == nil {
				u.order = .None
				u.target = NO_UNIT
				u.goal = u.pos
			} else {
				u.goal = t.pos
				if linalg.distance(u.pos, t.pos) <= stats(&s.tuning, t.kind).size + c.blast_reach {
					detonate(s, id)
				}
			}
			continue
		}

		// Escort: hover outside the blast; step in when nobody is diving.
		if u.order == .Escort && u.armed && !u.feral {
			t := unit(s, u.target)
			if t == nil {
				u.order = .None
				u.target = NO_UNIT
				u.goal = u.pos
			} else if !diving_at(s, u.team, u.target) && nearest_escort(s, u.team, u.target) == id {
				u.order = .Kamikaze
				u.goal = t.pos
			} else {
				u.goal = escort_spot(s, &u, t)
			}
			continue
		}

		st := stats(&s.tuning, u.kind)
		if st.damage <= 0 do continue
		u.cooldown = max(u.cooldown - dt, 0)

		// Chase an Attack target to within range.
		if u.order == .Attack && !u.feral {
			if t := unit(s, u.target); t != nil {
				d := linalg.distance(u.pos, t.pos)
				if d <= st.weapon_range * c.chase_ratio do u.goal = u.pos
				else do u.goal = t.pos
			}
		}

		if u.cooldown > 0 do continue
		target := pick_target(s, id)
		if target == NO_UNIT do continue
		u.cooldown = st.cooldown
		u.shot_at = target
		u.shot_age = 0
		damage(s, target, st.damage)
		sound(s, .Shot)
	}
}

pick_target :: proc(s: ^State, id: Unit_Id) -> Unit_Id {
	u := &s.units[id]
	st := stats(&s.tuning, u.kind)
	if u.order == .Attack && !u.feral {
		if t := unit(s, u.target); t != nil && linalg.distance(t.pos, u.pos) <= st.weapon_range + stats(&s.tuning, t.kind).size {
			return u.target
		}
	}
	free := u.feral || u.stance == .Fire_At_Will || is_building(u.kind)
	if !free do return NO_UNIT
	best := NO_UNIT
	best_score: f32 = 1e9
	for &t, j in s.units {
		if !t.alive || t.team == u.team do continue
		d := linalg.distance(t.pos, u.pos) - stats(&s.tuning, t.kind).size
		if d > st.weapon_range do continue
		score := d + (is_building(t.kind) ? 100 : 0) // drones first
		if score < best_score {
			best_score = score
			best = Unit_Id(j)
		}
	}
	return best
}

// Starts arming a Bumbler (pays now). False if it can't.
arm :: proc(s: ^State, id: Unit_Id) -> bool {
	u := unit(s, id)
	if u == nil || u.kind != .Bumbler || u.armed || u.arming || u.feral do return false
	if s.alloy[u.team] < s.tuning.combat.arm_cost do return false
	s.alloy[u.team] -= s.tuning.combat.arm_cost
	u.arming = true
	u.arm_timer = s.tuning.combat.arm_time
	if u.order == .Harvest || u.order == .Build {
		u.order = .None
		u.goal = u.pos
	}
	return true
}

// A Bumbler sent off to work stops arming (the cost is not refunded).
disarm :: proc(u: ^Unit) {
	u.arming = false
}

order_kamikaze :: proc(s: ^State, id: Unit_Id, target: Unit_Id) {
	u := unit(s, id)
	if u == nil || !u.armed || u.feral do return
	u.order = .Kamikaze
	u.target = target
}

// Sends armed Bumblers at `target` one at a time: the nearest dives, the
// rest Escort and take over only if the target survives.
order_strike :: proc(s: ^State, ids: []Unit_Id, target: Unit_Id) {
	t := unit(s, target)
	if t == nil do return
	for id in ids {
		u := unit(s, id)
		if u == nil || u.kind != .Bumbler || !u.armed || u.feral do continue
		u.order = .Escort
		u.target = target
	}
	team: Team
	found := false
	for id in ids {
		if u := unit(s, id); u != nil && u.order == .Escort && u.target == target {
			team = u.team
			found = true
			break
		}
	}
	if !found || diving_at(s, team, target) do return
	if first := nearest_escort(s, team, target); first != NO_UNIT {
		s.units[first].order = .Kamikaze
		s.units[first].goal = t.pos
	}
}

// How far from the target's centre an Escort waits: clear of a diver's
// blast on the near side (diver goes off at size + blast_reach).
escort_distance :: proc(s: ^State, k: Kind) -> f32 {
	c := &s.tuning.combat
	return stats(&s.tuning, k).size + c.blast_reach + c.blast_radius + stats(&s.tuning, .Bumbler).size + 1
}

// Where an Escort waits: on its own side of the target, clear of the blast
// and, if there's such a spot within ESCORT_SEARCH, out of reach of the
// target's guns and of any enemy Tower covering it. Otherwise just clear of
// the blast.
ESCORT_SEARCH :: 12 // u beyond the blast-safe distance
escort_spot :: proc(s: ^State, u: ^Unit, t: ^Unit) -> [2]f32 {
	off := u.pos - t.pos
	if linalg.length(off) < 1e-3 do off = {1, 0}
	dir := linalg.normalize(off)
	near := escort_distance(s, t.kind)

	// The guns to keep out of: the target's own, and enemy Towers in range of it.
	Gun :: struct {
		pos:   [2]f32,
		reach: f32,
	}
	guns := make([dynamic]Gun, context.temp_allocator)
	me := stats(&s.tuning, u.kind).size + 0.5
	for &g in s.units {
		if !g.alive || g.team != t.team || g.feral || g.built < 1 do continue
		gs := stats(&s.tuning, g.kind)
		if gs.damage <= 0 do continue
		covers := &g == t || (g.kind == .Tower && linalg.distance(g.pos, t.pos) <= gs.weapon_range + stats(&s.tuning, t.kind).size)
		if covers do append(&guns, Gun{g.pos, gs.weapon_range + me})
	}
	if len(guns) == 0 do return t.pos + dir * near

	safe :: proc(p: [2]f32, guns: []Gun) -> bool {
		for g in guns do if linalg.distance(p, g.pos) <= g.reach do return false
		return true
	}
	// Nearest safe spot to the Escort, along its own bearing or swung up to
	// 90 degrees either way.
	best := t.pos + dir * near
	best_d: f32 = 1e9
	ANGLES :: [?]f32{0, 0.4, -0.4, 0.8, -0.8, 1.2, -1.2, 1.57, -1.57}
	for a in ANGLES {
		c, sn := math.cos(a), math.sin(a)
		d := [2]f32{dir.x * c - dir.y * sn, dir.x * sn + dir.y * c}
		for r := near; r <= near + ESCORT_SEARCH; r += 0.5 {
			p := t.pos + d * r
			if p.x < 0 || p.y < 0 || p.x > s.map_size.x || p.y > s.map_size.y do break
			if !safe(p, guns[:]) do continue
			if dd := linalg.distance(p, u.pos); dd < best_d {
				best_d = dd
				best = p
			}
			break
		}
	}
	return best
}

// Is anyone on `team` diving at `target`?
diving_at :: proc(s: ^State, team: Team, target: Unit_Id) -> bool {
	for &u in s.units {
		if u.alive && u.team == team && u.order == .Kamikaze && u.target == target && u.armed && !u.feral do return true
	}
	return false
}

// The Escort on `team` nearest `target`, or NO_UNIT.
nearest_escort :: proc(s: ^State, team: Team, target: Unit_Id) -> Unit_Id {
	t := unit(s, target)
	if t == nil do return NO_UNIT
	best := NO_UNIT
	best_d: f32 = 1e9
	for &u, i in s.units {
		if !u.alive || u.team != team || u.order != .Escort || u.target != target || !u.armed || u.feral do continue
		if d := linalg.distance(u.pos, t.pos); d < best_d {
			best_d = d
			best = Unit_Id(i)
		}
	}
	return best
}

detonate :: proc(s: ^State, id: Unit_Id) {
	u := unit(s, id)
	if u == nil do return
	c := &s.tuning.combat
	pos := u.pos
	blast := stats(&s.tuning, u.kind).blast
	u.carry = 0
	kill(s, id)
	add_effect(s, .Blast, pos, c.blast_radius)
	sound(s, .Blast)
	for &t, j in s.units {
		if !t.alive do continue
		d := linalg.distance(t.pos, pos) - stats(&s.tuning, t.kind).size
		if d <= c.blast_radius do damage(s, Unit_Id(j), blast * (1 - 0.5 * max(d, 0) / c.blast_radius))
	}
}
