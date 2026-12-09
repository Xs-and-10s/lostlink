/*
Gestures to commands: the grammar in docs/gestures.md (approved 2026-12-08).

	1 finger   units          2 fingers  camera and groups
	3 fingers  production     4 fingers  game-wide

Reserved commands (fuse/split, groups cycling, macros, strikes) are listed
in the switch and land with those systems.
*/
package game

import "core:math"
import "core:math/linalg"

import "../gestures"

PICK_PTS  :: f32(22) // how close a tap must land to a unit, in points
BADGE_PTS :: f32(16) // tap radius of a group badge, in points

command :: proc(s: ^State, e: gestures.Event) {
	g := e.gesture
	ended := e.phase == .Ended
	live := e.phase == .Began || e.phase == .Changed
	stop := e.phase == .Ended || e.phase == .Cancelled

	// Tutorial: SKIP, and a tap after the last lesson goes to the menu.
	if s.mode == .Tutorial && ended && g == {1, .Tap} {
		if button_at(s, e.pos) == .Skip {
			press(s, .Skip)
			return
		}
		if tutorial_done(s) && s.outcome == .Playing && s.frame_time - s.tut.step_time > 1 {
			start(s, .Menu)
			return
		}
	}
	// Menu and pause buttons.
	if s.mode == .Menu || s.paused {
		if ended && g == {1, .Tap} {
			if b := button_at(s, e.pos); b != .None {
				press(s, b)
				return
			}
		}
		// While paused, only unpausing works.
		if s.mode == .Menu || g != {4, .Tap} do return
	}
	// After the match: a tap goes back to the menu (after a moment, so a
	// gesture already in flight doesn't skip the result).
	if s.outcome != .Playing {
		if ended && g.motion == .Tap && s.frame_time - s.end_time > 1.5 do start(s, .Menu)
		return
	}

	switch g.digits {
	case 1:
		switch g.motion {
		case .Tap:
			if ended do tap_command(s, e.pos)
		case .Swipe:
			if ended do swipe_command(s, e.start, e.pos)
		case .Encircle_Clock:
			if ended && e.after_hold do arm_inside(s, gestures.path(&s.recognizer))
			else if ended do lasso(s, gestures.path(&s.recognizer))
		case .Encircle_Counter:
			if ended do unlasso(s, gestures.path(&s.recognizer))
		case .Hold:
			if e.phase == .Began {
				s.info_unit = nearest_unit(s, pts_to_world(s, e.pos), PICK_PTS / s.camera.zoom, Team.Player)
			}
			if stop do s.info_unit = NO_UNIT
		case .None, .Pinch, .Spread, .Rotate_Clock, .Rotate_Counter:
		}

	case 2:
		switch g.motion {
		case .Swipe:
			// Live pan. A swipe that turns out to be an encircle is
			// cancelled; the camera stays where the fingers left it.
			if e.phase != .Cancelled do camera_pan(s, e.delta)
		case .Pinch, .Spread:
			if live do camera_zoom(s, e.scale_step, e.pos)
		case .Tap:
			if ended do select_on_screen(s)
		case .Hold:
			// Area select: the circle whose diameter runs between the fingers.
			if live {
				s.area = {e.pos.x, e.pos.y, e.radius}
				area_select(s, e.pos, e.radius)
			}
			if stop do s.area = {}
		case .Encircle_Counter:
			if ended do cancel_orders(s)
		case .Encircle_Clock:
			if ended do save_group(s)
		case .Rotate_Clock:
			if ended do cycle_group(s, 1)
		case .Rotate_Counter:
			if ended do cycle_group(s, -1)
		case .None:
		}

	case 3:
		// Where the three fingers land says where production happens.
		b := building_at(s, e.start)
		switch g.motion {
		case .Rotate_Clock, .Rotate_Counter:
			dir := g.motion == .Rotate_Clock ? 1 : -1
			if ended {
				if b != NO_UNIT {
					turn_dial(s, b, dir)
					show_dial(s, b)
				} else {
					toggle_stance(s)
				}
			}
		case .Tap:
			if ended && b != NO_UNIT {
				show_dial(s, b)
				if !queue_drone(s, b, s.units[b].dial) do notify(s, "can't queue: alloy or queue full")
			}
		case .Encircle_Counter:
			if ended && b != NO_UNIT do cancel_last(s, b)
		case .Swipe:
			if ended && b != NO_UNIT do s.units[b].rally = pts_to_world(s, e.pos)
		case .Hold:
			if b != NO_UNIT do dial_hold(s, e, b)
			else do placement(s, e, b)
		case .None, .Encircle_Clock, .Pinch, .Spread:
			// Fuse and split land with fusion (after the slice).
		}

	case 4:
		switch g.motion {
		case .Tap:
			if ended do s.paused = !s.paused
		case .Hold:
			if e.phase == .Began {
				s.mesh_view = true
				s.tut.mesh_viewed = true
			}
			if stop do s.mesh_view = false
		case .Pinch:
			if ended do overview(s, true)
		case .Spread:
			if ended do overview(s, false)
		case .Encircle_Counter:
			if ended do recall_all(s)
		case .None, .Swipe, .Encircle_Clock, .Rotate_Clock, .Rotate_Counter:
			// Swipe up/down: reserved for macros (after the slice).
		}
	}
}

// --- 1 finger ---------------------------------------------------------------

tap_command :: proc(s: ^State, at: [2]f32) {
	// A group badge first: it sits on top of the map.
	if grp := badge_at(s, at); grp > 0 {
		select_group(s, grp)
		return
	}
	p := pts_to_world(s, at)
	reach := PICK_PTS / s.camera.zoom
	// A tap right on a ruin, with Bumblers selected, is a harvest order even
	// when drones hover nearby (they often do: they're harvesting it).
	if pile := nearest_scrap(s, p, 0); pile != NO_FEATURE && selected_bumblers(s) > 0 && !own_unit_under(s, p) {
		harvest_command(s, pile, p)
		return
	}
	if own := nearest_unit(s, p, reach, Team.Player); own != NO_UNIT {
		// An unfinished building, with Bumblers selected: they (go back
		// and) finish it.
		if site := &s.units[own]; is_building(site.kind) && site.built < 1 && selected_bumblers(s) > 0 {
			for &u, i in s.units do if u.alive && u.selected && u.kind == .Bumbler do order_build(s, Unit_Id(i), own)
			return
		}
		select_only(s, own)
		return
	}
	if foe := nearest_unit(s, p, reach, Team.Enemy); foe != NO_UNIT && has_selection(s) {
		order_attack(s, foe)
		return
	}
	if pile := nearest_scrap(s, p, reach); pile != NO_FEATURE {
		harvest_command(s, pile, p)
		return
	}
	order_move(s, p, .Move)
}

// A ruin or scrap pile: selected Bumblers harvest it, the rest go there.
// Says why when it can't work, because a silent failure looks like a missed
// tap.
harvest_command :: proc(s: ^State, pile: Feature_Id, p: [2]f32) {
	n, harvesters := 0, 0
	for &u, i in s.units {
		if !u.alive || !u.selected || u.feral do continue
		if can_work(s, &u) {
			order_harvest(s, Unit_Id(i), pile)
			harvesters += 1
		} else {
			u.order = .Move
			u.target = NO_UNIT
			u.goal = p + formation_slot(n + 3)
		}
		n += 1
	}
	f := feature(s, pile)
	switch {
	case n == 0:
	case harvesters == 0:
		notify(s, "only Bumblers harvest")
	case signal_at(s, .Player, f.pos) < s.tuning.mesh.feral_threshold:
		notify(s, "that ruin is outside your mesh: they'll go feral")
	case nearest_own(s, .Player, .Scrapyard, f.pos) == NO_UNIT:
		notify(s, "no Scrapyard yet: they'll fill up and wait")
	}
}

selected_bumblers :: proc(s: ^State) -> int {
	n := 0
	for &u in s.units do if u.alive && u.selected && u.kind == .Bumbler && !u.feral do n += 1
	return n
}

// An own unit's body (not just its tap reach) covers `p`.
own_unit_under :: proc(s: ^State, p: [2]f32) -> bool {
	return nearest_unit(s, p, 0, Team.Player) != NO_UNIT
}

// A swipe that starts on the selection: attack-move to where it ends.
swipe_command :: proc(s: ^State, from, to: [2]f32) {
	reach := PICK_PTS / s.camera.zoom
	p := pts_to_world(s, from)
	for &u in s.units {
		if !u.alive || !u.selected do continue
		if linalg.distance(u.pos, p) <= reach + stats(&s.tuning, u.kind).size {
			order_move(s, pts_to_world(s, to), .Attack_Move)
			return
		}
	}
}

// Encircle clockwise. Own drones inside: select them (enemies inside are
// ignored). No own drones inside: the selection attacks the enemies inside.
lasso :: proc(s: ^State, path: []gestures.Vec2) {
	own_inside := false
	for &u in s.units {
		if selectable(&u) && inside_path(s, path, u.pos) {
			own_inside = true
			break
		}
	}
	if own_inside {
		for &u in s.units do u.selected = selectable(&u) && inside_path(s, path, u.pos)
		s.tut.lassos += 1
		return
	}
	// Focus fire: the enemy inside nearest the loop's middle becomes
	// everyone's target. (Armed Bumblers detonating on it lands with combat.)
	if len(path) == 0 do return
	mid: gestures.Vec2
	for p in path do mid += p
	mid = pts_to_world(s, mid / f32(len(path)))
	best := NO_UNIT
	best_d: f32 = 1e9
	for &u, i in s.units {
		if !u.alive || u.team != .Enemy || !inside_path(s, path, u.pos) do continue
		if d := linalg.distance(u.pos, mid); d < best_d {
			best_d = d
			best = Unit_Id(i)
		}
	}
	if best == NO_UNIT do return
	// Armed Bumblers in the selection strike it one sting at a time;
	// everyone else focus-fires.
	strikers := make([dynamic]Unit_Id, context.temp_allocator)
	for &u, i in s.units {
		if !u.alive || !u.selected || u.feral do continue
		if u.kind == .Bumbler && u.armed do append(&strikers, Unit_Id(i))
		else if u.kind != .Bumbler {
			u.order = .Attack
			u.target = best
		}
	}
	order_strike(s, strikers[:], best)
}

// Encircle counter-clockwise: deselect own drones inside, nothing else.
unlasso :: proc(s: ^State, path: []gestures.Vec2) {
	for &u in s.units do if u.selected && inside_path(s, path, u.pos) do u.selected = false
}

inside_path :: proc(s: ^State, path: []gestures.Vec2, p: [2]f32) -> bool {
	q := (p - s.camera.center) * s.camera.zoom + screen_pts(s) / 2
	return gestures.inside(path, q)
}

selectable :: proc(u: ^Unit) -> bool {
	return u.alive && u.team == .Player && !is_building(u.kind) && !u.feral
}

has_selection :: proc(s: ^State) -> bool {
	for &u in s.units do if u.selected do return true
	return false
}

select_only :: proc(s: ^State, id: Unit_Id) {
	for &u in s.units do u.selected = false
	u := unit(s, id)
	if u != nil && selectable(u) do u.selected = true
}

// Send the selection to `p`, spread out in rings so they don't all aim at
// one point.
order_move :: proc(s: ^State, p: [2]f32, order: Order) {
	n := 0
	for &u in s.units {
		if !u.alive || !u.selected || u.feral do continue
		disarm(&u)
		u.order = order
		u.target = NO_UNIT
		u.goal = p + formation_slot(n)
		n += 1
	}
}

order_attack :: proc(s: ^State, target: Unit_Id) {
	for &u in s.units {
		if !u.alive || !u.selected || u.feral || u.kind == .Bumbler do continue
		u.order = .Attack
		u.target = target
	}
}

formation_slot :: proc(i: int) -> [2]f32 {
	if i == 0 do return {}
	ring := 1
	first := 1
	for i >= first + ring * 6 {
		first += ring * 6
		ring += 1
	}
	k := i - first
	a := f32(k) / f32(ring * 6) * math.TAU
	return f32(ring) * 1.3 * [2]f32{math.cos(a), math.sin(a)}
}

// --- 2 fingers ---------------------------------------------------------------

select_on_screen :: proc(s: ^State) {
	scr := screen_pts(s)
	for &u in s.units {
		if !selectable(&u) {
			u.selected = false
			continue
		}
		p := (u.pos - s.camera.center) * s.camera.zoom + scr / 2
		u.selected = p.x >= 0 && p.y >= 0 && p.x <= scr.x && p.y <= scr.y
	}
}

area_select :: proc(s: ^State, at: [2]f32, radius_pts: f32) {
	c := pts_to_world(s, at)
	rad := radius_pts / s.camera.zoom
	for &u in s.units do u.selected = selectable(&u) && linalg.distance(u.pos, c) <= rad
}

cancel_orders :: proc(s: ^State) {
	for &u in s.units {
		if !u.alive || !u.selected || u.feral do continue
		u.order = .None
		u.target = NO_UNIT
		u.goal = u.pos
	}
}

// The selection becomes a new group, taking the lowest free number. A drone
// is in one group at a time, so it leaves its old one.
save_group :: proc(s: ^State) {
	if !has_selection(s) do return
	used: [MAX_GROUPS + 1]bool
	for &u in s.units do if u.alive && !u.selected do used[u.group] = true
	grp := 0
	for gi in 1 ..= MAX_GROUPS do if !used[gi] {
		grp = gi
		break
	}
	if grp == 0 do return // all nine in use
	for &u in s.units do if u.alive && u.selected do u.group = grp
}

select_group :: proc(s: ^State, grp: int) {
	for &u in s.units do u.selected = selectable(&u) && u.group == grp
}

current_group :: proc(s: ^State) -> int {
	for &u in s.units do if u.alive && u.selected && u.group > 0 do return u.group
	return 0
}

// Select the next (or previous) group that has drones; pan to it only if
// it's off screen.
cycle_group :: proc(s: ^State, dir: int) {
	have: [MAX_GROUPS + 1]bool
	for &u in s.units do if selectable(&u) && u.group > 0 do have[u.group] = true
	g := current_group(s)
	for _ in 0 ..< MAX_GROUPS {
		g = (g - 1 + dir + MAX_GROUPS) %% MAX_GROUPS + 1
		if have[g] {
			select_group(s, g)
			c, _ := group_center(s, g)
			if !on_screen(s, c) do s.camera.center = c
			return
		}
	}
}

group_center :: proc(s: ^State, grp: int) -> (center: [2]f32, extent: f32) {
	n := 0
	for &u in s.units do if selectable(&u) && u.group == grp {
		center += u.pos
		n += 1
	}
	if n == 0 do return
	center /= f32(n)
	for &u in s.units do if selectable(&u) && u.group == grp do extent = max(extent, linalg.distance(u.pos, center))
	return
}

// Where a group's badge sits, in points: the NE edge of its cluster.
badge_pos :: proc(s: ^State, grp: int) -> (pos: [2]f32, ok: bool) {
	c, ext := group_center(s, grp)
	if c == {} do return
	world := c + (ext + 1.2) * [2]f32{0.7071, -0.7071}
	return (world - s.camera.center) * s.camera.zoom + screen_pts(s) / 2, true
}

badge_at :: proc(s: ^State, at: [2]f32) -> int {
	for grp in 1 ..= MAX_GROUPS {
		p, ok := badge_pos(s, grp)
		if ok && linalg.distance(p, at) <= BADGE_PTS do return grp
	}
	return 0
}

on_screen :: proc(s: ^State, p: [2]f32) -> bool {
	q := (p - s.camera.center) * s.camera.zoom + screen_pts(s) / 2
	scr := screen_pts(s)
	return q.x >= 0 && q.y >= 0 && q.x <= scr.x && q.y <= scr.y
}

// --- 3 fingers ---------------------------------------------------------------

// The player's HQ or Factory under a 3-finger gesture (its starting
// centroid), or NO_UNIT. Three fingers are wide, so the reach is too.
building_at :: proc(s: ^State, at: [2]f32) -> Unit_Id {
	// Only production buildings compete: drones waiting at the rally point
	// right beside a Factory used to win the pick and swallow the gesture.
	p := pts_to_world(s, at)
	best := NO_UNIT
	best_d := 2 * PICK_PTS / s.camera.zoom
	for &u, i in s.units {
		if !u.alive || u.team != .Player || (u.kind != .HQ && u.kind != .Factory) do continue
		if d := linalg.distance(u.pos, p) - stats(&s.tuning, u.kind).size; d <= best_d {
			best_d = d
			best = Unit_Id(i)
		}
	}
	return best
}

// Three fingers held on an HQ or Factory, then twisted: the dial follows
// the twist live (a step per 40 degrees, like the building ghost), shown
// in the picker strip; lifting keeps it.
dial_hold :: proc(s: ^State, e: gestures.Event, b: Unit_Id) {
	u := unit(s, b)
	if u == nil do return
	if e.phase == .Began do s.dial_base = u.dial
	if e.phase == .Began || e.phase == .Changed {
		steps := int(math.floor(e.rotation / math.to_radians(f32(40)) + 0.5))
		u.dial = s.dial_base
		for _ in 0 ..< abs(steps) do turn_dial(s, b, steps > 0 ? 1 : -1)
		show_dial(s, b)
	}
}

PLACEABLE :: [3]Kind{.Tower, .Factory, .Scrapyard}

// Three fingers held on open ground: a building ghost follows the fingers;
// turning them picks Tower / Factory / Scrapyard; lifting places it (the
// selected Bumblers build it, or the nearest one). Lifting near a screen
// edge cancels.
placement :: proc(s: ^State, e: gestures.Event, on_building: Unit_Id) {
	if on_building != NO_UNIT do return
	switch e.phase {
	case .Began, .Changed:
		if e.phase == .Began do s.place_kind = .Tower
		s.placing = true
		s.place_at = e.pos
		steps := int(math.floor(e.rotation / math.to_radians(f32(40)) + 0.5))
		kinds := PLACEABLE
		s.place_kind = kinds[((steps % 3) + 3) % 3]
	case .Ended:
		s.placing = false
		scr := screen_pts(s)
		EDGE :: 30
		if e.pos.x < EDGE || e.pos.y < EDGE || e.pos.x > scr.x - EDGE || e.pos.y > scr.y - EDGE do return
		builders := make([dynamic]Unit_Id, context.temp_allocator)
		for &u, i in s.units do if u.alive && u.selected && u.kind == .Bumbler && !u.feral do append(&builders, Unit_Id(i))
		_, err := place_building(s, .Player, s.place_kind, pts_to_world(s, e.pos), builders[:])
		switch err {
		case .None:           sound(s, .Placed)
		case .No_Alloy:       notify(s, "not enough alloy")
		case .No_Signal:      notify(s, "outside your mesh")
		case .Blocked:        notify(s, "blocked")
		case .No_Builder:     notify(s, "no Bumbler to build it")
		case .Not_A_Building: 
		}
	case .Cancelled:
		s.placing = false
	}
}

// Show a building's dial in the picker strip for a moment (the fingers
// that turned it cover the building).
show_dial :: proc(s: ^State, b: Unit_Id) {
	s.dial_shown = b
	s.dial_until = s.frame_time + 2.5
}

notify :: proc(s: ^State, msg: cstring) {
	s.notice = msg
	s.notice_at = s.frame_time
}

// Hold, then loop around your own Bumblers: arm them.
arm_inside :: proc(s: ^State, path: []gestures.Vec2) {
	n := 0
	for &u, i in s.units {
		if u.alive && u.team == .Player && u.kind == .Bumbler && !u.feral && inside_path(s, path, u.pos) {
			if arm(s, Unit_Id(i)) do n += 1
		}
	}
	if n == 0 do notify(s, s.tuning.combat.always_armed ? "Bumblers are always armed" : "nothing to arm (or no alloy)")
}

over_own_building :: proc(s: ^State, at: [2]f32, kind: Kind) -> bool {
	id := nearest_unit(s, pts_to_world(s, at), PICK_PTS / s.camera.zoom, Team.Player)
	u := unit(s, id)
	return u != nil && u.kind == kind
}

// Fire at will <-> Hold fire, for the whole selection. Mixed selections all
// go to Hold fire first.
toggle_stance :: proc(s: ^State) {
	all_hold := true
	any_sel := false
	for &u in s.units do if u.alive && u.selected {
		any_sel = true
		if u.stance != .Hold_Fire do all_hold = false
	}
	if !any_sel do return
	next: Stance = all_hold ? .Fire_At_Will : .Hold_Fire
	for &u in s.units do if u.alive && u.selected do u.stance = next
}

// --- 4 fingers ---------------------------------------------------------------

overview :: proc(s: ^State, on: bool) {
	if on == s.overview do return
	s.overview = on
	if on {
		s.saved_camera = s.camera
		scr := screen_pts(s)
		s.camera.center = s.map_size / 2
		s.camera.zoom = clamp(min(scr.x / s.map_size.x, scr.y / s.map_size.y) * 0.95, 0.5, ZOOM_MAX)
	} else {
		s.camera = s.saved_camera
	}
}

recall_all :: proc(s: ^State) {
	hq := unit(s, s.hq[.Player])
	if hq == nil do return
	n := 0
	for &u in s.units {
		if !selectable(&u) do continue
		u.order = .Move
		u.target = NO_UNIT
		u.goal = hq.pos + formation_slot(n + 7) // ring around the HQ, not on it
		n += 1
	}
}
