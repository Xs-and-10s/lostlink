/*
Every gameplay number, in one struct. Systems read s.tuning and never
hardcode a value. Defaults live here; tuning.json5 at the repo root
overrides them and is compiled in.

All values are placeholders until device playtests (docs/design.md, §0).
*/
package game

import "core:encoding/json"
import "core:log"

import "../gestures"

TUNING_FILE :: #load("../../tuning.json5")

Tuning :: struct {
	// Simulation clock (game.odin).
	sim_hz:    int, // fixed ticks per second; movement runs every tick
	mesh_hz:   int, // mesh propagation rate
	combat_hz: int, // combat rate
	ai_period: f64, // seconds between enemy commander decisions

	// Gesture timing windows and thresholds (gestures.Config).
	gestures: gestures.Config,

	// Per kind of unit (units.odin). Distances in map units (u).
	hq:        Kind_Stats,
	tower:     Kind_Stats,
	factory:   Kind_Stats,
	scrapyard: Kind_Stats,
	bumbler:   Kind_Stats,
	wasp:      Kind_Stats,
	relay:     Kind_Stats,

	mesh:    Mesh_Tuning,
	feral:   Feral_Tuning,
	economy: Economy_Tuning,
	combat:  Combat_Tuning,
	hack:    Hack_Tuning,
}

Kind_Stats :: struct {
	hp:           f32,
	speed:        f32, // u/s; 0 for buildings
	link_range:   f32, // u: how far this node's signal reaches the next one
	relay_factor: f32, // signal kept when the signal passes through this node
	size:         f32, // u: radius, for drawing and picking
	cost:         f32, // alloy
	build_time:   f32, // s
	damage:       f32, // per shot; 0 = unarmed
	weapon_range: f32, // u
	cooldown:     f32, // s between shots
	blast:        f32, // damage when it explodes (Bumblers when armed and detonated)
	boost:        f32, // when linked, re-broadcast at this strength (Towers); 0 = no boost
}

Economy_Tuning :: struct {
	start_alloy:     f32,
	carry:           f32, // scrap a Bumbler carries per trip
	harvest_rate:    f32, // scrap per second while harvesting
	harvest_reach:   f32, // u from the pile's edge
	ruin_scrap:      f32, // scrap in a ruin
	shrapnel:        f32, // fraction of a dead unit's cost left as scrap
	build_reach:     f32, // u: how close a Bumbler must be to build
	build_exponent:  f32, // n builders build n ^ this times as fast...
	build_max_speedup: f32, // ...up to this
	place_signal:    f32, // a new building must go where the mesh is at least this strong
	queue_max:       int,
}

Combat_Tuning :: struct {
	always_armed: bool, // Bumblers carry their one sting from birth (no arming step)
	arm_cost:     f32, // alloy per Bumbler (when not always armed)
	arm_time:     f32, // s from arming to ready
	blast_radius: f32, // u
	blast_reach:  f32, // u: how close a kamikaze must get to go off
	chase_ratio:  f32, // attackers close to this fraction of their range
}

Hack_Tuning :: struct {
	time:   f32, // s of holding the zone to hack an HQ, with one drone
	speedup_exponent: f32, // more drones: speed = surplus ^ this (0.5 = square root)...
	max_speedup:      f32, // ...up to this many times one drone's speed
	radius: f32, // u around the HQ
	decay:  f32, // progress lost per s while nobody holds it, as a fraction of gain
}

Mesh_Tuning :: struct {
	hq_signal:       f32, // the HQ's own strength (1 = 100%)
	feral_threshold: f32, // below this a drone goes feral
}

Feral_Tuning :: struct {
	think_period:    f32, // s between decisions
	hold_score:      f32, // constant score for holding position
	fight_per_enemy: f32, // score per enemy within enemy_radius
	return_weight:   f32, // score x (1 - signal) for flying back into the mesh
	enemy_radius:    f32, // u
}

DEFAULT_TUNING :: Tuning {
	sim_hz    = 30,
	mesh_hz   = 10,
	combat_hz = 10,
	ai_period = 2.0,
	gestures  = gestures.DEFAULT_CONFIG,

	// Design doc §4–5 where it has numbers; ✎ marks guesses it doesn't have.
	hq        = {hp = 2000, link_range = 20, relay_factor = 1.0, size = 2.2},
	tower     = {hp = 250, link_range = 14, relay_factor = 0.8, size = 1.2, cost = 100, build_time = 8, damage = 6, weapon_range = 8, cooldown = 1.0, boost = 0.9},
	factory   = {hp = 400, link_range = 8, relay_factor = 0.8, size = 1.8, cost = 200, build_time = 15},
	scrapyard = {hp = 150, link_range = 0, relay_factor = 0.8, size = 1.5, cost = 75, build_time = 5},
	bumbler   = {hp = 40, speed = 3.0, link_range = 6, relay_factor = 0.6, size = 0.5, cost = 50, build_time = 6, blast = 60},
	wasp      = {hp = 100, speed = 4.0, link_range = 6, relay_factor = 0.6, size = 0.55, cost = 150, build_time = 10, damage = 8, weapon_range = 6, cooldown = 0.5},
	relay     = {hp = 50, speed = 4.5, link_range = 12, relay_factor = 0.8, size = 0.6, cost = 75, build_time = 7},

	mesh    = {hq_signal = 1.0, feral_threshold = 0.3},
	feral   = {think_period = 0.5, hold_score = 0.3, fight_per_enemy = 0.5, return_weight = 0.8, enemy_radius = 8},
	economy = {start_alloy = 200, carry = 10, harvest_rate = 5, harvest_reach = 1.0, ruin_scrap = 400, shrapnel = 0.3, build_reach = 2.5, build_exponent = 0.5, build_max_speedup = 2.5, place_signal = 0.3, queue_max = 5},
	combat  = {always_armed = true, arm_cost = 10, arm_time = 3, blast_radius = 2.5, blast_reach = 0.8, chase_ratio = 0.8},
	hack    = {time = 30, speedup_exponent = 0.5, max_speedup = 2.5, radius = 8, decay = 0.5},
}

load_tuning :: proc() -> Tuning {
	t := DEFAULT_TUNING
	from_file := t
	if err := json.unmarshal(TUNING_FILE, &from_file, .JSON5); err != nil {
		log.errorf("tuning.json5: %v; using defaults", err)
	} else {
		t = from_file
	}
	return sanitize_tuning(t)
}

// Keeps the clock sane whatever the file says: rates divide the sim rate.
sanitize_tuning :: proc(t: Tuning) -> Tuning {
	t := t
	t.sim_hz    = clamp(t.sim_hz, 10, 120)
	t.mesh_hz   = clamp(t.mesh_hz, 1, t.sim_hz)
	t.combat_hz = clamp(t.combat_hz, 1, t.sim_hz)
	t.ai_period = clamp(t.ai_period, 0.1, 30)
	return t
}
