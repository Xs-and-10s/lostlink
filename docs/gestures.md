# Gestures — proposed grammar (for Mark's review)

Status: **approved by Mark, 2026-12-08**, including the answers in §6.
Wired in `src/game/commands.odin`: everything here except the commands whose
systems don't exist yet (production and building placement, arming and
detonating Bumblers, harvesting, strikes, fuse/split, macros), which land
with those systems.

## 1. The grammar

**Finger count picks the kind of command. Motion picks the command.**

| Fingers | Kind |
|---|---|
| 1 | **Units**: select, move, attack, harvest, build orders |
| 2 | **Camera and groups**: pan, zoom, area select, groups, cancel |
| 3 | **Production**: factories, building placement, fusion |
| 4 | **Game-wide**: pause, mesh view, map overview, recall |

Each motion keeps one meaning across finger counts:

| Motion | Meaning everywhere |
|---|---|
| **Tap** | *Pick*: the thing under the fingers, or "do it here" |
| **Hold** | *Show / prepare*: reveal info or start a placement, never commit anything by itself |
| **Swipe** | *Send / move* in that direction |
| **Encircle clockwise** | *Gather / include*: select, assign, commit to what's inside |
| **Encircle counter-clockwise** | *Release / undo*: deselect, cancel, call back |
| **Pinch** | *Draw together*: zoom out, fuse |
| **Spread** | *Pull apart*: zoom in, split |
| **Rotate** | *Turn a dial*: cycle through choices |

Names are `<Count>Digit<Motion>`, e.g. `OneDigitTap`, `TwoDigitEncircleCounter`,
`ThreeDigitSpread`, `FourDigitHold`. Rotate and encircle come in `Clock` and
`Counter` versions (`ThreeDigitRotateClock`).

**Deliberate gestures** (rule from design.md §0): anything that spends a
limited resource or can't be taken back (detonating Bumblers, strike
charges) must be an encircle that closes a full loop around the target, never
a tap, plain swipe or hold. A plain hold only ever *shows* something.

## 2. Proposed mapping (vertical slice first)

★ = needed for the vertical slice. The rest is reserved so the grammar has
room for it.

### 1 finger — units

| Gesture | Command |
|---|---|
| ★ `OneDigitTap` on own drone/building | Select it (replaces the selection) |
| ★ `OneDigitTap` on ground, with a selection | Move there |
| ★ `OneDigitTap` on enemy, with a selection | Attack it |
| ★ `OneDigitTap` on ruin, with Bumblers selected | Harvest it |
| ★ `OneDigitSwipe` starting on the selection | Attack-move along the swipe: fly that way and fight anything met |
| ★ `OneDigitEncircleClock` around own drones | Lasso: select everything inside |
| `OneDigitEncircleCounter` around own drones | Remove those from the selection |
| ★ `OneDigitEncircleClock` around an enemy, with **armed** Bumblers selected | **Detonate**: Bumblers dive on it (deliberate: a full loop) |
| ★ `OneDigitHold` on own drone or building | Info card (HP, signal %, queue) while held |
| ★ `OneDigitHold` on own Bumblers, then `OneDigitEncircleClock` around them | **Arm** them (costs a little; visible to the enemy). Hold alone only shows the arm cost |

### 2 fingers — camera and groups

| Gesture | Command |
|---|---|
| ★ `TwoDigitSwipe` | Pan the camera (live, follows the fingers) |
| ★ `TwoDigitPinch` / `TwoDigitSpread` | Zoom out / in (live) |
| ★ `TwoDigitHold` (≥ 0.3 s) | Area select: the circle whose diameter runs between the fingers (from the old notes) |
| `TwoDigitTap` | Select every combat drone on screen |
| ★ `TwoDigitEncircleCounter` | Cancel the selection's orders (old notes) |
| `TwoDigitEncircleClock` | Save the selection as a group |
| `TwoDigitRotateClock` / `Counter` | Cycle to the next / previous group, camera follows |

### 3 fingers — production

Where the three fingers land says *where* production happens.

| Gesture | Command |
|---|---|
| ★ `ThreeDigitRotateClock` / `Counter` on a Factory | Turn its dial: Bumbler → Wasp → Relay (one step per twist) |
| ★ `ThreeDigitHold` on a Factory, then twist | The dial follows the twist live, a step per 40°, shown at the top of the screen; lift to keep it (added after Mark's playtest, same as the building ghost) |
| ★ `ThreeDigitTap` on a Factory | Queue one of the drone on its dial |
| ★ `ThreeDigitEncircleCounter` on a Factory | Cancel the last queued drone (refund) |
| ★ `ThreeDigitSwipe` from a Factory | Set its rally point |
| ★ `ThreeDigitHold` on open ground | Show a building ghost; rotate while holding picks Tower / Factory / Scrapyard; lift to place (nearest Bumblers build it); slide off-screen to cancel |
| `ThreeDigitPinch` on a selection | Fuse (2 Bumblers → Foreman, 3 → Juggernaut) |
| `ThreeDigitSpread` on a fused drone | Split it |

### 4 fingers — game-wide

| Gesture | Command |
|---|---|
| ★ `FourDigitTap` | Pause / menu |
| ★ `FourDigitHold` | Mesh view while held: signal % on every node, feral drones highlighted |
| `FourDigitPinch` / `FourDigitSpread` | Whole-map overview / back |
| `FourDigitEncircleCounter` | Recall everything to HQ (the old 3-finger recall; SOS-in-Morse easter egg stays) |

### Strike charges (later)

Precision strike and carpet bomb are not in the slice. Proposal so the
grammar has room: **`OneDigitEncircleClock` around a point with the Hangar or
Launcher selected** (strike there), and for a carpet run, encircle the start
then swipe the line before lifting. Both are full loops, never a plain swipe
or 1 s hold as in the old notes.

## 3. Timing windows (placeholders, tuned on device)

All in `tuning.json5`. Distances are in points (1 pt ≈ 2–3 pixels).

| Window | Value | Meaning |
|---|---|---|
| Chord window | 80 ms | Fingers landing this close together count as one gesture |
| Count lock | first motion, or 150 ms | After this, more fingers don't change the count |
| Tap | ≤ 250 ms, ≤ 10 pt drift | Down and up |
| Hold | ≥ 400 ms, ≤ 10 pt drift | Feedback ring starts filling at 150 ms |
| Swipe | ≥ 24 pt, fingers moving the same way | |
| Encircle | ≥ 300° of turning, path roughly closes | Arc draws as you go |
| Pinch / spread | spread changes ≥ 25% | Live gestures (zoom) start at 8% |
| Rotate | ≥ 30° turn, spread within ±15% | |
| Lift grace | 60 ms | Fingers lifting this close together end one gesture, not several |

**Early feedback**, all on the debug overlay and the HUD: the moment the
count locks, a ring shows the finger count; holds fill a ring; encircles draw
their arc; rotate shows the dial turning; a light haptic tick when a gesture
is recognized, a firmer one when a deliberate one commits.

## 4. iOS system gestures

| System gesture | What we do |
|---|---|
| Home indicator swipe up, Control Center / Notification Center from the top edges | **Checked on Mark's iPhone (2026-12-08):** works. iOS still shows a small arrow tab on the first edge swipe; that tab *is* the deferral (it means "swipe again to leave") and apps can't hide it. Deferred: the first edge swipe reaches the game, only a second one leaves it (`SDL_HINT_IOS_HIDE_HOME_INDICATOR=2`). Still, no command needs a swipe that *starts* at an edge, and HUD stays out of a ~20 pt edge margin. |
| Three-finger swipe (undo/redo), three-finger pinch (copy/paste), three-finger double-tap (edit menu) | Turned off for our view (getter override in `ios/platform.m`). **Checked on Mark's iPhone (2026-12-08): three-finger gestures reach the game.** |
| Zoom accessibility: three-finger double-tap | Can't be overridden if the player turned Zoom on. We use no three-finger double-tap. |
| VoiceOver, AssistiveTouch | Change all touch input; out of scope for the slice. |
| iPad: four/five-finger multitasking gestures | System-level on iPad, only the player can turn them off. iPhone has none. 4-finger gestures may misfire on iPad. |
| Reachability (swipe down on the bottom edge) | Off by default; deferred like the other edges. |

## 5. Concerns to decide

1. **Hands. Settled by device test (2026-12-08):** Mark held the phone in
   one hand (thumb and finger on the short edges, middle finger behind) and
   did every gesture with the other. Keep the frequent commands at one or two
   fingers anyway, since that grip tires over a 10-minute match.
2. **Pinch now zooms (2 fingers)**; the old notes used a 2-finger pinch to
   fuse. Fuse moves to 3 fingers (production).
3. **Arm Bumblers = hold, then encircle.** Two steps feel deliberate, but you
   may prefer arming as production (3 fingers). Your call.
4. **Desktop testing.** A mouse is one finger. The desktop build will fake
   2–4 fingers from the mouse with number keys, and the recorded-sequence
   tests cover the rest; real multi-touch needs the phone.

## 6. Review round 1 (2026-12-08): approved

1. **Mixed lasso** (`OneDigitEncircleClock` around friends and foes): it
   selects only your own drones inside; enemies inside are ignored. With
   *no* own drones inside, it targets the enemies inside: the selection
   focus-fires them, or, if armed Bumblers are selected, they detonate on
   them. A loop never selects and attacks at once.
2. **Reverse lasso** (`OneDigitEncircleCounter`): deselects your own drones
   inside, nothing else. Cancelling orders stays `TwoDigitEncircleCounter`,
   for the whole selection.
3. **Groups:** a drone is in one group at a time (assigning moves it). Each
   group shows one small numbered badge at the NE edge of its cluster;
   `OneDigitTap` on a badge selects the group without moving the camera.
   `TwoDigitRotate` still cycles groups and only pans if the group is off
   screen. One badge, not four corner handles, to keep the map readable.
4. **Fire at will:** a stance dial. `ThreeDigitRotate` on your own selected
   drones (not on a Factory, where it turns the build dial) cycles
   *Fire at will* (default) and *Hold fire*. Feral drones always fire at will.
5. **Macros** (4-finger swipe up to record, down to play, then a 3-tap code):
   viable with the recognizer as it is, but after the slice. If we do it, the
   code should be ordered (1-2-3 is not 3-2-1: 64 codes) rather than summed
   (only 10 sums, and many collisions). `FourDigitSwipe` up/down stays
   reserved for it.
