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
*/
package game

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
