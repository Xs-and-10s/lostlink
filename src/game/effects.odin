/*
Visual effects: explosions and blasts. Drawing only: the simulation writes
them and never reads them back, so they can't change a match.
*/
package game

MAX_EFFECTS :: 64

Effect_Kind :: enum u8 {
	Explosion,
	Blast,
}

Effect :: struct {
	kind: Effect_Kind,
	pos:  [2]f32,
	size: f32, // u
	born: f64, // frame_time
}

add_effect :: proc(s: ^State, kind: Effect_Kind, pos: [2]f32, size: f32) {
	s.effects[s.effect_next] = {kind, pos, size, s.frame_time + 0.0001}
	s.effect_next = (s.effect_next + 1) % MAX_EFFECTS
}
