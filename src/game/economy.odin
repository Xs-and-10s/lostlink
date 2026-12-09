/*
The scrap economy and production.

Scrap: Bumblers harvest it from ruins (which run out) and from scrap piles
(the shrapnel every death leaves), carry `carry` at a time, and drop it at
the nearest finished Scrapyard, which turns it into alloy on the spot. No
Scrapyard, no income: harvesting Bumblers wait by the pile, full.

Production: the HQ makes Bumblers, a Factory makes Bumblers, Wasps and
Relays. Each has a queue; alloy is paid when an item is queued and refunded
if it's cancelled. Nothing is produced while the building is under
construction or out of signal. New drones fly to the building's rally point.

Construction: a Bumbler places a building (paid on placement), then flies
to it and builds; it takes build_time s with one Bumbler, less with more.
*/
package game

import "core:math"
import "core:math/linalg"

economy_tick :: proc(s: ^State, dt: f32) {
	for &u, i in s.units {
		if !u.alive do continue
		id := Unit_Id(i)
		if u.kind == .Bumbler && !u.feral {
			#partial switch u.order {
			case .Harvest: harvest_step(s, id, dt)
			case .Build:   build_step(s, id, dt)
			}
		}
		if (u.kind == .HQ || u.kind == .Factory) && u.built >= 1 do production_step(s, id, dt)
	}
}

// --- Harvesting ----------------------------------------------------------------

harvest_step :: proc(s: ^State, id: Unit_Id, dt: f32) {
	u := &s.units[id]
	e := &s.tuning.economy
	if u.carry >= e.carry {
		// Full: to the nearest Scrapyard.
		yard := nearest_own(s, u.team, .Scrapyard, u.pos)
		if yard == NO_UNIT {
			u.goal = u.pos // nowhere to take it: wait
			return
		}
		y := &s.units[yard]
		u.goal = y.pos
		if linalg.distance(u.pos, y.pos) <= stats(&s.tuning, .Scrapyard).size + e.harvest_reach {
			s.alloy[u.team] += u.carry
			u.carry = 0
		}
		return
	}
	f := feature(s, u.pile)
	if f == nil || f.amount <= 0 {
		// Pile gone: the next nearest one, or deliver what's on board.
		u.pile = nearest_scrap(s, u.pos, 15)
		if u.pile == NO_FEATURE {
			if u.carry > 0 do u.carry = e.carry // go deliver the partial load
			else {
				u.order = .None
				u.goal = u.pos
			}
		}
		return
	}
	u.goal = f.pos
	if linalg.distance(u.pos, f.pos) <= f.size + e.harvest_reach {
		u.goal = u.pos
		take := min(e.harvest_rate * dt, f.amount, e.carry - u.carry)
		u.carry += take
		f.amount -= take
		f.size = feature_size(f^)
		if f.amount <= 0.01 do f.alive = false
	}
}

order_harvest :: proc(s: ^State, id: Unit_Id, pile: Feature_Id) {
	u := unit(s, id)
	if u == nil || u.kind != .Bumbler || u.feral do return
	disarm(u)
	u.order = .Harvest
	u.pile = pile
	u.target = NO_UNIT
}

// Send a Bumbler to (finish) building a site.
order_build :: proc(s: ^State, id: Unit_Id, site: Unit_Id) {
	u := unit(s, id)
	b := unit(s, site)
	if u == nil || b == nil || u.kind != .Bumbler || u.feral || b.built >= 1 || b.team != u.team do return
	disarm(u)
	u.order = .Build
	u.target = site
	u.goal = b.pos
}

nearest_own :: proc(s: ^State, team: Team, kind: Kind, p: [2]f32, built_only := true) -> Unit_Id {
	best := NO_UNIT
	best_d: f32 = 1e9
	for &u, i in s.units {
		if !u.alive || u.team != team || u.kind != kind || (built_only && u.built < 1) do continue
		if d := linalg.distance(u.pos, p); d < best_d {
			best_d = d
			best = Unit_Id(i)
		}
	}
	return best
}

// --- Construction ----------------------------------------------------------------

Place_Error :: enum {
	None,
	Not_A_Building,
	No_Alloy,
	No_Signal,  // outside your mesh
	Blocked,    // on top of another building or a ruin
	No_Builder, // no Bumbler to build it
}

// Can `team` put a `kind` at `p`? (Paid and built by `builders`.)
can_place :: proc(s: ^State, team: Team, kind: Kind, p: [2]f32) -> Place_Error {
	if !is_building(kind) || kind == .HQ do return .Not_A_Building
	st := stats(&s.tuning, kind)
	if s.alloy[team] < st.cost do return .No_Alloy
	// Only buildings' signal counts: a Tower placed off a drone's signal
	// went dead (and took nearby drones feral) when that drone flew off.
	if signal_at(s, team, p, fixed_only = true) < s.tuning.economy.place_signal do return .No_Signal
	for &u in s.units {
		if u.alive && is_building(u.kind) && linalg.distance(u.pos, p) < st.size + stats(&s.tuning, u.kind).size + 0.5 do return .Blocked
	}
	for &f in s.features {
		if f.alive && f.kind != .Scrap && linalg.distance(f.pos, p) < st.size + f.size do return .Blocked
	}
	if p.x < 0 || p.y < 0 || p.x > s.map_size.x || p.y > s.map_size.y do return .Blocked
	return .None
}

// Places a building site at p and sends `builders` (or, with none, the
// nearest free Bumbler) to build it. Pays on placement.
place_building :: proc(s: ^State, team: Team, kind: Kind, p: [2]f32, builders: []Unit_Id = nil) -> (Unit_Id, Place_Error) {
	if err := can_place(s, team, kind, p); err != .None do return NO_UNIT, err
	list := builders
	if len(list) == 0 {
		b := nearest_free_bumbler(s, team, p)
		if b == NO_UNIT do return NO_UNIT, .No_Builder
		one := new_clone(b, context.temp_allocator)
		list = ([^]Unit_Id)(one)[:1]
	}
	id := spawn(s, kind, team, p)
	if id == NO_UNIT do return NO_UNIT, .Blocked
	site := &s.units[id]
	site.built = 0.01
	site.hp = stats(&s.tuning, kind).hp * 0.1
	s.alloy[team] -= stats(&s.tuning, kind).cost
	for b in list do order_build(s, b, id)
	return id, .None
}

nearest_free_bumbler :: proc(s: ^State, team: Team, p: [2]f32) -> Unit_Id {
	best := NO_UNIT
	best_d: f32 = 1e9
	for &u, i in s.units {
		if !u.alive || u.team != team || !can_work(s, &u) || u.feral do continue
		d := linalg.distance(u.pos, p)
		if u.order == .Build do d += 1000 // busy: only if nothing else
		if d < best_d {
			best_d = d
			best = Unit_Id(i)
		}
	}
	return best
}

build_step :: proc(s: ^State, id: Unit_Id, dt: f32) {
	u := &s.units[id]
	site := unit(s, u.target)
	if site == nil || site.team != u.team || site.built >= 1 {
		u.order = .None
		u.target = NO_UNIT
		u.goal = u.pos
		return
	}
	st := stats(&s.tuning, site.kind)
	u.goal = site.pos
	if linalg.distance(u.pos, site.pos) <= st.size + s.tuning.economy.build_reach {
		u.goal = u.pos
		// Each of the n builders adds its share of n's combined speed.
		n := builders_at(s, u.target)
		step := dt / max(st.build_time, 0.1) * build_speedup(s, n) / f32(max(n, 1))
		was := site.built
		site.built = min(site.built + step, 1)
		if was < 1 && site.built >= 1 && site.team == .Player do sound(s, .Built)
		site.hp = min(site.hp + st.hp * step, st.hp)
	}
}

// Bumblers at work on `site` (ordered to it and within reach).
builders_at :: proc(s: ^State, site: Unit_Id) -> int {
	b := unit(s, site)
	if b == nil do return 0
	reach := stats(&s.tuning, b.kind).size + s.tuning.economy.build_reach
	n := 0
	for &u in s.units {
		if u.alive && u.kind == .Bumbler && !u.feral && u.order == .Build && u.target == site && linalg.distance(u.pos, b.pos) <= reach do n += 1
	}
	return n
}

// How many times one Bumbler's speed `n` builders manage together.
build_speedup :: proc(s: ^State, n: int) -> f32 {
	if n <= 0 do return 0
	e := &s.tuning.economy
	return min(math.pow(f32(n), e.build_exponent), max(e.build_max_speedup, 1))
}

// --- Production ----------------------------------------------------------------

can_produce :: proc(building, drone: Kind) -> bool {
	#partial switch building {
	case .HQ:      return drone == .Bumbler
	case .Factory: return drone == .Bumbler || drone == .Wasp || drone == .Relay
	}
	return false
}

// Queues one `drone` at the building, paying now. False if it can't.
queue_drone :: proc(s: ^State, id: Unit_Id, drone: Kind) -> bool {
	b := unit(s, id)
	if b == nil || b.built < 1 || !can_produce(b.kind, drone) do return false
	if b.queue_n >= min(s.tuning.economy.queue_max, len(b.queue)) do return false
	cost := stats(&s.tuning, drone).cost
	if s.alloy[b.team] < cost do return false
	s.alloy[b.team] -= cost
	b.queue[b.queue_n] = drone
	b.queue_n += 1
	return true
}

// Cancels the last queued drone, refunding it.
cancel_last :: proc(s: ^State, id: Unit_Id) -> bool {
	b := unit(s, id)
	if b == nil || b.queue_n == 0 do return false
	b.queue_n -= 1
	s.alloy[b.team] += stats(&s.tuning, b.queue[b.queue_n]).cost
	if b.queue_n == 0 do b.prod_timer = 0
	return true
}

// Turns a building's dial to the next (or previous) drone it can make.
turn_dial :: proc(s: ^State, id: Unit_Id, dir: int) {
	b := unit(s, id)
	if b == nil do return
	DIAL := [3]Kind{.Bumbler, .Wasp, .Relay}
	at := 0
	for k, i in DIAL do if k == b.dial do at = i
	for _ in 0 ..< len(DIAL) {
		at = (at + dir + len(DIAL)) % len(DIAL)
		if can_produce(b.kind, DIAL[at]) {
			b.dial = DIAL[at]
			return
		}
	}
}

production_step :: proc(s: ^State, id: Unit_Id, dt: f32) {
	b := &s.units[id]
	if b.queue_n == 0 || b.signal <= 0 do return
	kind := b.queue[0]
	b.prod_timer += dt
	if b.prod_timer < stats(&s.tuning, kind).build_time do return
	off := stats(&s.tuning, b.kind).size + 1
	n := spawn(s, kind, b.team, b.pos + {0, off})
	if n == NO_UNIT do return // full: try again next tick
	b.prod_timer = 0
	for i in 1 ..< b.queue_n do b.queue[i - 1] = b.queue[i]
	b.queue_n -= 1
	if b.team == .Player do sound(s, .Produced)
	d := &s.units[n]
	d.order = .Move
	d.goal = b.rally
	d.selected = false
}
