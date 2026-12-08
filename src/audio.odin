/*
Temporary sound effects: short tones and noise bursts synthesized at
start-up, no asset files (Mark, 2026-12-08; the real audio pass replaces
this). One SDL audio stream per cue, all bound to the default device, so
SDL mixes them. A cue that is still playing isn't queued again, which keeps
rapid fire from piling up.
*/
package lostlink

import "core:log"
import "core:math"
import "core:math/rand"
import sdl "vendor:sdl3"

import "game"

RATE :: 44100

Audio :: struct {
	device:  sdl.AudioDeviceID,
	streams: [game.Sfx]^sdl.AudioStream,
	clips:   [game.Sfx][dynamic]f32,
	on:      bool,
}

audio_init :: proc(a: ^Audio, settings: game.Settings) {
	if !settings.sound do return
	if !sdl.InitSubSystem({.AUDIO}) {
		log.warnf("no audio: %s", sdl.GetError())
		return
	}
	spec := sdl.AudioSpec{format = .F32, channels = 1, freq = RATE}
	a.device = sdl.OpenAudioDevice(sdl.AUDIO_DEVICE_DEFAULT_PLAYBACK, &spec)
	if a.device == 0 {
		log.warnf("no audio device: %s", sdl.GetError())
		return
	}
	for sfx in game.Sfx {
		a.streams[sfx] = sdl.CreateAudioStream(&spec, nil)
		if a.streams[sfx] == nil do continue
		sdl.BindAudioStream(a.device, a.streams[sfx])
		sdl.SetAudioStreamGain(a.streams[sfx], settings.sound_volume)
		synth(&a.clips[sfx], sfx)
	}
	a.on = true
}

audio_pump :: proc(a: ^Audio, g: ^game.State) {
	cues := game.take_sounds(g)
	if !a.on do return
	for sfx in cues {
		st := a.streams[sfx]
		if st == nil || sdl.GetAudioStreamQueued(st) > 0 do continue
		clip := a.clips[sfx][:]
		sdl.PutAudioStreamData(st, raw_data(clip), i32(len(clip) * size_of(f32)))
	}
}

audio_quit :: proc(a: ^Audio) {
	for sfx in game.Sfx {
		if a.streams[sfx] != nil do sdl.DestroyAudioStream(a.streams[sfx])
		delete(a.clips[sfx])
	}
	if a.device != 0 do sdl.CloseAudioDevice(a.device)
}

// --- Synthesis -------------------------------------------------------------

Wave :: enum { Sine, Square, Noise }

// A note: `secs` long, frequency sliding from f0 to f1, sharp attack and
// exponential decay.
tone :: proc(out: ^[dynamic]f32, wave: Wave, f0, f1, secs, amp: f32, decay: f32 = 6) {
	n := int(secs * RATE)
	phase: f32
	lp: f32 // a one-pole low-pass for noise, so it rumbles rather than hisses
	for i in 0 ..< n {
		t := f32(i) / RATE
		k := f32(i) / f32(n)
		f := f0 + (f1 - f0) * k
		phase += f / RATE
		v: f32
		switch wave {
		case .Sine:   v = math.sin(phase * math.TAU)
		case .Square: v = phase - math.floor(phase) < 0.5 ? 0.6 : -0.6
		case .Noise:
			lp += (rand.float32_range(-1, 1) - lp) * clamp(f / 8000, 0.02, 1)
			v = lp * 2
		}
		env := min(t / 0.003, 1) * math.exp(-decay * k)
		append(out, v * env * amp)
	}
}

synth :: proc(out: ^[dynamic]f32, sfx: game.Sfx) {
	switch sfx {
	case .Shot:     tone(out, .Square, 1500, 600, 0.04, 0.12)
	case .Death:    tone(out, .Noise, 3000, 400, 0.18, 0.35, 5)
	case .Blast:
		tone(out, .Noise, 1200, 150, 0.5, 0.7, 4)
		mix(out, .Sine, 90, 40, 0.4, 0.6)
	case .Placed:   tone(out, .Noise, 6000, 6000, 0.02, 0.3, 8)
	case .Built:
		tone(out, .Sine, 660, 660, 0.09, 0.35)
		tone(out, .Sine, 990, 990, 0.14, 0.35)
	case .Produced: tone(out, .Sine, 880, 1100, 0.07, 0.3)
	case .Feral:
		tone(out, .Square, 520, 520, 0.12, 0.18, 3)
		tone(out, .Square, 390, 390, 0.16, 0.18, 3)
	case .Lesson:
		for f in ([?]f32{523, 659, 784}) do tone(out, .Sine, f, f, 0.11, 0.35, 3)
	case .Victory:
		for f in ([?]f32{523, 659, 784, 1047}) do tone(out, .Sine, f, f, 0.16, 0.4, 2)
	case .Defeat:
		for f in ([?]f32{392, 330, 262}) do tone(out, .Square, f, f, 0.25, 0.2, 2)
	}
}

// Adds a tone on top of what's already in `out`, from the start.
mix :: proc(out: ^[dynamic]f32, wave: Wave, f0, f1, secs, amp: f32) {
	extra: [dynamic]f32
	defer delete(extra)
	tone(&extra, wave, f0, f1, secs, amp)
	for v, i in extra {
		if i < len(out) do out[i] += v
		else do append(out, v)
	}
}
