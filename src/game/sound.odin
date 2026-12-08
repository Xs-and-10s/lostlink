/*
Sound cues. The game only names what happened; the app (src/audio.odin)
plays it. Temporary tones generated in code until the real audio pass
(Mark, 2026-12-08). A cue fires at most once per frame, so fifty shots in
one frame make one shot sound.
*/
package game

Sfx :: enum u8 {
	Shot,     // a gun fired
	Death,    // a unit destroyed
	Blast,    // a Bumbler's sting
	Placed,   // you placed a building
	Built,    // your building finished
	Produced, // your drone rolled out
	Feral,    // one of yours lost its link
	Lesson,   // tutorial step done
	Victory,
	Defeat,
}

sound :: proc(s: ^State, sfx: Sfx) {
	if s.mode == .Menu do return // the backdrop match plays silently
	s.sounds += {sfx}
}

// The cues since the last call.
take_sounds :: proc(s: ^State) -> bit_set[Sfx] {
	out := s.sounds
	s.sounds = {}
	return out
}
