/*
The Mesh: the HQ broadcasts the command signal and every node relays it.

A node's signal is the strongest it can get from any in-range neighbour on
its team, times its own relay factor:

	signal(n) = max over m in range of m: signal(m) x relay_factor(n)

"In range" means n is within m's link range: the sender's reach decides.
HQ -> drone -> drone -> drone gives 0.6, 0.36, 0.216 with plain drones (x0.6);
Towers and Relays (x0.8) are the strong links. A drone below
feral_threshold goes feral (feral.odin) and stops taking orders.

Towers boost: a Tower that is itself linked (at or above the feral
threshold) re-broadcasts at `boost` strength instead of passing on what it
got, so a chain of Towers can cross the map while drone hops still fade.

Strongest paths are found exactly each mesh tick by relaxing until nothing
improves. The design notes did 3 passes of neighbour propagation, which
caps the mesh at 3 hops per tick; this gives the same values without the
cap. Ties go to the lower unit index, so the result is deterministic.
*/
package game

import "core:math/linalg"

mesh_tick :: proc(s: ^State) {
	t := &s.tuning
	for &u in s.units {
		u.signal = 0
		u.source = NO_UNIT
	}
	for team in Team {
		hq := unit(s, s.hq[team])
		if hq != nil do hq.signal = t.mesh.hq_signal
	}

	// Relax until nothing improves. Values only go up and are capped, so it
	// settles; a few passes in practice. Fixed order: deterministic.
	for _ in 0 ..< MAX_UNITS {
		changed := false
		for &m, i in s.units {
			if !m.alive || m.built < 1 || m.signal <= 0 do continue
			reach := stats(t, m.kind).link_range
			if reach <= 0 do continue // sites and Scrapyards don't relay
			out := emitted(t, &m)
			for &n, j in s.units {
				if !n.alive || i == j || n.team != m.team || n.kind == .HQ do continue
				if linalg.distance(n.pos, m.pos) > reach do continue
				v := out * stats(t, n.kind).relay_factor
				if v > n.signal + 1e-6 {
					n.signal = v
					n.source = Unit_Id(i)
					changed = true
				}
			}
		}
		if !changed do break
	}

	for &u in s.units {
		if !u.alive || is_building(u.kind) do continue
		was := u.feral
		u.feral = u.signal < t.mesh.feral_threshold
		if u.feral && !was {
			// Lost link, lost orders: it comes back idle.
			if u.team == .Player do sound(s, .Feral)
			u.selected = false
			u.feral_timer = 0 // decide right away
			u.order = .None
			u.target = NO_UNIT
			u.arming = false
		}
		if !u.feral && was {
			// Back in signal: stop where it is and wait for orders.
			u.goal = u.pos
		}
	}
}

// The signal a building placed at p would get: what the mesh offers there.
// With fixed_only, only buildings count: a drone's signal leaves with it.
signal_at :: proc(s: ^State, team: Team, p: [2]f32, fixed_only := false) -> f32 {
	t := &s.tuning
	best: f32 = 0
	for &m in s.units {
		if !m.alive || m.team != team || m.built < 1 || m.signal <= 0 do continue
		if fixed_only && !is_building(m.kind) do continue
		if linalg.distance(m.pos, p) > stats(t, m.kind).link_range do continue
		best = max(best, emitted(t, &m) * t.tower.relay_factor)
	}
	return best
}

// What a node sends on. A linked node with a boost (Towers) re-broadcasts
// at that strength instead of passing on what it got.
emitted :: proc(t: ^Tuning, m: ^Unit) -> f32 {
	b := stats(t, m.kind).boost
	if b > 0 && m.signal >= t.mesh.feral_threshold do return max(m.signal, b)
	return m.signal
}
