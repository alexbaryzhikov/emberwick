# Emberwick Lantern Prototype (Week 1) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** By January 7, find out whether throwing the lantern is fun in one puzzle room and one fight, using grey boxes only.

**Architecture:** One `LightField` holds where the light is and decides what exists. The lantern moves it, world objects and enemies ask it, and a shader draws its edge. Rules live in small scripts that can be tested without opening a window.

**Tech Stack:** Godot 4.8 (standard version, not .NET), GDScript, Forward+. No add-ons.

**Spec:** `docs/design.md`

## Global Constraints

- Godot 4.8 stable. GDScript only. 1 unit = 1 m. Y is up.
- Light radius 4 m. Throw distance 2–8 m. Flight 0.5 s. Recall 0.35 s.
- Waking takes 3 s in the light. The hero has 3 hearts.
- Controls: move, throw/recall, interact. No jump.
- No art, sound or story this week. Grey boxes, plus one warm and one cool colour.
- Record every AI tool and third-party asset in `docs/ai-and-assets.md` as you go.
- Commit after every task. The history is your proof of when work began.

## Review Focus

1. Recalling the lantern while standing on a remembered bridge: you fall and return to the last safe spot, with no heart lost (Task 4).
2. An object appearing where the hero stands: it stays passable until they step out (Task 4).
3. Throwing at a wall or over a drop: the lantern stops at the wall, or returns to hand (Task 3).
4. Pressing throw repeatedly during flight: the extra presses do nothing (Task 3).
5. Losing the last heart while the lantern is out: the room restarts with the lantern in hand (Task 6).

## Files

| File | Responsibility |
|---|---|
| `src/light_field.gd` | Is this point in the light? Does this object exist now? |
| `src/lantern.gd` | Carried, flying, landed, returning |
| `src/player.gd` | Movement, aiming, hearts, last safe spot |
| `src/remembered.gd` | Turns an object on or off with the light |
| `src/remembered.gdshader` | Draws the dissolving edge |
| `src/grey_walker.gd` | Chase, lunge, wake |
| `src/room.gd` | Owns the `LightField`, restarts the room |
| `rooms/harbour_puzzle.tscn`, `rooms/first_fight.tscn` | The two test rooms |
| `tests/run.gd`, `tests/test_*.gd` | Tests |

Run all tests with (`godot` means Godot's command-line program):

```bash
godot --headless --path . --import && godot --headless --path . -s tests/run.gd
```

Passing looks like `N tests, 0 failures` and exit code 0. The `--import` step is needed whenever a script with a new `class_name` was added.

---

### Task 1: Project that runs, tests and exports

**Files:** Create `project.godot`, `.gitignore`, `export_presets.cfg`, `tests/run.gd`, `tests/test_smoke.gd`, `rooms/harbour_puzzle.tscn` (floor, light, camera)

**Produces:** the test runner. Each `tests/test_*.gd` extends `RefCounted`. Every method starting with `test_` receives the runner `t`, which offers `t.eq(actual, expected, label)`, `t.root` and `t.physics_frame`.

- [ ] **Step 1:** In the `emberwick` folder, run `git init` (skip if done) and commit `docs/` on its own first.
- [ ] **Step 2:** Create the project, named `Emberwick`: Forward+, 1920×1080, main scene `rooms/harbour_puzzle.tscn`. Ignore `.godot/` and `build/`. Add input actions `move_left`, `move_right`, `move_up`, `move_down`, `throw` and `interact`, using the bindings in the design's Controls table.
- [ ] **Step 3:** Write the test runner:

```gdscript
extends SceneTree
var failures := 0

func eq(actual, expected, label := "") -> void:
	if actual != expected:
		failures += 1
		printerr("FAIL %s: got %s, expected %s" % [label, actual, expected])

func _initialize() -> void:
	var count := 0
	for file in DirAccess.get_files_at("res://tests"):
		if not (file.begins_with("test_") and file.ends_with(".gd")):
			continue
		var suite = load("res://tests/" + file).new()
		for m in suite.get_method_list():
			if m.name.begins_with("test_"):
				count += 1
				await suite.call(m.name, self)
	print("%d tests, %d failures" % [count, failures])
	quit(1 if failures or count == 0 else 0)
```

- [ ] **Step 4:** Add a smoke test asserting `t.eq(1, 2, "smoke")`. Run it and expect `1 failures` and exit code 1. Change it to `t.eq(1, 1, "smoke")` and expect `1 tests, 0 failures`.
- [ ] **Step 5:** Install the export templates, add a preset named `Windows`, then run `mkdir -p build && godot --headless --path . --export-release "Windows" build/emberwick.exe`. Expect an `.exe` and a `.pck` in `build/`.
- [ ] **Step 6:** Zip both files and start the game on a real Windows PC. Expect the grey floor.
- [ ] **Step 7:** Ask in #submission-support, without posting any file: "Does a Godot Windows export (.exe plus .pck) pass the ZIP scan?"
- [ ] **Step 8:** Commit: `project, test runner and Windows export`.

---

### Task 2: The light's rules

**Files:** Create `src/light_field.gd`. Test: `tests/test_light_field.gd`

**Produces:** `class_name LightField extends RefCounted`
- `enum Mode { PAST_ONLY, PRESENT_ONLY, BOTH }`
- `var position: Vector3`, `var radius: float` (0 means no light)
- `func contains(point: Vector3) -> bool` (the edge counts as inside)
- `func exists(mode: Mode, anchor: Vector3) -> bool`

- [ ] **Step 1:** Write the failing tests. The second one proves the puzzle in Task 5 has only one way to complete the bridge.

```gdscript
extends RefCounted

func test_modes(t) -> void:
	var f := LightField.new()
	t.eq(f.contains(Vector3.ZERO), false, "no light")
	f.radius = 4.0
	t.eq(f.contains(Vector3(4, 0, 0)), true, "edge")
	t.eq(f.contains(Vector3(4.1, 0, 0)), false, "outside")
	t.eq(f.exists(LightField.Mode.PAST_ONLY, Vector3.ZERO), true, "past, lit")
	t.eq(f.exists(LightField.Mode.PRESENT_ONLY, Vector3.ZERO), false, "present, lit")
	t.eq(f.exists(LightField.Mode.PRESENT_ONLY, Vector3(9, 0, 0)), true, "present, dark")
	t.eq(f.exists(LightField.Mode.BOTH, Vector3(9, 0, 0)), true, "both")

func test_bridge_needs_the_pillar(t) -> void:
	var f := LightField.new()
	f.radius = 4.0
	var lit := func(lantern: Vector3) -> Array:
		f.position = lantern
		return [0.75, 2.25, 3.75, 5.25].map(func(z): return f.contains(Vector3(1, 0, z)))
	t.eq(lit.call(Vector3(1, 0, 0)), [true, true, true, false], "near bank")
	t.eq(lit.call(Vector3(1, 0, 6)), [false, true, true, true], "far bank")
	t.eq(lit.call(Vector3(0, 0, 3)), [true, true, true, true], "pillar")
	t.eq(f.contains(Vector3(1, 0, 6.8)), true, "pillar also lights the gate")
```

- [ ] **Step 2:** Run the tests. Expect an error that `LightField` isn't declared.
- [ ] **Step 3:** Implement `LightField`.
- [ ] **Step 4:** Run the tests. Expect 0 failures.
- [ ] **Step 5:** Commit: `light field rules`.

---

### Task 3: Hero and lantern

**Files:** Create `src/player.gd`, `src/lantern.gd`, `src/room.gd`. Modify `rooms/harbour_puzzle.tscn`. Test: `tests/test_lantern.gd`

**Consumes:** `LightField`

**Produces:**
- `class_name Room extends Node3D`: `var light: LightField`, `func restart() -> void`
- `class_name Lantern extends Node3D`: `enum State { CARRIED, FLYING, LANDED, RETURNING }`, `var state: State`, `var light: LightField`, `var holder: Node3D`, `func throw_to(target: Vector3) -> bool`, `func recall() -> bool`, `signal landed`, `signal returned`, and `static func throw_distance(held_seconds: float) -> float`
- `class_name Player extends CharacterBody3D`: `var lantern: Lantern`, `var hearts: int = 3`, `var last_safe: Vector3`

- [ ] **Step 1:** Write the failing tests in `tests/test_lantern.gd`. Build a floor and a wall from `StaticBody3D` boxes, and step time with `await t.physics_frame`:
  - `test_throw_distance`: 0 s gives 2.0; 0.8 s and 5 s both give 8.0; 0.4 s gives 5.0.
  - `test_light_only_when_landed`: `light.radius` is 0 while carried, flying and returning, and 4.0 once landed.
  - `test_throw_ignored_in_flight`: a second `throw_to` during flight returns `false`, and the target doesn't change.
  - `test_wall_stops_lantern`: with a wall 3 m away and a target 6 m away, it lands on the hero's side of the wall.
  - `test_drop_returns_lantern`: with no floor at the target, the state ends as `CARRIED`.
- [ ] **Step 2:** Run the tests. Expect failures because `Lantern` doesn't exist.
- [ ] **Step 3:** Implement `Lantern`. Use a ray from the hand to the target to find walls, and a ray straight down (up to 3 m) from the landing point to find the floor.
- [ ] **Step 4:** Run the tests. Expect 0 failures.
- [ ] **Step 5:** Implement `Player`: speed 5 m/s, turning to face the direction of movement. Hold `throw` to show a landing marker and release to throw. Press `throw` while landed to recall.
- [ ] **Step 6:** Set the camera to a fixed angle: 45° around, 40° down, 30° field of view, following the hero smoothly.
- [ ] **Step 7:** Play for 10 minutes and change only speed, flight time and arc height until throwing feels good on its own. Write changed values into Global Constraints and update the tests to match.
- [ ] **Step 8:** Commit: `hero and lantern`.

---

### Task 4: Things that appear and disappear

**Files:** Create `src/remembered.gd`, `src/remembered.gdshader`. Modify `project.godot`, `src/player.gd`, `src/lantern.gd`. Test: `tests/test_remembered.gd`

**Consumes:** `LightField.exists(mode, anchor)`, `Player.last_safe`

**Produces:** `class_name Remembered extends StaticBody3D`: `@export var mode: LightField.Mode`, `var light: LightField`, `var solid: bool` (read-only). The anchor is the node's own position. Also shader globals `light_pos` (vec3) and `light_radius` (float).

- [ ] **Step 1:** Write the failing tests:
  - `test_past_object_solid_only_in_light`: `solid` is false with radius 0, and true once the light covers it.
  - `test_waits_for_hero_to_leave`: with the hero overlapping when the light arrives, `solid` stays false. It turns true after the hero moves 3 m away.
  - `test_fall_returns_to_safe_spot`: a hero standing on a past-only box when the light goes out ends up at `last_safe` with `hearts == 3`.
- [ ] **Step 2:** Run the tests. Expect failures because `Remembered` doesn't exist.
- [ ] **Step 3:** Implement `Remembered`, checking the light every physics frame. In `Player`, update `last_safe` only while standing on ground that isn't `Remembered`, and return there when more than 4 m below it.
- [ ] **Step 4:** Run the tests. Expect 0 failures.
- [ ] **Step 5:** Write the shader. Discard each pixel outside (past) or inside (present) the light, roughen the edge with noise, and add a 0.15 m glowing rim. `Lantern` sets both globals whenever the light changes, and grows the radius from 0 to 4 m over 0.25 s for display only. Game logic switches immediately.
- [ ] **Step 6:** Play it: throw the lantern beside one past box and one present box. Expect one to form while the other dissolves, without flicker.
- [ ] **Step 7:** Commit: `remembered objects and light edge`.

---

### Task 5: The puzzle room

**Files:** Modify `rooms/harbour_puzzle.tscn`, `src/room.gd`. Test: `tests/test_harbour_puzzle.gd`

**Consumes:** `Remembered`, `Lantern`, `Room`

Three beats, with no text on screen. Coordinates are metres from the near edge of the gap, with forward as +Z:

| Beat | Layout | What the player learns |
|---|---|---|
| 1. Rubble | Present-only rubble fills a corridor at z = -8 | Light removes things. Throw, walk through, recall. |
| 2. Bridge | 6 m gap. Landable 1 m pillar at (0, 0, 3). Past-only segments at x = 1, z = 0.75, 2.25, 3.75 and 5.25. | From either bank, part of the bridge is missing. The pillar completes it. |
| 3. Gate | Past-only gate at (1, 0, 6.8), the only way out | The light that helped is now in the way. Take it back. |

- [ ] **Step 1:** Write the failing test `test_layout_matches_rules`: load the scene and assert that nodes `Bridge1` to `Bridge4`, `Gate` and `Pillar` sit at the positions above, and that bridge and gate use `PAST_ONLY`.
- [ ] **Step 2:** Run it. Expect a failure because the nodes are missing.
- [ ] **Step 3:** Build the room. Add an exit that shows a plain "done" and the time taken.
- [ ] **Step 4:** Run the tests. Expect 0 failures.
- [ ] **Step 5:** Play it start to finish, then try to break it: recall on the bridge, throw at every wall, run into the gate. Fix any way to get stuck or skip a beat.
- [ ] **Step 6:** Commit: `harbour puzzle room`.

---

### Task 6: The fight room

**Files:** Create `src/grey_walker.gd`, `rooms/first_fight.tscn`. Modify `src/player.gd`, `src/room.gd`. Test: `tests/test_grey_walker.gd`

**Consumes:** `LightField.contains(point)`, `Player`, `Room.restart()`

**Produces:** `class_name GreyWalker extends CharacterBody3D`: `enum State { CHASE, WINDUP, LUNGE, RECOVER, CALMED, AWAKE }`, `var state: State`, `var light: LightField`, `var target: Player`, `signal woke`. Also `Player.hurt() -> void`, which removes one heart and then ignores hits for 1 s.

Starting values: chase 2.5 m/s, windup 0.6 s with a clear lean back, lunge 3 m, recovery 1.0 s.

- [ ] **Step 1:** Write the failing tests:
  - `test_wakes_after_three_seconds`: 2.9 s in the light gives `CALMED`, and 3.1 s gives `AWAKE`.
  - `test_leaving_light_resets`: 2 s lit, then dark, gives `CHASE`. It needs a full 3 s again.
  - `test_awake_is_permanent`: `AWAKE` remains after the light goes.
  - `test_calmed_never_hurts`: a hero touching a lit Walker keeps 3 hearts.
  - `test_hurt_grace_period`: two `hurt()` calls in the same frame leave 2 hearts.
  - `test_restart_resets_lantern`: with the lantern landed, losing the third heart restarts the room with `hearts == 3`, the lantern `CARRIED` and the light radius 0.
- [ ] **Step 2:** Run the tests. Expect failures because `GreyWalker` doesn't exist.
- [ ] **Step 3:** Implement `GreyWalker`, `Player.hurt()` and the restart. A ring around the Walker fills as it wakes.
- [ ] **Step 4:** Run the tests. Expect 0 failures.
- [ ] **Step 5:** Build a 14 × 14 m room with four pillars to dodge around. First one Walker, then two at once. Waking all of them opens the exit.
- [ ] **Step 6:** Play until the two-Walker fight is tense but fair. Change only the starting values above.
- [ ] **Step 7:** Connect the puzzle room's exit to this room, and commit: `first fight`.

---

### Task 7: Playtest and decide (January 7)

**Files:** Create `docs/playtest-week-1.md`

- [ ] **Step 1:** Export a build. Give it to at least three people who aren't in the jam Discord.
- [ ] **Step 2:** Watch each one play without helping. Say only: "Move with WASD, Space throws."
- [ ] **Step 3:** For each person, note the time per room, where they got stuck, when they smiled, and their answer to "What would you do with the lantern next?"
- [ ] **Step 4:** Decide:

| Question | Pass | If it fails |
|---|---|---|
| Is throwing fun? | Most people throw it around for no reason | Spend one more day on feel. If that doesn't help, change the idea. |
| Does the gate get an "aha"? | At least 2 of 3 solve it unaided in under 3 minutes | Simplify the room and test again on Jan 8 |
| Is the fight fun? | At least 2 of 3 want another one | Drop fights. Go puzzle-only with the same story. |

- [ ] **Step 5:** Write the decision in `docs/playtest-week-1.md`, update `docs/design.md` and commit. Week 2 gets its own plan.

## Suggested pace

| Day | Tasks |
|---|---|
| Sat Jan 2 | 1 and 2 |
| Sun Jan 3 | 3 |
| Mon Jan 4 | 4 |
| Tue Jan 5 | 5 |
| Wed Jan 6 | 6 |
| Thu Jan 7 | 7 |

If you fall behind, protect the playtest. One room in front of three people beats two rooms nobody has played.
