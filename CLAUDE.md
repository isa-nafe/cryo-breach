# Cryo Breach: notes for Claude

A semi-co-op sci-fi horror FPS for 3-6 players, inspired by (not copied from)
the Nemesis board game. Built in **Godot 4.7** with **GDScript**. The owner is
a solo beginner, so explain Godot concepts briefly when introducing them, and
keep changes small enough to test in one sitting.

## Source of truth

- `docs/game-design-document.md`: every game rule. If the code and this
  doc disagree, the doc wins; ask before changing a rule.
- `docs/development-plan.md`: phases, the current week's checklist and
  the networking rules.
- `docs/build-plan/README.md`: the milestone-by-milestone build plan
  with code for every phase. **Start every session there**: build the
  first unticked milestone in its index, and follow its working rules.
- `docs/art-audio-brief/`: instructions for the graphic designer and sound
  designer (asset lists, specs, tools). Update it when rules or rooms change.
- The live versions of both docs (with diagrams) are on claude.ai; these
  Markdown copies were exported on 27 Oct 2026 and may fall behind. Ask the
  owner to re-export if a rule seems out of date.

## Where we are

- **Phase 1 (M1.0-M1.3) passed the owner's checks in Godot.** Gate 1 (a
  stranger plays 15 minutes) is still open.
- **M2.1 passed the owner's checks.** `scenes/match.tscn` is the main
  scene; `scenes/main.tscn` is kept as the Phase 1 test scene with the
  Crawler (the match scene has no aliens until M2.7).
- **M2.2 (generated ship), M2.3 (interaction) and M2.4 (items and
  inventory) passed the owner's checks.**
- **M2.5 (doors) is accepted.**
- **M2.6 (loot, crates, Medbay/Armory/Generator stations) is accepted.**
  The addons/ folder is not ours (a Godot plugin the owner installed); lint
  with `git ls-files -co --exclude-standard '*.gd' | grep -v '^addons/'`.
- **M2.7 is written but untested:** `ShipState` (in `GameState`, host only),
  Pod Bay socket and 3 single-seat escape pods, launch countdown, end screen
  (pauses the game; R restarts), `TimerDirector` (temporary Crawler spawner,
  deleted in M4.1) and `match.spawn_alien`. A launched pod ends the match.
- **M2.8 (room network) is written but untested.** The ship follows the
  owner's diagram (decision D22): 21 rooms and 28 corridors, 15 shuffled
  slots, three engines. The layout comes from `tools/make_ship_layout.py`,
  which writes `scripts/data/ship_layout_data.gd`; `ShipBuilder` builds
  polygon rooms and bent corridors from it. In Phase 2 all rooms are open
  (extras are Crew Quarters). The design doc and art brief copies were
  updated: ask the owner to re-export the live design doc. Only the
  arrangement follows the diagram; names and look stay ours.
- A stray file `C:\AppData_placeholder\unused.txt` was created by mistake
  outside the project; the owner can delete that folder.
- **Phase 3 (networking) is built on the branch `phase-3`** (merge to `main`
  only when the owner says so). **M3.1 to M3.5 are written but untested:**
  `Net` autoload, main menu and lobby (host, join by address, start), the
  match waits for every peer, and every player gets a character that moves
  with `MultiplayerSpawner`/`MultiplayerSynchronizer` and item actions
  (shoot, heal, reload, swap, drop) are requests the host checks, with wounds
  and inventory copied to their owner. Doors, crates, stations,
  pickups, pods and aliens are shared (M3.4). M3.5: synced clock, fates
  (an escape no longer ends the match), shared end screen, spectating,
  disconnect grace timer; reconnecting is deferred (`docs/later.md`). The menu is the main scene now; F6 runs a scene
  directly. Phase 2 is still not fully checked (see
  `docs/phase-1-2-checklist.md`).
- **Phase 3 passed the owner's checks in Godot** (a 2-window match works).
  Reconnecting is still deferred (`docs/later.md`).
- **Phase 4 (tension) is built on the branch `phase-4`**, cut from
  `phase-3` (merge to `main` only when the owner says so). **M4.1 is written
  but untested:** alien pool, noise director, vents, all five alien types,
  debug keys F9/F10. **M4.2 is written but untested:** alien behaviours
  (footsteps, charge, latch, knockdown, fleeing, door breaking, samples),
  debug key F11. **M4.3 is written but untested:** fire, breach,
  malfunction, outage, integrity, event director (Shift+F5-F9 debug).
- **Next:** owner tests M4.1 and M4.2 (checks in
  `docs/build-plan/phase-4-tension.md`), then M4.4 (engines, consoles).
  Still open from before: M2.7/M2.8 checks (`docs/phase-1-2-checklist.md`),
  Gate 2 and Gate 3.
