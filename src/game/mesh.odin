/*
The Mesh: the HQ broadcasts the command signal and every node relays it.

A node's signal is the strongest it can get from any in-range neighbour on
its team, times its own relay factor:

	signal(n) = max over m in range of m: signal(m) x relay_factor(n)

"In range" means n is within m's link range: the sender's reach decides.
HQ -> drone -> drone -> drone gives 0.6, 0.36, 0.216 with plain drones (x0.6);
Towers and Relays (x0.8) are the strong links. A drone below
feral_threshold goes feral (feral.odin) and stops taking orders.

Strongest paths are found exactly each mesh tick (a Dijkstra-style search
on the best product: factors are <= 1, so a node's best value is final when
it's taken). The design notes did 3 passes of neighbour propagation, which
caps the mesh at 3 hops per tick; this gives the same values without the cap.
Ties go to the lower unit index, so the result is deterministic.
*/
package game

import "core:math/linalg"

mesh_tick :: proc(s: ^State) {
	t := &s.tuning
	done: [MAX_UNITS]bool
	for &u in s.units {
		u.signal = 0
		u.source = NO_UNIT
	}
	for team in Team {
		hq := unit(s, s.hq[team])
		if hq != nil do hq.signal = t.mesh.hq_signal
	}

	for {
		// Take the strongest unsettled node that has any signal.
		best := NO_UNIT
		for &u, i in s.units {
			if !u.alive || done[i] || u.signal <= 0 do continue
			if best == NO_UNIT || u.signal > s.units[best].signal do best = Unit_Id(i)
		}
		if best == NO_UNIT do break
		done[best] = true
		m := &s.units[best]
		reach := stats(t, m.kind).link_range
		if reach <= 0 do continue
		// Feral drones still relay what little they get: their neighbours
		// end up weaker still, which is the point.
		for &n, j in s.units {
			if !n.alive || done[j] || n.team != m.team || n.kind == .HQ do continue
			if linalg.distance(n.pos, m.pos) > reach do continue
			v := m.signal * stats(t, n.kind).relay_factor
			if v > n.signal {
				n.signal = v
				n.source = best
			}
		}
	}

	for &u in s.units {
		if !u.alive || is_building(u.kind) do continue
		was := u.feral
		u.feral = u.signal < t.mesh.feral_threshold
		if u.feral && !was {
			u.selected = false
			u.feral_timer = 0 // decide right away
		}
		if !u.feral && was {
			// Back in signal: stop where it is and wait for orders.
			u.order = .None
			u.goal = u.pos
		}
	}
}
