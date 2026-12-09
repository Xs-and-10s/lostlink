/*
Playtest settings and tuning, both JSON5 files at the repo root compiled in
with #load. Mark playtests on the phone, built from Xcode, where there's no
command line, so the knobs live in files he can edit before pressing Run.
(The pattern is Tiny Monopole's playtest.json5.)

	playtest.json5  how it feels and which debug aids are on
	tuning.json5    every gameplay number (Tuning, tuning.odin)

A file that doesn't parse is reported and ignored, so a typo never stops the
game. Tests and tools use DEFAULT_SETTINGS / DEFAULT_TUNING so the files
can't change what they check.
*/
package game

import "core:encoding/json"
import "core:log"

PLAYTEST_FILE :: #load("../../playtest.json5")

Settings :: struct {
	scenario:             string, // "menu", or straight into "match", "tutorial" or "sandbox"
	debug_overlay:        bool,
	haptics:              bool,
	haptic_strength:      f32, // 0 (none) to 2; 1 is the tuned amount
	ghost_alpha:          f32, // tutorial ghost fingertips: fill opacity, 0 to 1
	ghost_pale:           f32, // how far player blue is lightened toward white, 0 to 1
	sound:                bool,
	mesh_view_brightness: f32, // mesh view (4-finger hold): link brightness multiplier, 1 = as always shown
	mesh_pulse:           f32, // mesh view: strength of the pulses running out from the HQ, 0 = off, up to 1
	mesh_pulse_speed:     f32, // u/s the pulses travel
	mesh_pulse_every:     f32, // s between pulses
	sound_volume:         f32, // 0 to 1
	tutorial_pan:         f32, // lesson 1: points of two-finger pan that count
	tutorial_zoom:        f32, // lesson 1: zoom change that counts (0.2 = 20% in or out, added up)
}

DEFAULT_SETTINGS :: Settings {
	scenario             = "match",
	debug_overlay        = false,
	haptics              = true,
	haptic_strength      = 1,
	ghost_alpha          = 0.4,
	ghost_pale           = 0.45,
	sound                = true,
	mesh_view_brightness = 2,
	mesh_pulse           = 0.8,
	mesh_pulse_speed     = 30,
	mesh_pulse_every     = 2.5,
	sound_volume         = 0.6,
	tutorial_pan         = 80,
	tutorial_zoom        = 0.2,
}

load_settings :: proc() -> Settings {
	st := DEFAULT_SETTINGS
	from_file := st
	if err := json.unmarshal(PLAYTEST_FILE, &from_file, .JSON5); err != nil {
		log.errorf("playtest.json5: %v; using defaults", err)
	} else {
		st = from_file
	}
	st.haptic_strength = clamp(st.haptic_strength, 0, 2)
	st.sound_volume = clamp(st.sound_volume, 0, 1)
	st.ghost_alpha = clamp(st.ghost_alpha, 0, 1)
	st.ghost_pale = clamp(st.ghost_pale, 0, 1)
	st.tutorial_pan = max(st.tutorial_pan, 1)
	st.tutorial_zoom = max(st.tutorial_zoom, 0.01)
	st.mesh_view_brightness = clamp(st.mesh_view_brightness, 0.5, 5)
	st.mesh_pulse = clamp(st.mesh_pulse, 0, 1)
	st.mesh_pulse_speed = max(st.mesh_pulse_speed, 1)
	st.mesh_pulse_every = max(st.mesh_pulse_every, 0.2)
	log.infof("playtest settings: %v", st)
	return st
}
