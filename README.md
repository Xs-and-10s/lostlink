# Lost Link

*Drone War RTS.* A mobile 1v1 real-time strategy game where both armies are
airborne drones held together by a signal mesh. Odin + SDL3, iOS first,
Android later.

- Game design: [docs/design.md](docs/design.md) (Section 0, "Decisions", overrides the rest)
- TestFlight: [docs/testflight.md](docs/testflight.md)

The infrastructure (SDL main callbacks, entry points, build scripts,
XcodeGen project, playtest settings file, headless screenshot tool) is
copied from Tiny Monopole, with its gameplay, levels, audio and art left out.

## Layout

| Path                       | What                                                                      |
|----------------------------|---------------------------------------------------------------------------|
| `src/app.odin`             | SDL3 main callbacks: init, iterate, event, quit. Lifecycle and input.     |
| `src/entry.odin`           | Entry points: Odin `main` on desktop, exported `lostlink_main` on iOS.    |
| `src/platform.odin`        | Platform hooks: haptics and system-gesture opt-outs (iOS via `ios/platform.m`). |
| `src/audio.odin`           | Temporary sound effects, synthesized at start-up (no asset files).        |
| `src/desktop_touch.odin`   | Desktop only: fake 1–4 fingers, pinch and rotate from the mouse.          |
| `src/gestures/`            | The gesture recognizer: touches in, named gestures out. No SDL.           |
| `src/game/game.odin`       | The central game state and the fixed-tick clock.                          |
| `src/game/input.odin`      | Touches through the recognizer, gesture log, haptics.                     |
| `src/game/commands.odin`   | Gestures to commands: the approved grammar.                               |
| `src/game/hud.odin`        | Group badges, info card, area circle, pause banner.                       |
| `src/game/overlay.odin`    | The touch and gesture debug overlay.                                      |
| `src/game/units.odin`      | Units: one fixed pool of drones and buildings, plain data.                |
| `src/game/mesh.odin`       | The Mesh: signal propagation, who goes feral.                             |
| `src/game/economy.odin`    | Harvesting, delivery, construction, production queues.                   |
| `src/game/combat.odin`     | Targeting, hitscan fire, Bumbler arming and blasts.                       |
| `src/game/victory.odin`    | Hack and destroy win conditions; defection.                               |
| `src/game/ai.odin`         | Utility AI commander (either team).                                       |
| `src/game/effects.odin`    | Short-lived visual effects (tracers, blasts).                             |
| `src/game/menu.odin`       | Main menu (TUTORIAL / MATCH) over an AI-vs-AI backdrop; modes.            |
| `src/game/tutorial.odin`   | The ten-lesson tutorial: its map, steps, markers, SKIP.                   |
| `src/game/building_draw.odin` | HQ, Tower, Factory, Scrapyard drawn with detail; sites get scaffolding. |
| `src/game/ruin_draw.odin`  | Ruins drawn as wrecked buildings with salvage; pulse when harvestable.    |
| `src/game/ghost.odin`      | The tutorial's ghost hand: each step's gesture acted out on a loop.       |
| `src/game/sound.odin`      | Sound cues the game raises; `src/audio.odin` plays them.                  |
| `src/game/match.odin`      | The vertical-slice map and starting forces.                               |
| `src/game/feral.odin`      | Feral instincts: hold, fight, or fly back into signal.                    |
| `src/game/movement.odin`   | Steering toward goals, separation.                                        |
| `src/game/camera.odin`     | Camera pan and zoom; map units ↔ points ↔ pixels.                         |
| `src/game/world_draw.odin` | The map, lightning-line mesh, units.                                      |
| `src/game/sandbox.odin`    | The Mesh sandbox setup: a few drones each side on an empty map.           |
| `src/game/tuning.odin`     | `Tuning`: every gameplay number, overridden by `tuning.json5`.            |
| `src/game/settings.odin`   | Playtest settings, from `playtest.json5`.                                 |
| `src/game/draw.odin`       | Rendering.                                                                |
| `tuning.json5`             | All balance numbers (placeholders until device playtests).                |
| `playtest.json5`           | Feel and debug knobs (touch overlay, haptics).                            |
| `tests/sim/`               | Headless tests of the clock: each system runs at its own rate.            |
| `tests/gestures/`          | The recognizer, driven by synthetic touch sequences.                      |
| `tests/mesh/`              | Signal values, feral drones, coming home, cut links.                      |
| `tests/commands/`          | Gestures to commands end to end, on the sandbox.                          |
| `tests/slice/`             | Economy, combat, both wins, AI vs AI, the menu, the tutorial.             |
| `tools/match/`             | Headless AI-vs-AI match with a printed timeline.                          |
| `tools/shot/`              | Renders a frame headless to BMP (offscreen SDL, software renderer).       |
| `ios/project.yml`          | XcodeGen spec for the iOS app target.                                     |
| `ios/main.c`               | Three-line C `main` that calls into the Odin library.                     |
| `ios/platform.m`           | Core Haptics, and turning off iOS's three-finger editing gestures.        |
| `scripts/run_desktop.sh`   | Build and run on macOS/Linux.                                             |
| `scripts/build_ios_lib.sh` | Build `liblostlink.a` for device or simulator. Xcode runs it.             |
| `scripts/fetch_sdl_ios.sh` | Download `SDL3.xcframework` into `vendor/` (iOS, and macOS desktop).      |

## How it fits together

SDL3's **main callbacks** own the loop (`SDL_AppInit/Iterate/Event/Quit`).

- **Desktop:** Odin builds a normal executable; `main` calls
  `sdl.EnterAppMainCallbacks`. Mouse clicks become finger events
  (`SDL_HINT_MOUSE_TOUCH_EVENTS`), so desktop runs the phone's input path.
- **iOS:** Odin builds a static library (`-build-mode:static
  -no-entry-point`). Xcode links it with `SDL3.xcframework`. `ios/main.c`
  calls the exported `lostlink_main`, which starts the Odin runtime, then
  `SDL_RunApp` → `UIApplicationMain` → `SDL_EnterAppMainCallbacks`.
- **Orientation:** landscape, either way up.
- **System gestures:** every screen edge defers its system gesture
  (`SDL_HINT_IOS_HIDE_HOME_INDICATOR=2`), so the first edge swipe reaches
  the game and only a second one goes home or opens Control Center.
  `ios/platform.m` turns off the three-finger undo/redo/copy/paste gestures.

**Simulation clock.** The sim runs in fixed ticks (`sim_hz`, 30). Movement
runs every tick, mesh and combat about every 3rd (10 Hz), the enemy
commander every 2 s. Rendering runs every frame. All rates are in
`tuning.json5`.

## Requirements

| Tool     | Version                                       |
|----------|-----------------------------------------------|
| Odin     | `dev-2026-12` or newer (the new-ABI release)  |
| SDL3     | 3.4.20 (matches `vendor:sdl3` in dev-2026-12) |
| Xcode    | 26 or newer (needed for TestFlight uploads)   |
| XcodeGen | any recent (`brew install xcodegen`)          |
| iOS min  | 17.4                                          |
| Mac      | Apple Silicon (x86_64 simulators are excluded) |

## Desktop (fast iteration)

```sh
scripts/fetch_sdl_ios.sh          # once, macOS: SDL3.xcframework into vendor/
scripts/run_desktop.sh            # debug build + run
scripts/run_desktop.sh release    # optimized
```

Controls follow [docs/gestures.md](docs/gestures.md) (`src/game/commands.odin`).
`playtest.json5` picks where to start: `"menu"` (TUTORIAL or MATCH; the
pause screen and the end banner lead back to it), or straight into
`"match"`, `"tutorial"` or `"sandbox"`. In a match: tap a ruin with Bumblers selected to
harvest; on the HQ or a Factory, three-finger rotate turns its dial and
three-finger tap queues a drone;
three-finger hold on open ground for a placement ghost (rotate to change
building); hold then loop round Bumblers to arm them. Tap after the end
banner for the menu. In the Mesh sandbox, fly a drone out of signal to watch it go feral and
come home. Four-finger hold shows every node's signal and link range.

Mouse as fingers: drag is one finger. Hold `2`, `3` or `4` while pressing
the button for that many fingers in a ring around the cursor. While
dragging, `Shift` + up/down pinches or spreads the ring and `Ctrl` +
left/right turns it. `F1` toggles the gesture overlay, `Esc` quits.

## Tests and tools

```sh
odin test tests/sim                                  # no window
odin test tests/gestures                             # no SDL at all
odin test tests/mesh
odin test tests/commands
odin test tests/slice
odin run tools/match -o:speed -- 40 120            # AI vs AI: max minutes, report every N s
HOLD=0.3 odin run tools/shot -debug -- /tmp/f.bmp 2556x1179 1.0 "1000:500,1150:560,1050:680"
```

## iOS

**Simulator**

```sh
scripts/fetch_sdl_ios.sh                     # once: vendor/SDL3.xcframework
scripts/build_ios_lib.sh iphonesimulator     # optional: check the Odin side alone
cd ios && xcodegen generate && open LostLink.xcodeproj
```

Pick an iPhone simulator and press Run. The simulator only does one finger
(two with Option held), so multi-finger gestures need a phone.

**iPhone**

1. `ios/project.yml` has the same `DEVELOPMENT_TEAM` as Tiny Monopole and
   the bundle id `com.xsand10s.lostlink`.
2. `cd ios && xcodegen generate`, then open the project.
3. Pick the phone as the run destination and press Run.

Re-run `xcodegen generate` after editing `project.yml`. Xcode doesn't see
your shell `PATH`: if the build says odin isn't found, create
`ios/local.env` (git-ignored) containing `ODIN=/path/to/odin`.

## Adding Android later

Same plan as Tiny Monopole: `IS_ANDROID` and Back (`K_AC_BACK`) are already
handled in `app.odin`. Android needs build glue only: Odin builds
`-target:linux_arm64 -subtarget:android -build-mode:shared` exporting
`SDL_main`, inside a Gradle project from SDL's `android-project` template.
