/*
The vertical slice map, "twin basins" turned sideways for a landscape
phone: you in the west, the AI in the east. Mirror-symmetric, so neither
side has the better ruins.

Each side starts with an HQ, 3 Bumblers, 1 Wasp, 1 Relay and start_alloy
(design.md §8 gives 2 workers, 1 attack drone, 1 relay; a third Bumbler
stands in for the worker-and-kamikaze merge). Ruins sit near each base, more
between the bases, and the richest in the middle; tree stands are scenery
until wood arrives with the Stealth drone.
*/
package game

setup_match :: proc(s: ^State) {
	s.map_size = {160, 90}
	W := s.map_size.x
	mirror :: proc(p: [2]f32, w: f32) -> [2]f32 { return {w - p.x, p.y} }

	for team in Team {
		flip := team == .Enemy
		at := proc(p: [2]f32, flip: bool, w: f32) -> [2]f32 { return flip ? [2]f32{w - p.x, p.y} : p }
		spawn(s, .HQ, team, at({20, 45}, flip, W))
		spawn(s, .Bumbler, team, at({24, 50}, flip, W))
		spawn(s, .Bumbler, team, at({25, 48}, flip, W))
		spawn(s, .Bumbler, team, at({23, 52}, flip, W))
		spawn(s, .Wasp, team, at({26, 42}, flip, W))
		spawn(s, .Relay, team, at({28, 45}, flip, W))
		// A finished Scrapyard by the southern home ruin, so harvesting
		// pays from the first trip (Mark, 2026-12-08).
		spawn(s, .Scrapyard, team, at({27, 53}, flip, W))
		s.alloy[team] = s.tuning.economy.start_alloy
	}

	RUINS :: [?][2]f32{
		{30, 58}, {33, 33},             // home ruins
		{50, 20}, {52, 70}, {58, 45},   // between
		{70, 30}, {70, 62},
	}
	for p in RUINS {
		add_feature(s, .Ruin, p, s.tuning.economy.ruin_scrap)
		add_feature(s, .Ruin, mirror(p, W), s.tuning.economy.ruin_scrap)
	}
	add_feature(s, .Ruin, {80, 45}, s.tuning.economy.ruin_scrap * 2) // the prize in the middle

	TREES :: [?][2]f32{
		{12, 15}, {15, 12}, {18, 16}, {40, 80}, {44, 83}, {38, 84},
		{64, 12}, {67, 9}, {62, 78}, {78, 15}, {76, 80},
	}
	for p in TREES {
		add_feature(s, .Tree, p, 100)
		add_feature(s, .Tree, mirror(p, W), 100)
	}

	s.camera = {center = {38, 45}, zoom = 10}
	s.ai_teams = {.Enemy}
}
