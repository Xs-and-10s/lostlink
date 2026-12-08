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
	scenario:        string, // "menu", or straight into "match", "tutorial" or "sandbox"
	debug_overlay:   bool,
	haptics:         bool,
	haptic_strength: f32, // 0 (none) to 2; 1 is the tuned amount
	ghost_alpha:     f32, // tutorial ghost fingertips: fill opacity, 0 to 1
	ghost_pale:      f32, // how far player blue is lightened toward white, 0 to 1
	sound:           bool,
	sound_volume:    f32, // 0 to 1
}

DEFAULT_SETTINGS :: Settings {
	scenario        = "match",
	debug_overlay   = false,
	haptics         = true,
	haptic_strength = 1,
	ghost_alpha     = 0.4,
	ghost_pale      = 0.45,
	sound           = true,
	sound_volume    = 0.6,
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
	log.infof("playtest settings: %v", st)
	return st
}
