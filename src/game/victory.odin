/*
Win conditions (design.md §0):

Hack: keep linked (not feral) drones inside the enemy HQ's zone for
hack.time s (with one drone). Their whole army defects to you. Only your
surplus over their linked drones there counts: speed = surplus ^
speedup_exponent, capped at max_speedup. A tie holds progress; empty, it
decays.

Destroy: kill the enemy HQ. Their mesh's source is gone, so their whole
army goes feral (mesh.odin does that on its own).

Either one ends the match.
*/
package game

import "core:math"
import "core:math/linalg"

Outcome :: enum u8 {
	Playing,
	Hacked,    // winner hacked the loser's HQ
	Destroyed, // winner destroyed the loser's HQ
}

victory_tick :: proc(s: ^State, dt: f32) {
	if s.outcome != .Playing do return
	h := &s.tuning.hack
	for team in Team {
		foe := enemy_of(team)
		hq := unit(s, s.hq[foe])
		if hq == nil do continue
		mine, theirs := 0, 0
		for &u in s.units {
			if !u.alive || !is_drone(u.kind) || u.feral do continue
			if linalg.distance(u.pos, hq.pos) > h.radius do continue
			if u.team == team do mine += 1
			else do theirs += 1
		}
		// Only the surplus counts: more attackers hack faster (with
		// diminishing returns), defenders cancel attackers one for one, a
		// tie pauses, an empty ring drains.
		switch surplus := mine - theirs; {
		case surplus > 0:
			s.hack[team] += dt * min(math.pow(f32(surplus), h.speedup_exponent), max(h.max_speedup, 1))
		case mine == 0:
			s.hack[team] = max(s.hack[team] - dt * h.decay, 0)
		}
		if s.hack[team] >= h.time {
			defect(s, foe, team)
			end_match(s, team, .Hacked)
			return
		}
	}
	for team in Team {
		if s.had_hq[team] && s.hq[team] == NO_UNIT {
			end_match(s, enemy_of(team), .Destroyed)
			return
		}
	}
}

// Every unit of `from` switches to `to`, HQ included.
defect :: proc(s: ^State, from, to: Team) {
	for &u in s.units {
		if !u.alive || u.team != from do continue
		u.team = to
		u.order = .None
		u.goal = u.pos
		u.target = NO_UNIT
		u.selected = false
	}
	s.hq[from] = NO_UNIT
	// One HQ per team: the captured one stays as a building, the mesh still
	// starts from the winner's own.
}

end_match :: proc(s: ^State, winner: Team, how: Outcome) {
	s.outcome = how
	s.winner = winner
	s.end_time = s.frame_time
	sound(s, winner == .Player ? .Victory : .Defeat)
}
