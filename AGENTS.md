# AGENTS.md

Godot 4.7 project, "Cozy Climb": a code-built 3D island with a chibi third-person character.
Main scene is `main.tscn`: a single `Node3D` named `Main` with no scene children, running
`main.gd` as its root script (assigned via the script's UID `uid://bqj15px3we1gt`; keep `main.gd.uid`
in sync if you re-create that file, or the reference falls back to the text path). That script builds
the whole world, the player and the touch UI in code at runtime — if "nothing spawns", check the
script assignment on `Main` first. There are no autoloads and no scene files for individual props. The `rukia_*.glb` character models and their textures sit in the project root but no scene or
script references them; they are not used by the game.

## Funplay MCP (editor tooling)

The project ships `addons/funplay_mcp` (Funplay MCP for Godot v0.10.1, enabled in `project.godot`).
It is an **editor plugin**: the MCP server only exists while a local Godot editor has this project
open and the dock's **Enable Server** box is checked. Headless runs and exported builds do not serve
it. If tools fail with connection errors, check that first before touching code.

- Endpoint: `http://127.0.0.1:8765/` by default, port set by the dock's Port spinbox. It binds
  loopback only and rejects any Host/Origin/Referer that is not `127.0.0.1`, `localhost` or `::1`
  with 403; a wrong or missing token on `POST /` is 401.
- Auth: header `X-Funplay-MCP-Token: <token>` (or `Authorization: Bearer <token>`). The token is
  auto-generated in `user://funplay_mcp_settings.cfg` and appears only inside the dock's client
  snippet (Copy Snippet), not in a field of its own.
- Profiles: the dock's tool profile defaults to `core`. Reads, file I/O, script editing, play mode
  and validation are in both profiles; node/scene mutation and authoring tools (`create_node`,
  `set_node_property`, materials, UI builders) plus .NET tools are `full` only. Switch the dropdown
  if a tool you need is missing.

Prefer, roughly in this order:

1. `get_project_info`, or read `godot://project/context` / `godot://scene/current` — cheap orientation.
2. `execute_code` for multi-step editor work (it runs inside the editor with change tracking); the
   dock's `execute_code_safety_checks` toggle is on by default, leave it on.
3. Focused helpers instead of raw code: `get_scene_tree`, `get_node_info` / `list_node_properties` /
   `find_nodes`, `open_scene` / `save_scene`, `create_script` / `edit_script` / `patch_script`,
   `validate_script`, `set_project_setting`. Node mutation (`create_node`, `set_node_property`,
   `reparent_node`) needs the `full` profile.
4. Debugging: `get_console_logs`, `get_script_errors`, `request_script_reload`, `log_message`.
5. Verification: `play_main_scene` / `enter_play_mode` + `get_play_state`, `simulate_action` /
   `simulate_key_event` (play mode only), `get_performance_snapshot`, `capture_editor_view` or
   `capture_runtime_view` for a look at the result.

Keep the server running in one editor per project: a second editor on another project may take a
fallback port and the endpoint in your client config then goes stale.

## Code conventions

Everything is typed GDScript 4: `func _foo(x: float) -> void`, `:=` inference, tabs for indentation.
Tuning values and colours are `const` at the top of the file, node references are plain `var`s filled
in `_ready()`. Long files are split into `# --- Section ---` comment blocks with a short header
comment explaining intent. Comments state *why* (e.g. why a jump value is large), not what the line
does. New behaviour is added as a small named helper called from the existing flow rather than by
growing `_physics_process`.

Game input actions are created **in code** from `player.gd::_setup_input()` (`move_forward`,
`move_back`, `move_left`, `move_right`, `jump`), deliberately so `project.godot` stays small. Do not
add them to Project Settings; extend that map instead. Jump is the one non-polled action:
`want_jump` is `Input.is_action_just_pressed("jump") or touch_jump`, where `touch_jump` is a one-frame
flag set by the `jump_pressed` signal and cleared after each check. Keep that latch (and reset)
pattern if you add more touch-driven actions.

### main.gd — world builder

- `extends Node3D`, the world-root script (see the `main.tscn` note above). `_ready()` calls `seed(7)` (the world is deterministic;
  keep `randf()`/`randi()` usage seeded) then a fixed list of `_add_*` / `_build_*` builders:
  environment, sea, clouds, island, then the set-piece sections (ledges, stairs/tower, mountain,
  peaks, bridge and gate, stepping stones, pond and forest, grass and flowers).
- Geometry helpers: `_add_box(pos, size, rot_deg, color, cap := false)`, `_add_cyl(...)`,
  `_add_cone(...)`. Each returns a `StaticBody3D` with a matching `CollisionShape3D` plus one
  `MeshInstance3D`, and adds it to the tree. `cap = true` means "walkable ground": the colour is the
  dirt/cliff colour and a thin lime `GRASS` slab is auto-placed on top. Use `cap` for anything the
  player stands on and plain boxes for walls/props.
- Materials go through `_toon(color)` (toon diffuse, no specular, roughness 1). Reuse the palette
  consts (`GRASS`, `DIRT`, `STONE`, `WOOD`, `LEAF`, `BUSH`, `SEA`, `HORIZON`) instead of new hex
  values; scale shade with `.lightened()` / `.darkened()`.
- Scattered vegetation is `MultiMeshInstance3D` (one blade mesh / one flower spike, thousands of
  instances, vertex-colour or per-instance colour). Don't spawn thousands of `MeshInstance3D`s.
  `_blocked(p)` keeps grass, bushes and trees out of structures and the pond — add a rect there when
  you add a solid structure in a new area, or foliage will grow through it.
- `_process` only animates the drifting clouds. `ISLAND`, spawn point `(0, 1, 4)` facing `-Z`, and the
  fall reset in `player.gd` assume a roughly 180 m island centred on the origin.
- Player and touch UI are instantiated at the end of `_ready()` via `preload("res://….gd").new()`;
  `main.gd` wires them (`player.touch = touch`) and owns their spawn position. No autoloads.

### player.gd — character controller

- `extends CharacterBody3D`; movement constants at the top (`SPEED`, `JUMP_VELOCITY`,
  `DOUBLE_JUMP_VELOCITY`, `DOUBLE_JUMP_PUSH`, `GRAVITY`, accelerations, `COYOTE_TIME`,
  `JUMP_BUFFER`, `ROLL_*`, `REACH`, `CHEST_Y`, `HEAD_Y`, `MAX_LEDGE_Y`, `FALL_Y`). Tune feel by
  editing those constants, not magic numbers inline. The character's "feel" contract: normal jump,
  far double jump (big horizontal `DOUBLE_JUMP_PUSH`), coyote time + jump buffer, landing roll on
  hard landings, and raycast ledge climbing so rotated walls work.
- Node hierarchy built in `_ready()`: `model` (yaw toward movement) → `roll_pivot` (rotates for the
  roll, centred on the body) → `rig` (scaled visual meshes); `head`, `arm_l/r`, `leg_l/r`; a separate
  `shadow` decal with `top_level = true`; and a camera inside `pivot` at `y = 1.4` (orbit rig:
  `cam_yaw` / `cam_pitch`, pitch clamped to `[-1.2, 0.4]`).
- Mesh factories `_box`, `_ball`, `_capsule`, `_cone` plus `_part(parent, mesh, color, pos, scale)`
  and `_mat(color)` are the way to add body parts or props on the character. The model is built from
  primitives only; keep it that way unless asked to swap in a rigged GLB.
- Physics queries use `_ray(from, to)`, which excludes self and returns the ray result `Dictionary`
  (`is_empty()` = miss). Use it for ground/proximity checks; do not use area nodes for this.
- Transient effects are `CPUParticles3D` created by `_make_fx(...)` and fired with `_burst(fx, at)`.
  Tweens (`create_tween()`) drive the roll and the two-phase climb, with a tween callback resetting
  state (`_end_roll`, `_finish_climb`) — always reset the flag in the callback so a killed tween
  cannot leave `rolling`/`climbing` stuck.
- Per-frame animation is centralised in `_animate(delta, moving, on_floor)`, blending limb rotations
  by `lerpf` and adding bob. Add poses there as cases, not by writing rotations elsewhere.
- Forward is `-model.global_transform.basis.z`; facing is `atan2(-dir.x, -dir.z)`. Player resets to
  `(0, 1, 4)` when falling below `FALL_Y`.
- Input: `_unhandled_input` handles mouse look (only while `Input.MOUSE_MODE_CAPTURED`), `ui_cancel`
  to release the cursor, and click-to-recapture. Keyboard and touch are merged in
  `_get_move_input()`, which prefers keyboard and falls back to `touch.move_vec`.

### touch_controls.gd — mobile overlay

- `extends CanvasLayer` at `layer = 10`, drawn entirely with `CanvasItem` calls on one full-rect
  `Control` (`_canvas.draw_circle` / `draw_arc` / `draw_string` from `_draw_ui`, refreshed with
  `_canvas.queue_redraw()`). Don't replace this with `TouchScreenButton`s or scene nodes.
- Public surface: `signal jump_pressed`, `signal look_moved(delta: Vector2)`, `var enabled`, `var
  move_vec` (normalised -1..1). `player.gd` consumes only these; keep the interface stable.
- `enabled` is computed in `_ready()` from `FORCE_TOUCH_UI`, `DisplayServer.is_touchscreen_available()`
  and the `mobile` / `web_android` / `web_ios` features. Desktop gets only the fading key-hint label.
  Set `FORCE_TOUCH_UI := true` (plus Emulate Touch From Mouse) to test the overlay on desktop; leave
  it `false` in commits.
- Multi-touch is tracked by finger index: `_joy_finger` / `_look_finger` / `_jump_finger` are `-1`
  when free, and one finger is claimed per region (jump button within `BTN_RADIUS * 1.5`, left 45% of
  the screen for the floating joystick, the rest for look). Keep that ownership logic if you add a
  control, or gestures will fight each other.
- Layout derives from the viewport (`_size()`, `_idle_joy_pos()`, `_btn_pos()`, `JOY_RADIUS`,
  `BTN_RADIUS`), so nothing is hard-coded in pixels for a specific device.
