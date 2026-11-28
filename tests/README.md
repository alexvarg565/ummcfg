# Checkpoint 2 checks

Use Godot 4.6.x. These tests need no test framework or scene edits.
From the repository root (replace `godot` with your executable path):

```text
godot --headless --editor --path . --quit
godot --headless --path . --script res://tests/test_battlefield_generation.gd
```

The first command imports assets and registers global script classes on a fresh
checkout. The test command returns exit code 1 on assertion failures and 0 on
success. Also inspect output for script/runtime errors.

Coverage:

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
3. Play several rounds. Check enemy movement, attacks, and intent highlights;
   watch for enemies repeatedly waiting behind obstacles.
4. Attack and push enemies near terrain, units, the generator, and board edges.
   Check blocked pushes, successful pushes, and translated enemy intents.
   Weapons retain their existing range rules; terrain does not add line of sight.
5. Win settlement defense with the generator alive, then lose by generator
   destruction and by losing every player mech. Verify HUD and results.
6. Win and lose elimination; verify that its hidden generator never blocks a cell.
7. Continue after victories: verify salvage (25 defense / 40 elimination),
   completed-contract count, and return to selection. Check restart resets the run.
8. Re-enter battles: check fresh layouts and absence of stale occupancy. Replay
   a logged seed/pattern with the same contract and compare placements.

Headless tests do not verify artwork, input, animations, tactical balance, or
full interactive enemy turns and contract-result navigation.
