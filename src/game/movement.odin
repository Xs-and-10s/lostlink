/*
Movement, every sim tick: drones steer toward their goal (their order's, or
their feral instinct's) at their kind's speed, and push apart a little so a
group doesn't stack into one point. Drones fly, so there is no terrain.
*/
package game

import "core:math/linalg"

ARRIVE      :: f32(0.25) // u: close enough
SEPARATION  :: f32(1.2)  // u: drones closer than this push apart
SEP_STRENGTH :: f32(2.0) // u/s at full overlap

movement_tick :: proc(s: ^State, dt: f32) {
	for &u, i in s.units {
		if !u.alive || is_building(u.kind) do continue
		st := stats(&s.tuning, u.kind)
		if !u.feral && u.order == .Attack {
			// Chase the target to within range, then hold there and shoot
			// (so the player can kite); if it's gone, stop.
			if tu := unit(s, u.target); tu != nil {
				u.goal = in_range(s, &u, st, tu.pos) ? u.pos : tu.pos
			} else {
				u.order = .None
				u.target = NO_UNIT
				u.goal = u.pos
			}
		}
		goal := u.feral ? u.feral_goal : u.goal
		// A feral gun drone fights from range too.
		if u.feral && u.feral_choice == .Fight && in_range(s, &u, st, u.feral_goal) do goal = u.pos
		v: [2]f32
		to := goal - u.pos
		d := linalg.length(to)
		if d > ARRIVE {
			v = to / d * min(st.speed, d / dt)
		} else if !u.feral && (u.order == .Move || u.order == .Attack_Move) {
			u.order = .None // arrived; work orders (harvest, build, attack) keep going
		}
		// Separation from same-team drones.
		for &o, j in s.units {
			if i == j || !o.alive || o.team != u.team || is_building(o.kind) do continue
			off := u.pos - o.pos
			od := linalg.length(off)
			if od < SEPARATION && od > 1e-4 {
				v += off / od * SEP_STRENGTH * (1 - od / SEPARATION)
			}
		}
		// Drones fly around buildings, never over them (a diving Bumbler
		// excepted: it's aiming for one).
		if u.order != .Kamikaze {
			for &b in s.units {
				if !b.alive || !is_building(b.kind) do continue
				off := u.pos - b.pos
				od := linalg.length(off)
				keep := stats(&s.tuning, b.kind).size + st.size
				if od < keep && od > 1e-4 do v += off / od * (keep - od) / dt * 0.5
			}
		}
		u.vel = v
		u.pos += v * dt
		u.pos.x = clamp(u.pos.x, 0, s.map_size.x)
		u.pos.y = clamp(u.pos.y, 0, s.map_size.y)
	}
}

// Within weapon range (with the chase margin) of `p`, for drones with a gun.
in_range :: proc(s: ^State, u: ^Unit, st: ^Kind_Stats, p: [2]f32) -> bool {
	return st.damage > 0 && linalg.distance(u.pos, p) <= st.weapon_range * s.tuning.combat.chase_ratio
}
