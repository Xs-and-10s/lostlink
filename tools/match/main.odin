/*
Plays a whole match headless with the utility AI on both sides and prints a
timeline: alloy, army, strategies, hack progress, and how it ended. For
sanity-checking the slice's economy and pacing without a phone. Balance is
tuned on the device; this only says whether a match can end, and when.

	odin run tools/match -- [minutes] [every_s]
*/
package match

import "core:fmt"
import "core:os"
import "core:strconv"

import game "../../src/game"

main :: proc() {
	minutes := 15.0
	every := 30.0
	if len(os.args) > 1 do minutes, _ = strconv.parse_f64(os.args[1])
	if len(os.args) > 2 do every, _ = strconv.parse_f64(os.args[2])

	s := new(game.State)
	game.init(s)
	s.ai_teams = {.Player, .Enemy}

	DT :: 1.0 / 30.0
	next := 0.0
	t := 0.0
	for ; t < minutes * 60; t += DT {
		game.update(s, DT, t)
		if t >= next {
			report(s, t)
			next += every
		}
		if s.outcome != .Playing do break
	}
	report(s, t)
	if s.outcome == .Playing {
		fmt.printfln("no result after %.0f min", minutes)
	} else {
		fmt.printfln("%v wins by %v at %d:%02d", s.winner, s.outcome, int(t) / 60, int(t) % 60)
	}
}

report :: proc(s: ^game.State, t: f64) {
	for team in game.Team {
		fmt.printfln("%2d:%02d %-6v alloy %4d  bum %2d wasp %2d relay %d  tower %d fac %d yard %d  feral %2d  hack %4.1f  %v",
			int(t) / 60, int(t) % 60, team, int(s.alloy[team]),
			game.count_units(s, team, .Bumbler), game.count_units(s, team, .Wasp), game.count_units(s, team, .Relay),
			game.count_units(s, team, .Tower), game.count_units(s, team, .Factory), game.count_units(s, team, .Scrapyard),
			ferals(s, team), s.hack[team], s.ai[team].strategy)
	}
}

ferals :: proc(s: ^game.State, team: game.Team) -> int {
	n := 0
	for &u in s.units do if u.alive && u.team == team && u.feral do n += 1
	return n
}
