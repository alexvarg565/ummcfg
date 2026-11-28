# Combat and battlefield checks

Use Godot 4.6.x. These tests need no test framework or scene edits.
From the repository root (replace `godot` with your executable path):

```text
godot --headless --editor --path . --quit
godot --headless --path . --script res://tests/test_line_of_fire.gd
godot --headless --path . --script res://tests/test_projectile_combat.gd
godot --headless --path . --script res://tests/test_enemy_planning.gd
godot --headless --path . --script res://tests/test_battlefield_generation.gd
```

The first command imports assets and registers global script classes on a fresh
checkout. The test command returns exit code 1 on assertion failures and 0 on
success. Also inspect output for script/runtime errors.

Checkpoint 3 / 3.4 coverage:

- Shared Manhattan weapon range and straight segment/tile collision, including
  corner contacts, all obstacle types, generator endpoints, first living unit
  collision, friendly targeting, dead-unit pass-through, stable simultaneous
  contacts, and terrain-only symmetry across all 8x8 cell pairs.
- Both teams use the same resolver: damage on arrival, action reservation,
  duplicate launch rejection, existing damage dice, cardinal/blocked/diagonal
  push behavior, cancellation, scene teardown, and impact revalidation.
- Planner checks across 180 generated maps (three patterns, both missions,
  30 seeds), legal paths, deterministic plans, alternate targets, generator
  preference, waiting, and a multi-turn detour that initially increases distance.
- Actual enemy turns verify evasion, suppression of invalid committed shots,
  repositioning, interception by either allegiance after planning, and matching
  projectile/telegraph origins and impact points. Planning avoids allied blockers.
- Intentional friendly fire, exactly-once interceptor damage, projectile removal,
  damage/push on the actual victim, units shielding generators, player highlight
  impact mapping, damage feedback placement, and an intercepted final-enemy kill.
- Actual battle scenes verify final-enemy victory across every pattern/mission,
  generator-destruction defeat, player-wipe defeat, rewards, completed-contract
  counts, and return to the contract screen through its existing continue signal.

Checkpoint 2 coverage:

- 1,000 seeds for each pattern and mission type (6,000 generated layouts),
  deterministic replay, independent flood fill, occupancy, starting exits,
  deployment spacing, pattern shape, and variation of positions/types.
- Forced fallbacks for all supported team sizes (1–8 units per team), and
  forced candidate rejection through the 32-attempt limit.
- Invalid layouts/inputs and isolation from the global combat RNG.
- Actual battle scenes for both contracts and all three patterns: turn startup,
  registered positions/types, objective visibility, initial enemy plans,
  generator-destruction defeat, and elimination victory.

## Reproduce a battlefield

Battle startup logs the pattern name/number, seed, attempts, and fallback status.
Use the same contract, code version, seed, and pattern to reproduce placements:

```text
godot --path . -- --battlefield-seed=123 --battlefield-pattern=1
```

In Godot's Project Settings, enable Advanced Settings and find **Editor > Run >
Main Run Args**. Enter `-- --battlefield-seed=123 --battlefield-pattern=1`, run the
project, and select the same contract. Clear the arguments to resume fresh maps.
Pattern IDs: 0 = open center, 1 = broken divider, 2 = scattered clusters.
The battle root also exposes optional seed/pattern overrides in the Inspector;
neither requires editing or saving a scene to use command-line reproduction.

## Manual playtest

1. Run both contracts with each pattern override and several seeds. Check the
   logged pattern/seed, distinct shapes, generator placement, and clear spawns.
2. Move each player mech; compare movement highlights and rendered positions.
   Check that obstacles and the defense generator prevent movement through them.
3. Target an allied mech and check normal damage. Aim at a farther unit through
   another unit: the farther aim tile is dimmed and the actual impact tile has an
   amber border. Only the first unit should take damage; the projectile stops there.
   Try obstacles and generator blocking, including diagonal corner contacts.
4. Fire clear horizontal and diagonal shots. Confirm visible straight projectiles,
   damage on arrival, and that rapid clicks/Attack/End Turn cannot duplicate a shot
   or advance the activation while a projectile or push is resolving.
5. Play several rounds. Compare enemy movement and straight attack telegraphs with
   execution. Evade a target tile; the enemy must shoot the original tile, not track
   the mech. Push a telegraphed enemy and check the translated plan. Check routing
   around barriers, movement-only plans, and legal waiting without blocked attacks.
   Move another mech into a committed firing line: the impact marker/line should
   move to that mech while the original aim stays a faint outline. Also arrange
   an enemy unit in another enemy's committed line and verify accidental friendly
   fire. When planning initially, enemies should reposition or pick another target
   rather than knowingly fire through their own ally.
6. Attack and push enemies near terrain, units, the generator, and board edges.
   Check blocked pushes, successful pushes, and translated enemy intents.
   Diagonal shots retain existing damage but do not cause cardinal displacement.
7. Win settlement defense with the generator alive, then lose by generator
   destruction and by losing every player mech. Verify HUD and results.
8. Win and lose elimination; verify that its hidden generator never blocks a cell.
9. Continue after victories: verify salvage (25 defense / 40 elimination),
   completed-contract count, and return to selection. Check restart resets the run.
10. Re-enter battles: check fresh layouts and absence of stale occupancy. Replay
   a logged seed/pattern with the same contract and compare placements.

Headless tests execute projectile and enemy-turn timing, but do not judge artwork,
animation readability, physical input feel, or tactical balance over full matches.

## Runtime architecture

`LineOfFire` uses existing grid occupancy and weapon ranges. A closed-tile segment
test makes obstacle corners block; logical collision fills the tile rather than
following decorative artwork. The same test finds the first living unit regardless
of allegiance, ignoring the shooter (including its old cell during hypothetical AI
position evaluation). Projectiles stop at the first tile's boundary. At simultaneous
corner contacts terrain wins over units; unit ties use row then column ordering.
The defense generator blocks shots through it and can only be attacked as an
enemy's authorized endpoint. Player targeting can include living allied units.
Weapon range applies to the aim tile; an interceptor can be closer than that tile.

`AttackResolver` reserves one action before launching `ProjectileVisual`, locks
combat controls, resolves damage once, and waits for existing push animation before
releasing input. A cancelled battle invalidates the pending resolution. Visuals
never apply damage. No physics bodies, collision layers, or scene edits are needed.
Movement remains locked during flight: traces use current occupancy at launch.
An unexpected external board change during flight cancels damage if the calculated
impact no longer agrees with the visual; it never redirects damage invisibly.

`EnemyPlanner` evaluates actual firing cells and shortest paths. Plans are made at
round start and commit to tiles. Changes in occupancy refresh the legal movement
prefix and attack indicator; execution never silently chooses a replacement target.
The planner requires the intended hostile or generator to be the first collision.
After planning, any living unit may intercept the committed shot, including allies.
Pushes still translate stored plans. Interrupted movement preserves the committed
target tile and revalidates range and obstruction from the actual stopping cell.
Movement-only/wait plans and suppressed shots have no attack arrow or target marker.

Known limitation: enemies plan independently. Another unit can invalidate a planned
route before execution. The enemy uses the legal prefix and validates its committed
shot, then finishes its activation. It can plan a different route on the next round.
