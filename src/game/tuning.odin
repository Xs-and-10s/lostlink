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
}

DEFAULT_TUNING :: Tuning {
	sim_hz    = 30,
	mesh_hz   = 10,
	combat_hz = 10,
	ai_period = 2.0,
	gestures  = gestures.DEFAULT_CONFIG,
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
