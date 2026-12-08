/*
The Mesh sandbox: an empty map with a handful of drones on each side, to
play with signal and feral drones before the real map exists.

Player (west): HQ, a Tower to the east, Bumblers and Wasps around them, and
a Relay chain reaching out. One Wasp starts past the end of the chain, so
it is feral from the first mesh tick and flies home.
Enemy (east): HQ, Tower, a few drones.
*/
package game

setup_sandbox :: proc(s: ^State) {
	s.map_size = {160, 90}
	s.camera = {center = {45, 45}, zoom = 10}

	P :: Team.Player
	spawn(s, .HQ, P, {25, 45})
	spawn(s, .Tower, P, {42, 40})
	spawn(s, .Bumbler, P, {28, 52})
	spawn(s, .Bumbler, P, {30, 54})
	spawn(s, .Bumbler, P, {22, 53})
	spawn(s, .Wasp, P, {44, 48})
	spawn(s, .Wasp, P, {46, 50})
	spawn(s, .Wasp, P, {48, 47})
	spawn(s, .Relay, P, {54, 38})
	spawn(s, .Wasp, P, {72, 30}) // out past the chain: starts feral

	E :: Team.Enemy
	spawn(s, .HQ, E, {135, 45})
	spawn(s, .Tower, E, {118, 50})
	spawn(s, .Wasp, E, {112, 44})
	spawn(s, .Wasp, E, {110, 52})
	spawn(s, .Bumbler, E, {132, 36})
	spawn(s, .Relay, E, {104, 48})
}
