# Chronix Roadmap

Planned features after the vertical slice. One feature per session.

## How to use this file

1. Pick the next `todo` item (top to bottom is the suggested order; dependencies are noted).
2. Set its status to `in progress` and read its touchpoints before writing code.
3. Build it. Add checks for it to `tests/smoke_test.gd`, then run:
   - `godot --headless --path . res://tests/smoke_test.tscn` (must exit 0)
   - `godot --path . res://tests/soak_test.tscn --disable-vsync -- tk 120` (frame time must not regress)
4. Set status to `done`, tick its "Done when" boxes, and add a one-line note under **Log** at the bottom.
5. If scope changed mid-session, edit the entry so it describes what was actually built.

Statuses: `todo` → `in progress` → `done` (or `cut`).

## Index

| # | Feature | Status | Depends on |
|---|---------|--------|------------|
| 1 | [Dodge / blink + soft lock-on](#1-dodge--blink--soft-lock-on) | todo | — |
| 2 | [Settings menu + gamepad](#2-settings-menu--gamepad) | todo | 1 (dodge input, lock-on as aim assist) |
| 3 | [Spatial audio + adaptive music](#3-spatial-audio--adaptive-music) | todo | 2 (volume sliders) |
| 4 | [New enemy types](#4-new-enemy-types) | todo | — |
| 5 | [Skill tree + element interactions](#5-skill-tree--element-interactions) | todo | — |
| 6 | [Destructible environment + persistent decals](#6-destructible-environment--persistent-decals) | todo | — |
| 7 | [District missions + win condition](#7-district-missions--win-condition) | todo | 4, 6 |
| 8 | [Real characters, Mixamo animation, ragdolls](#8-real-characters-mixamo-animation-ragdolls) | todo | — |

Order rationale: cheap feel wins first; input and the `Sfx` API change before more call sites pile up; content (enemies, skills, destruction) before the mission layer that uses it; the character asset swap last so it doesn't block gameplay work.

---

## 1. Dodge / blink + soft lock-on

**Status:** todo

**Goal:** Give the player an active defensive move and make aiming at moving targets in the air reliable.

**Scope**
- Dodge: double-tap direction or a dedicated key (`dodge`, e.g. Alt / mouse side button). Ground = short dash with i-frames; airborne/flying = short blink with a theme-colored after-image. Costs strain, short cooldown.
- Perfect dodge: dodging inside a projectile's or locked bolt's last ~0.15 s triggers brief slow-mo and an XP combo ("CLOSE CALL").
- Soft lock-on: grab/push/throw bias toward the enemy nearest the crosshair (`Powers.enemy_near_crosshair` already exists). Optional hard lock toggle (middle mouse) that keeps the camera framed on a target, with a HUD reticle on the locked enemy.

**Touchpoints:** `scripts/player.gd` (movement, `take_hit`), `scripts/powers.gd` (`COOLDOWNS`, `enemy_near_crosshair`, `_throw`, `_fire_push`), `scripts/camera_rig.gd`, `scripts/hud.gd` (slots, reticle), `scripts/enemy.gd` (locked-line bolt around line 763, so perfect-dodge can detect it), `scripts/projectile.gd`, `scripts/autoload/progress.gd` (`_setup_input`).

**Done when**
- [ ] Dodge works on ground, in air and while flying, with i-frames that `take_hit` respects.
- [ ] Perfect dodge triggers slow-mo + combo.
- [ ] Thrown objects reliably hit a moving target near the crosshair.
- [ ] Lock-on can be toggled and shows a reticle; the HUD slot row shows the dodge cooldown.

---

## 2. Settings menu + gamepad

**Status:** todo

**Goal:** Ship the options players expect and make the game fully playable on a controller.

**Scope**
- Settings screen reachable from main menu and pause: mouse sensitivity (currently hardcoded `0.0024` in `camera_rig.gd`), invert Y, FOV, master/SFX/music volume (audio buses), key rebinding, graphics preset (shadows, SSAO, MSAA, glow), screen shake intensity, fullscreen/vsync.
- Persist to `user://settings.cfg` via `ConfigFile`; load at startup in an autoload.
- Gamepad bindings for every action (right-stick camera with acceleration curve, triggers for push/grab). Aim assist through the lock-on from item 1.
- HUD and tutorial text show the glyphs for the active device.
- Rumble on hits, slams, overload (`Input.start_joy_vibration`), hooked into `Fx.shake`.

**Touchpoints:** `scripts/autoload/progress.gd` (`_setup_input` builds the InputMap in code; move to a settings autoload or extend it), `scripts/camera_rig.gd`, `scripts/hud.gd` (`_build_pause`), `scripts/main_menu.gd`, `scripts/autoload/fx.gd`, `project.godot` (new autoload, audio bus layout).

**Done when**
- [ ] All settings persist across restarts.
- [ ] Rebinding works for keyboard/mouse and gamepad.
- [ ] A full run is playable start to finish on a gamepad, with correct glyphs.
- [ ] Screen shake slider scales all `Fx.shake` calls.

---

## 3. Spatial audio + adaptive music

**Status:** todo

**Goal:** Sound that comes from where things happen, and music that follows the fight.

**Scope**
- Add a positional path to `Sfx`: `Sfx.play_at(sound, pos, volume_db, pitch)` using pooled `AudioStreamPlayer3D`s; keep `Sfx.play` for UI/player-centric sounds. Migrate enemy, prop, projectile and explosion calls.
- Replace or layer the synthesized sounds with recorded SFX (impacts, glass, metal, crowd, sirens). Random pitch/sample variation per play.
- Ambient bed: city hum, distant traffic, sirens that scale with heat.
- Adaptive music with stems: explore / combat / high-heat / boss, crossfaded by `Progress.heat`, recent combat (`notify_combat`) and `boss_started`/`boss_ended`. Stinger on level-up and boss kill.
- Audio buses: Master, SFX, Music, Ambient, UI (sliders come from item 2). Ducking of music under big impacts.

**Touchpoints:** `scripts/autoload/sfx.gd` (synth + `play` at line 35), every `Sfx.play(` call site (grep), `scripts/autoload/progress.gd` signals, `project.godot` / `default_bus_layout.tres`.

**Done when**
- [ ] Enemy/prop/explosion sounds are positional and attenuate with distance.
- [ ] Music transitions explore → combat → boss without hard cuts.
- [ ] Sirens audibly scale with heat.
- [ ] Soak test shows no audio player leak (pool size stays bounded).

---

## 4. New enemy types

**Status:** todo

**Goal:** Enemies that force the player to use different powers instead of spamming push.

**Scope**
- **Riot shield cop:** blocks push/projectiles from the front; must grab the shield away (or hit from behind/above) first.
- **Rooftop sniper:** spawns on building tops with a visible laser telegraph; pushes the player to fly or use cover/shield.
- **Armored heavy:** can't be grabbed until armor plates are stripped by damage or slams; slow, hits hard.
- **Drones (heat 4+):** small flying units, easy to grab and throw into others.
- **Helicopter (heat 5):** circles and strafes, spotlight on the player; can be brought down by thrown cars.
- Basic squad behavior: spread out, flank, keep distance from the player.

**Touchpoints:** `scripts/enemy.gd` (`Kind` enum, `_setup_kind`, FSM, `tk_*` interface), `scripts/spawner.gd` (spawn rules by heat/level, `KINETIC_WARNINGS`-style intro toasts), `scripts/city_builder.gd` (rooftop spawn points), `scripts/projectile.gd`, `tests/smoke_test.gd` (every power vs every enemy type).

**Done when**
- [ ] Each new type has an intro toast, a telegraphed attack, and a clear counter.
- [ ] Spawner introduces them by heat/level without exceeding `MAX_ALIVE`.
- [ ] Smoke test covers each new type against every power.

---

## 5. Skill tree + element interactions

**Status:** todo

**Goal:** Give levels 6–10 (and beyond) meaningful choices, and make powers combine.

**Scope**
- Raise the level cap. Each level after 5 grants a skill point; replace the flat `power_mult()` growth with a per-kinesis tree (2–3 upgrades per power slot). Examples: push pierces and chains, grab holds two objects, shield reflects as homing, slam leaves a lingering element field, lift becomes a vortex.
- Skill tree UI on level-up (pauses, picks one).
- Element interactions on enemies and world:
  - Frozen enemy + thrown object or slam = shatter (bonus damage, combo "SHATTER").
  - Electro + water puddles (puddles placed by city builder or left by melted ice) = chained stun.
  - Pyro + fuel from destroyed cars/barrels = fire spread.
  - Telekinesis + burning/charged props = throw the element at enemies.

**Touchpoints:** `scripts/autoload/progress.gd` (`LEVEL_XP`, `UNLOCKS`, `power_mult`), `scripts/powers.gd` + `powers_pyro.gd` / `powers_cryo.gd` / `powers_electro.gd`, `scripts/kinesis.gd`, `scripts/enemy.gd` (status effects: burn, chill/freeze, stun), `scripts/prop.gd`, `scripts/hud.gd`.

**Done when**
- [ ] Each kinesis has a tree with at least 8 upgrades; picks visibly change behavior.
- [ ] At least 3 cross-element interactions work and award named combos.
- [ ] Level-up UI is usable with mouse and gamepad.

---

## 6. Destructible environment + persistent decals

**Status:** todo

**Goal:** The city reacts to your powers; fights leave scars.

**Scope**
- Breakable street furniture: lamp posts, benches, signs, hydrants (water jet = puddle for item 5), bus stops, glass storefronts. Broken pieces become grabbable props.
- Rip-off chunks: grabbing at a building facade tears out a throwable concrete slab (with a hole/crack decal left behind).
- Persistent decals: slam craters, scorch marks, ice patches, cracks, with a capped pool so old ones fade.
- Debris piles from slams and explosions that linger for a while.
- Keep performance in budget: pooled debris, a sleep-after-settle rule, a per-scene cap like `Spawner.MAX_CORPSES`.

**Touchpoints:** `scripts/city_builder.gd` (spawns lamps/props; add breakables), `scripts/prop.gd` (`Type` enum, `_explode`, `tk_*`), `scripts/powers.gd` (`_slam_impact`, `_on_slam_landed`, `_try_grab` reaching facades), `scripts/autoload/fx.gd`, `tests/render_bench.gd` / soak test.

**Done when**
- [ ] At least 5 breakable object types, each producing grabbable debris.
- [ ] Facade chunks can be ripped and thrown.
- [ ] Slams/explosions leave decals that persist and are capped.
- [ ] Soak test frame time stays within ~10% of the pre-feature baseline.

---

## 7. District missions + win condition

**Status:** todo · **Depends on:** 4 (enemy variety), 6 (destructible objectives)

**Goal:** Give runs structure, goals, and an ending.

**Scope**
- Split the city grid into districts, each controlled by a faction (gang, police, rival kinetics). A district map in the pause menu shows control.
- Mission types: clear a gang hideout, stop an armored van, defend the plaza for N waves, rescue hostages (grab them out to safety), destroy a target structure.
- Liberating a district grants XP, a skill point and reduces heat there.
- Win condition: after liberating all districts and beating The Echo, a final-stand encounter; end screen with run score.
- Mission markers on HUD (off-screen arrows) and a simple minimap.

**Touchpoints:** `scripts/city_builder.gd` (`BLOCK`, `PITCH`, `HALF_BLOCKS` grid; district assignment), `scripts/spawner.gd` (district-aware spawning, `BOSS_LEVELS`), `scripts/boss.gd`, `scripts/autoload/progress.gd`, `scripts/hud.gd` (`show_game_over` becomes win/lose), `scripts/game.gd`.

**Done when**
- [ ] At least 4 mission types, each completable and failable.
- [ ] District control persists through the run and is visible on a map.
- [ ] A run can be won; the end screen shows score, takedowns, best chain, time.

---

## 8. Real characters, Mixamo animation, ragdolls

**Status:** todo

**Goal:** Replace the primitive test dummies with real characters; the biggest single visual upgrade.

**Scope**
- Rigged humanoid models for the player and each enemy kind/boss (sourced via the assets/Mixamo MCP tools or generated with Meshy). Distinct silhouettes per faction; kinesis glow on hands/eyes.
- Mixamo animation set: locomotion blend space, jump/fall/land, flight poses, each power's cast (push, grab, throw, lift, slam, shield), hit reacts, enemy attacks.
- `AnimationTree` driving the state; keep the `DummyRig` public interface (`play`, `flash`, `set_glow`, `move_speed`, `airborne`, `flying`, `holding`, `shielding`, `channel`, `dead`, `hand_l`/`hand_r`) so gameplay code doesn't change.
- Ragdolls via `PhysicalBone3D` for deaths and launched/thrown enemies (replace `start_tumble`), blending back to animation on recovery.
- LOD and a cap on simultaneous active ragdolls.

**Touchpoints:** `scripts/dummy_rig.gd` (interface to preserve), `scripts/player.gd`, `scripts/enemy.gd` (around `start_tumble` line 454, LAUNCHED/HELD/LIFTED states), `scripts/boss.gd` (`SCALE`), `scripts/main_menu.gd` (menu preview character).

**Done when**
- [ ] Player, all enemy kinds and bosses use real models with animations.
- [ ] Launched/thrown/dead enemies ragdoll and settle; corpse cap still holds.
- [ ] Smoke test passes unchanged (interface preserved); soak test stays within budget.

---

## Backlog (not yet scheduled)

Ideas from the same review that aren't in the eight sessions above:

- Civilians and traffic; collateral raises heat; hero/villain reputation.
- Meta-progression: persistent save, challenges ("3 kills with one car"), kinesis mastery, cosmetics.
- VFX upgrade: GPU particles with textured flipbooks, distortion shockwave on push, chromatic aberration on overload.
- City art pass: modular building kits, wet-street reflections, volumetric fog, street detail.
- HUD/onboarding: replace the persistent top-of-screen controls text with contextual prompts; hit-direction indicators.
- Cinematics: boss intro cameras, slow-mo on the last kill of a fight, scene fade transitions.
- Accessibility options.

## Log

<!-- One line per finished session: date — item — what shipped / notable deviations. -->
