# Lost Link — design doc

*Lost Link* (store subtitle: *Drone War RTS*) was previously called "Swarm Command". This document recovers its design from the old Actionlog notes.

Source: two Apple Notes, "War Game - Swarm Command" and "War Game - Swarm Command (draft)", both v0.1.0. They contain the same design. The non-highlighted note is the more complete one: it adds a central tuning file, the fusion procedure and the upgrade rules. The draft adds a short prose intro and some comments. This document restates the design in plain English. Nothing here depends on Actionlog.

Items marked **⚠** are contradictions or gaps. Items marked **✎** differ from what you said in chat. Both need a decision.

## 0.1 Vertical slice as built (2026-12-08)

Small calls made while building the slice, all easy to change:

- **Map:** 160×90 u, player HQ west at (20, 45), enemy mirrored east. Ruins near each base and a rich 800-scrap ruin in the middle; tree clusters are scenery for now (no wood yet).
- **Start:** HQ, a Scrapyard by a home ruin (Mark, 2026-12-08: harvesting works from the first trip), 3 Bumblers, 1 Wasp, 1 Relay, 200 alloy. The tutorial still starts without one, to teach it. The HQ builds Bumblers; the Factory builds Bumblers, Wasps and Relays. Queues refund on cancel.
- **Economy:** Bumblers carry 10 scrap from a ruin or shrapnel pile to a Scrapyard (or HQ), where it becomes alloy 1:1 on delivery. Dead units drop 30% of their cost as shrapnel. Buildings are paid at placement and built by Bumblers, and can only be placed where your mesh is ≥ 30%.
- **Going feral clears orders**, so a feral worker doesn't keep flying out of signal after it comes home.
- **Combat:** 10 Hz hitscan, Wasps fire while moving, stance Fire at will / Hold fire. Towers always fire. Arming a Bumbler costs 10 alloy and 3 s and pulses visibly.
- **Win:** hack (your linked drones hold the 8 u zone round the enemy HQ, uncontested, for 30 s; progress decays at half speed) → the enemy army defects; or destroy the HQ → the enemy army goes feral and you win.
- **AI:** one utility AI, usable by either team, re-planning every 2 s: keeps Bumblers harvesting reachable scrap, builds Scrapyards by scrap and Towers toward scrap it can't reach, then picks Expand / Attack / Defend / Hunt mesh / Kamikaze. It pushes only while its signal holds, with Relays leading the army. It sees the whole map (no fog yet).
- **Energy, wood, strike charges and fusion are not in the slice.**
- **Bumblers are always armed (Mark, 2026-12-08, `combat.always_armed`):** like a bee, a Bumbler is born with one sting and still works; the loop gesture spends it. Set false to bring back arming (cost and wait). Balance flag: with it on, AI-vs-AI matches ran ~16 min (13 before).
- **Bumbler strikes, one sting at a time (Mark, 2026-12-09):** looping an enemy with several armed Bumblers sends them all, but only the nearest dives. The rest escort: they hover just outside the blast (so the friendly blast can't chain-kill them) and, if the target survives, the next nearest dives, until it's dead. Then the others stop, still armed. No overkill, and a Bumbler that's shot down on the way is replaced. The AI's Kamikaze plan strikes the same way. Escorts wait out of reach of the target's own guns and of any enemy Tower covering it (Mark, 2026-12-09), at the nearest such spot on their side, up to 12 u further out; with no safe spot that close, they wait just clear of the blast.
- **Buildings are placed off buildings' signal (2026-12-08, small call after Mark's playtest):** a drone's signal no longer counts for placement, because a Tower placed off a drone went dead when the drone flew away. A building cut off from the mesh flickers amber. Tap an unfinished site with Bumblers selected to send them back to finish it.
- **Building speed scales with builders (Mark, 2026-12-09):** n Bumblers build n ^ 0.5 times as fast, capped at 2.5× (3 → ×1.7, 4 → ×2, 6+ → ×2.5); a site shows its crew's speed (e.g. "x1.7"). `economy.build_exponent`, `economy.build_max_speedup`. Before this, builders stacked in a straight line.
- **Hack speed scales with surplus (Mark, 2026-12-08):** 30 s with one drone in the ring; speed = (your linked drones − theirs) ^ 0.5, capped at 2.5× (4 drones 15 s, 6+ about 12 s). A tie pauses, an empty ring drains. `hack.speedup_exponent`, `hack.max_speedup`.
- **Temporary sound (Mark, 2026-12-08):** a few tones synthesized in code (shots, deaths, stings, placed, built, produced, feral, lesson, win/lose) until the audio pass. `playtest.json5`: `sound`, `sound_volume`.
- **Menu and tutorial (Mark, 2026-12-08):** the game opens on a menu (TUTORIAL / MATCH VS AI). The tutorial is ten lessons (camera, select and move, lasso, the Mesh and feral drones, income via a Scrapyard, reach via Towers, production, fighting, Bumbler bombs, hacking to win) on a small map with no enemy AI; each lesson tops up alloy so it can't stall, and SKIP is always there. Each step's gesture is acted out by a translucent ghost hand where it should happen, on a loop, hidden while you touch the screen.

**Balance flags (not tuned, for playtests):**

- AI-vs-AI matches end in about 13 minutes (16 with always-armed Bumblers, back to ~13 with the starting Scrapyard), longer than the 5–10 minute target.
- A side with under 50 alloy and no Bumblers can never earn again. Probably wants a free trickle or a cheap HQ Bumbler floor.
- Feral "hold" never wins a fight; feral drones mostly just die or come home.
- Two identical AIs don't end in a draw: processing order gives one side a small edge. Fine for a slice, worth knowing.
- Wasp cost (150) against scrap income makes early armies small; the middle ruin decides most AI games.

---

## 0. Decisions since the notes (2026-12-08)

These override anything below that conflicts with them.

- **All numbers are placeholders.** The game never ran on a device, so every constant below is a starting point to tune in playtests, not a balanced value.
- **Bumbler = Worker + kamikaze in one drone.** It builds and harvests, and can be spent as a bomb. Every attack with bumblers costs you workforce, which is the intended tension. To stop a one-minute rush of every bumbler, a bumbler must **arm** before it can detonate (a short delay plus a small cost), and arming is visible to the opponent. Two bumblers still fuse into a Foreman, and three still fuse into a Juggernaut. The Worker↔Attack upgrades are removed.
- **Wasp = the gun drone (SmartAttack).** **Gun drones fire while moving.** That's uncommon in RTS games as a default, though a few units in other games do it. For drones it's natural, and it makes kiting and pursuit read well. A small accuracy penalty while moving is optional.
- **DEW does both.** Against units, its beam ramps up and pierces into multiple targets. Against buildings, it **disrupts**: it slows their attack and production rate while the beam is on, then wears off. The effect doesn't stack, so ten DEWs aren't ten times the slow. Its high cost and upkeep keep it in check.
- **Economy: a war-torn map.**
  - **Ruins** (half-destroyed buildings) are harvested for **alloy**. They run out, which pushes players to expand.
  - **Shrapnel** from every fight is also alloy, so fighting feeds the economy.
  - **Trees** are harvested for **wood**, used for **stealth drones**. Wooden drones have a low radar signature, which echoes real-world wooden and cardboard drones.
  - **Energy** regenerates through the mesh: the HQ and each Tower add regeneration, so a bigger, healthier mesh means more energy.
  - **Strike charges** are built as **stockpiles** at Hangars and Launchers, costing alloy and time. There's no fixed starting supply.
  - The **Scrapyard** (formerly Siphon) turns shrapnel and ruin scrap into alloy.
- **HQ and flag are one building.**
  - Hack the enemy HQ by holding its zone for 30 s while your mesh reaches it, and the enemy army defects.
  - Destroy the HQ and the source of their mesh is gone, so the whole enemy army goes feral.
  - The separate Flagpole is removed.
- **Turrets** are a new building. Their main job is anti-missile, and they can also be turned against drones. Turrets counter Hangar and Launcher strikes.
- **Hangars launch jet drones** for recon or attack. Jets are **fire-and-forget**: you pick the path or target at launch and can't steer them mid-flight. That fits the mesh rule, since jets are too fast and far-ranging to stay in command range. Carpet bombing becomes a jet sortie, and a recon sortie reveals the map along its path. Turrets can shoot jets down.
- **Silo = Launcher.** It fires precision missiles.
- **Relays are strong links (2026-12-08):** a Relay keeps ×0.8 of the signal, like a Tower; plain drones keep ×0.6. Placeholder until playtests.
- **Towers re-broadcast (2026-12-08):** a Tower that is itself linked (≥ 30%) sends the signal on at 90% instead of passing on what it got, so a chain of Towers can cross the map. Drone and Relay hops still fade. Without it, ×0.8 per Tower put the enemy base out of reach on any map worth playing.
- **The old gestures are inspiration only.** The gesture set will be redesigned as a grammar: finger count picks what kind of command it is, and the motion picks which command. Destructive, charge-spending actions must use deliberate gestures, never a plain swipe or hold.

---

## 1. The pitch

1v1 real-time strategy with all-drone armies. The notes name **two twists** and **two win conditions**.

**Twist 1: The Mesh.** Your drones form a network. Every drone relays the command signal. Drones that fall out of signal range go **feral**: they fall back to simple autonomous behaviour. Towers amplify the signal. Expanding means *extending your nervous system*, not just claiming territory.

**Twist 2: Fusion.** Drones of the same type can merge: 3 Attack drones become 1 Juggernaut, and 2 Workers become 1 Foreman (double build speed). Fusion is meant to be reversible, with splitting costing energy. "Armies have topology, not just counts."

**Win conditions** (either one is enough):
1. **Flag Hack:** keep your drones in the enemy flag zone *while your mesh stays connected to it* for 30 s. Cut their signal and the hack stalls.
2. **Annihilation:** destroy every enemy unit and building.

Opening announcement: *"Establish mesh. Protect it. Take their flag."*

## 2. The Mesh (the signature system)

- The HQ broadcasts at 100% signal strength.
- Signal flows outward along the **strongest path** back to the HQ. Each hop multiplies strength by a factor that depends on what it passes through:
  - from a **Tower**: × 0.8
  - from a **HyperRelay**: × 0.9
  - from any other drone, including a Relay: × 0.6
- The mesh is recalculated 10 times per second, with 3 passes of strongest-neighbour propagation.
- A drone whose signal drops **below 30% goes feral**, and it returns to normal once back above 30%.
- **Feral behaviour:** every 0.5 s, the drone scores three options and picks the highest:
  - *hold position* (constant 0.3; 0.4 in the draft)
  - *fight nearest enemy* (0.5 × number of nearby enemies)
  - *return to mesh* (0.8 × how weak its signal is)

  So the further a drone drifts out of signal, the harder it tries to come home.
- **Visuals:** each node is joined to its signal source by a **jagged, flickering lightning line**, with opacity equal to signal strength. The network is visible on the map.

Worked example: 0.6 per plain hop means HQ → drone → drone → drone gives 0.6, 0.36, then 0.216, which is feral. Towers (0.8) and HyperRelays (0.9) are what make long reach possible.

**As built (2026-12-08, `src/game/mesh.odin`).** A node's signal is the best in-range neighbour's signal times the node's *own* relay factor, which is what makes the worked example come out at 0.6, 0.36, 0.216. "In range" means within the sender's link range. Strongest paths are computed exactly every mesh tick (no 3-hop cap). Link ranges for drones aren't in the notes, so these are guesses in `tuning.json5`: Bumbler and Wasp 6 u, Relay 12 u. Buildings relay at ×0.8; the Scrapyard receives but doesn't relay (range 0). Relays relay at ×0.8 (decided in §0).

**Balance note:** with the feral scores as written, *hold* (0.3) can never win: a feral drone's signal is under 0.3, so *return* scores at least 0.8 × 0.7 = 0.56. Feral drones always head home unless 2+ enemies are near. That may be what we want; flagging it.

✎ In chat you described the control zone as "the reach of towers, or a special type of drone". The notes go further: **every drone relays**, but plain drones relay poorly. The two ideas are compatible. Towers and relays are the good links, and ordinary drones are weak ones.

## 3. Resources

- **Alloy:** the build currency, 200 at the start. Gathered by Workers collecting **shrapnel**, the debris from destroyed units and buildings. Collecting requires the player to own a **Siphon**.
- **Energy:** a 0–100% pool, starting full. Every drone costs **upkeep** (% per second while active), and fusion costs a lump of energy (25% for a Juggernaut, 15% for a Foreman).
- **Strike charges:** 3 **precision strikes** and 2 **carpet bombs** at the start. Hangars and Launchers hold stockpiles of bombs and missiles.

⚠ The map comment mentions "alloy nodes between" the bases, but the only collection rule is for shrapnel. Is there map-placed alloy as well, or only the scrap economy?
⚠ How do energy, strike charges and stockpiles refill? Nothing in the notes regenerates them.
✎ You said **scrapyards** recycle drone parts. The notes call this building the **Siphon**. Same idea, different name.

## 4. Drones

Units ("u") are abstract map units. Upkeep is % of energy per second. Hack time is how long a Hacker needs to capture one.

| Drone | HP | Speed | Damage | Range | Vision | Cost | Upkeep | Hack time | Self-destruct yield | Role |
|---|---|---|---|---|---|---|---|---|---|---|
| Worker | 40 | 3.0 | – | – | 8 | 50 | 0.05 | 5 s | 10 | Builds and collects shrapnel |
| Foreman | 80 | 3.0 | – | – | 8 | 100 | 0.1 | 10 s | 20 | 2 Workers fused; double build speed |
| Attack | 80 | 4.0 | – | – | 10 | 100 | 0.1 | 5 s | 50 | **Kamikaze** by default |
| SmartAttack | 100 | 4.0 | 8 | 6 | 12 | 150 | 0.15 | 5 s | 50 | Has a gun; chooses its own tactics |
| Stealth | 60 | 5.0 | – | – | 15 | 150 | 0.2 | 5 s | 80 | Invisible scout, or a high-yield kamikaze |
| Juggernaut | 300 | 2.0 | 30 | 5 | 10 | fusion only | 0.3 | 15 s | 100 | 3 Attacks fused: slow, heavy, hard to hack |
| DEW | 100 | 3.0 | 5 | 12 | 14 | 250 | 0.4 | 5 s | 30 | Directed-energy beam that ramps up |
| Relay | 50 | 4.5 | – | – | 20 | 75 | 0.15 | 5 s | 20 | Mobile mesh node with the best vision |
| HyperRelay | 75 | 4.5 | – | – | 40 | 150 | 0.2 | 5 s | 30 | Twice the Relay's range at the same speed |
| Hacker | 70 | 3.5 | – | 8 | 12 | 200 | 0.25 | 30 s | 40 | Captures enemy units and buildings |

**Behaviours:**
- **Attack (kamikaze):** flies at its target and explodes within 0.5 u. With no target, it picks the **highest-value enemy** in this order: drone < Relay < HyperRelay < Tower < Launcher < Hangar < Factory < HQ.
- **SmartAttack** re-chooses its tactic 5 times per second:
  - below 30 HP with enemies near: **kamikaze**
  - when allies within 10 u ≥ enemies: **pursuit** (close in and fire)
  - otherwise: **kiting** (hold 6 u away and fire)
- **DEW:** damage ramps ×1.02 each tick while locked on, up to ×4. From ×3.5 the beam **pierces**, also dealing 50% damage along the line behind the target.
- **Stealth:** cloaked, but revealed for a moment after firing and whenever it's inside an enemy tower's radius.
- **Hacker:** wears down a target's "resistance" over its hack time. It can hack **several targets at once**, but its power is split evenly between them. Captured targets behave by type:
  - **Drone:** switches sides immediately.
  - **Tower or Factory:** goes dormant for 5 s, then switches sides.
  - **Hangar or Launcher:** goes **rogue**.
  - **Flagpole:** **every enemy unit defects.** "FLAG CAPTURED! Enemy forces defect!"

**Upgrades** (at a factory, costed in alloy; most need the Advanced Factory): Worker → Foreman (50), Worker → Attack (75), Attack → Worker (25), Attack → SmartAttack (100), Relay → HyperRelay (125).

✎ Your new names: **bumbler** looks like the Attack (kamikaze) drone, but you described it as "worker/kamikaze". The notes keep Worker and Attack separate and convertible both ways. **Wasp** = SmartAttack.
✎ You said the DEW "lowers buildings' attack rate". In the notes it's an anti-everything beam that ramps and pierces.
✎ You described the Juggernaut as anti-drone. The notes make it a heavy fused brawler that's hard to hack.
⚠ Fusion is called reversible, but nothing defines splitting.
⚠ Feral behaviour is defined, but rogue (hacked Hangar or Launcher) behaviour isn't.

## 5. Buildings

| Building | HP | Signal radius | Cost | Build time | Hack time | Notes |
|---|---|---|---|---|---|---|
| Factory | 400 | 8 | 200 | 15 s | 20 s | Builds Worker, Attack, Stealth, Relay |
| Advanced Factory | 600 | 10 | 400 | 25 s | 30 s | Also builds Hacker and DEW; does upgrades |
| Tower | 250 | 14 | 100 | 8 s | 15 s | Mesh anchor and light defence; reveals Stealth |
| Hangar | 300 | 10 | 250 | 20 s | 25 s | Launches carpet bombs from UAVs |
| Launcher | 300 | 10 | 250 | 20 s | 25 s | Fires precision missiles |
| Flagpole | 1000 | 6 | – | – | 60 s | The objective |
| Siphon | 150 | 0 | 75 | 5 s | 10 s | Needed to turn shrapnel into alloy |
| HQ | 2000 | 20 | – | – | 120 s | Home base and source of the mesh; "the ultimate flag" |

✎ You mentioned **silos** (= Launcher), **hangars** for jet drones doing recon or attack (the notes only use them for carpet bombs), and **turrets** for anti-missile and anti-drone defence. Turrets aren't in the notes; they're a new idea.
⚠ Is the Flagpole separate from the HQ? The notes have both, and call the HQ "the ultimate flag".

## 6. Commands and gestures (as written)

| Command | Gesture | Notes |
|---|---|---|
| Pan camera | 2-finger swipe | |
| Select one | 1-finger tap on a unit | |
| Select area | 2-finger hold ≥ 0.3 s | Selects everything in the circle whose diameter runs between the two fingers |
| Fuse selection | 2-finger pinch inward (to < 80%) | "Pinch a selection = fuse." Needs a valid recipe |
| Attack area | 3-finger hold ≥ 0.5 s | Selected drones attack the centre of the three fingers |
| Precision strike | 1-finger hold ≥ 1 s | Uses a charge |
| Carpet bomb | 1-finger swipe | Bombs along the swipe line; uses a charge |
| Assign stealth targets | 2-finger rotate of 60–120° | |
| Cancel orders | 2-finger counter-clockwise circle ≥ 270° | |
| Recall everything to HQ | 3-finger counter-clockwise circle ≥ 270° | **Easter egg:** tapping SOS in Morse code does the same |

The recognizer looked at the last 1 s of touch history. Each gesture had a priority to settle conflicts (carpet bomb highest, cancel and recall lowest).

⚠ A **plain 1-finger swipe fires a carpet bomb** and a **1-second hold fires a precision strike**. Both are very easy to trigger by accident, and both spend limited charges. I'd move them to deliberate gestures.
⚠ Cancel and Recall say "TwoDigit…"/"ThreeDigit…" but set the touch count to 1. That's probably a typo.
⚠ The precision-strike announcement says "DEW strike inbound", which mixes it up with the DEW drone.

## 7. Enemy AI

A "commander" that thinks once every 2 seconds ("commanders think slowly; drones act fast"). It scores five strategies and picks the highest:

- **expand:** rises with alloy banked
- **attack:** rises when its army is bigger than yours
- **defend:** jumps when its flag is being hacked
- **hunt mesh:** rises when your mesh is fragile ("hunts your Relays!")
- **mass kamikaze:** rises when it has a numbers advantage

## 8. Setup and map

- Map: **"twin_basins"**, with you in the south basin and the enemy in the north. Each side has an HQ and a flag, with alloy nodes in between.
- Each side starts with an HQ, 2 Workers, 1 Attack, 1 Relay, 200 alloy, 100% energy, 3 precision strikes and 2 carpet bombs.

## 9. Feel ("juice")

- Screen shake at three strengths: fusion (5), explosions (8), victory (12).
- Motion trails of 5 ghost images lasting 0.3 s.
- Flickering lightning lines for the mesh.
- On-screen announcements for key events.

## 10. Architecture ideas worth keeping

- **All tuning values in one place.** "Nothing hardcoded"; designers tune there. In Odin, this becomes one config file or struct.
- **Simulation runs at different rates per system:** combat and mesh at 10 Hz, UI at 60 Hz, enemy AI at 0.5 Hz. A fixed-tick simulation like this also suits later multiplayer.
- **One system per concern,** as in the original layout: mesh, combat, kamikaze, smart-attack, stealth, hacking, shrapnel, victory, AI and HUD.
- **One central game state** that every system reads and writes, in place of the old knowledge base.
