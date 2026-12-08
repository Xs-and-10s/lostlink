/*
The camera: which part of the map is on screen. Input works in points,
drawing in pixels; the world in map units (u).
*/
package game

import "core:math"

Camera :: struct {
	center: [2]f32, // u: the map point at the middle of the screen
	zoom:   f32,    // points per u
}

ZOOM_MIN :: f32(0.5)
ZOOM_MAX :: f32(40)

screen_pts :: proc(s: ^State) -> [2]f32 {
	return s.screen / max(s.px_per_pt, 0.01)
}

// Map units to render pixels.
to_px :: proc(s: ^State, p: [2]f32) -> [2]f32 {
	return ((p - s.camera.center) * s.camera.zoom + screen_pts(s) / 2) * s.px_per_pt
}

// Points (touches) to map units.
pts_to_world :: proc(s: ^State, p: [2]f32) -> [2]f32 {
	return (p - screen_pts(s) / 2) / s.camera.zoom + s.camera.center
}

// Map units to points (the inverse of pts_to_world).
world_to_pts :: proc(s: ^State, p: [2]f32) -> [2]f32 {
	return (p - s.camera.center) * s.camera.zoom + screen_pts(s) / 2
}

camera_pan :: proc(s: ^State, delta_pts: [2]f32) {
	s.camera.center -= delta_pts / s.camera.zoom
	s.tut.panned += abs(delta_pts.x) + abs(delta_pts.y)
	s.camera.center.x = clamp(s.camera.center.x, 0, s.map_size.x)
	s.camera.center.y = clamp(s.camera.center.y, 0, s.map_size.y)
}

// Zoom by `factor`, keeping the map point under `at` (points) where it is.
camera_zoom :: proc(s: ^State, factor: f32, at: [2]f32) {
	before := pts_to_world(s, at)
	if factor > 0 do s.tut.zoomed += abs(math.ln(factor))
	s.camera.zoom = clamp(s.camera.zoom * factor, ZOOM_MIN, ZOOM_MAX)
	after := pts_to_world(s, at)
	s.camera.center += before - after
}
