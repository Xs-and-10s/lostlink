/*
Feral drones: out of signal, they ignore orders and act on instinct. Every
think_period s each feral drone scores three choices and takes the best
(design doc §2):

	hold    hold_score
	fight   fight_per_enemy x enemies within enemy_radius
	return  return_weight x (1 - signal)

Return flies toward the nearest friendly node that is still linked, so a
drone that drifted out comes home on its own.
*/
package game

import "core:math/linalg"

feral_tick :: proc(s: ^State, dt: f32) {
	t := &s.tuning.feral
	for &u, i in s.units {
		if !u.alive || !u.feral do continue
		u.feral_timer -= dt
		if u.feral_timer > 0 do continue
		u.feral_timer = t.think_period

		enemies := 0
		nearest_enemy := NO_UNIT
		nd := t.enemy_radius
		for &e, j in s.units {
			if !e.alive || e.team == u.team do continue
			d := linalg.distance(e.pos, u.pos)
			if d > t.enemy_radius do continue
			enemies += 1
			if d <= nd {
				nd = d
				nearest_enemy = Unit_Id(j)
			}
		}
		hold := t.hold_score
		fight := t.fight_per_enemy * f32(enemies)
		ret := t.return_weight * (1 - u.signal)

		home := nearest_linked(s, Unit_Id(i))
		if home == NO_UNIT do ret = 0 // nothing to go back to

		switch {
		case fight > hold && fight >= ret:
			u.feral_choice = .Fight
			u.feral_goal = s.units[nearest_enemy].pos
		case ret > hold:
			u.feral_choice = .Return
			u.feral_goal = s.units[home].pos
		case:
			u.feral_choice = .Hold
			u.feral_goal = u.pos
		}
	}
}

// The nearest node on the same team that is in the mesh (not feral).
nearest_linked :: proc(s: ^State, id: Unit_Id) -> Unit_Id {
	me := &s.units[id]
	best := NO_UNIT
	best_d: f32 = 1e9
	for &u, i in s.units {
		if !u.alive || Unit_Id(i) == id || u.team != me.team || u.feral || u.signal <= 0 do continue
		d := linalg.distance(u.pos, me.pos)
		if d < best_d {
			best_d = d
			best = Unit_Id(i)
		}
	}
	return best
}
