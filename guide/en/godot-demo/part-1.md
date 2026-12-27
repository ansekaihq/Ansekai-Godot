# godot-demo — part 1: the Cube Party demo and its end to end tests

## What this part is

This is the demo project of the Godot plugin (repo Ansekai-Godot, folder `SDKs/godot/demo`). Ansekai is the game backend. Tsunagi is its io_uring network engine. The Godot plugin (in `addons/ansekai`, not covered here) gives Godot the classes `AnsekaiClient`, `AnsekaiRoom`, `AnsekaiSync`, `AnsekaiTimeline`, `AnsekaiWorldExport` and `AnsekaiWorldUpload`. This demo shows how to use them in a small real game.

The game is called Cube Party. Every player is a cube in one square arena. The server (the "room", a running game session on a node, which is a game server machine) drops 6 gems. The first cube that stands on a gem gets a point. There is also a ball that the room moves, and cubes can push it.

Five files are in this chunk: `cube.gd` (the cube), `cubes.luau` (the room script, made by Kumi, the visual scripting tool, from `cubes.kumi.json`), `main.gd` (the whole game: arena, UI, joining, input), `test/e2e.gd` (a test of the whole plugin against a real server) and `test/party.gd` (a test that plays the demo itself). I also read the scene files `cube.tscn`, `main.tscn`, `test/hero.tscn` and `project.godot`, because the scripts depend on them. The Godot-side classes they use live in `addons/ansekai/...` and the native extension; they are in other parts of the guide.

## How it works from start to finish

```
start Godot -> main.tscn (Main node, main.gd)
  _ready: join group "party", build_world(), build_ui(), make AnsekaiClient
  player clicks Play -> play():
      me() -> guest() if no player -> rooms.list -> (rooms.create) -> make_cube()
      join(room_id) -> signals: state_changed, message, failed, closed, lost, joined
  joined -> send {"kind":"hello","name":...} ; hide card, show HUD
  every physics frame: walk() moves the cube, AnsekaiSync (child of cube) tells the room
  the room (cubes.luau):
      start: makes 6 gems, writes state "gems/<i>"
      join: gives the player a random hue, score 0, name "Cube"
      message "hello": sets the name (max 16 chars)
      tick: reads each player's synced position; on a gem => score+1, new gem place,
            broadcast {kind="pick"}, ansekai.data.increment(player,"gems",1),
            writes state "players/<id>"
  client: on_state() fills gems{} and scores{}; on_message() toasts and bursts
  other players' cubes: AnsekaiSyncRooms makes copies of cube.tscn; cube.gd _process
      colors and names them from main.scores
```

The two tests are separate Godot scripts (`extends SceneTree`) started with `godot --headless --script`. They print `ok` and exit 0, or print `FAILED <step>: <detail>` and exit 1.

## Files

### `cube.gd` — the cube of one player (own or someone else's copy)

`extends CharacterBody3D`. The scene `cube.tscn` is: a `CharacterBody3D` with this script, a `Shape` (`CollisionShape3D`, box shape lifted 0.5 up) and an `AnsekaiSync` node with `prefab = "res://cube.tscn"` and `max_speed = 11.0`. The `prefab` tells the sync system which scene to instantiate to draw a copy of this cube for other players; `project.godot` lists that scene, a scene that is not listed is never made (see [part 2](part-2.md)). The visible body is built in code, so the scene stays tiny.

Variables: `hue` (int, -1 = not painted yet), `label_text` (the name shown), `_last` (position last frame, for the hop), `_clock` (time for the hop animation). `sync` is `@onready var sync: AnsekaiSync = $AnsekaiSync`.

#### `_ready() -> void`
Builds the look. A white `BoxMesh` 1x1x1 named `Body`, raised 0.5 so it stands on the floor, with a `StandardMaterial3D` as `material_override` (the paint function later changes its color). Two dark eyes (small boxes) at x = -0.2 and 0.2, z = -0.51 on the front, because the front of a Godot node is -Z. A `Label3D` named `Label` above the head (y 1.55), billboard mode (always faces the camera), `no_depth_test` so it shows through walls. Stores `_last = position`. Called by Godot when the node enters the tree. Both the player's own cube and the copies run it.

#### `paint(to: int) -> void`
Sets the body color from a hue in degrees (0-359). Does nothing if the hue is the same as before (so it is cheap to call every frame). Uses `Color.from_hsv(to / 360.0, 0.62, 0.97)`. Callers: `main.gd` `on_state` (for the own cube) and `_process` here (for copies). It needs `Body` to exist, so it must not be called before `_ready` ran.

#### `name_it(text: String) -> void`
Sets the 3D label text, only when it changed. Callers: `main.gd` `make_cube` (writes "You") and `_process` here (copies get their real name).

#### `_process(delta: float) -> void`
Runs every frame. If `sync.is_mine()` (this is the player's own cube) it returns at once: the own cube is driven by keys in `main.gd`. For a copy: adds delta to `_clock`; finds the first node in group `party` (the Main node); reads `party.scores.get(sync.owner_id, {})` (the entry of the player who owns this copy: name, score, hue); if present calls `paint` and `name_it`. Then a "hop": if the cube moved more than 0.01 since last frame, and `position.y < 0.05` (on the floor), the body y is `0.5 + abs(sin(_clock*14))*0.12`, else 0.5. Stores `_last`.
Edge cases: if there is no node in group `party`, `info` is empty and nothing is painted (the copy stays white and unnamed). `info.hue` and `info.name` must exist, which `main.gd` `on_state` guarantees.

### `cubes.luau` — the room script of the template "cubes"

The header says it is made by Kumi from a graph (`cubes.kumi.json`), and the code is rewritten on every save, so change the graph, not this file. Kumi is the visual scripting tool of the panel that compiles to Luau (the safe scripting language the room plugin runs). The code runs inside the room on the node; `ansekai` is the global API of the room sandbox. Local names such as `value3`, `key48` are temporary variables made by the generator (do not rename).

Globals: `players` (table: player id to `{hue, score, name}`) and `gems` (table: index 1..6 to a `vector` with x, 0.6, z).

#### `ansekai.start(function(ctx) ... end)`
Runs once when the room is created. Makes empty `players` and `gems`. Loops 1 to 6: picks random x and z in -17..17, stores `vector.create(x, 0.6, z)` in `gems[i]`, and writes the room state key `"gems/" .. i` with `ansekai.room.state.set`. Clients receive these as state changes. The range 17 keeps gems inside the walls (the arena floor is 40 wide, walls at 20.25).

#### `ansekai.on("join", function(ctx, player) ...)`
When a player joins: a random hue 0-359 and `players[player] = {hue, score = 0, name = "Cube"}`. Note: it does not write the room state itself. The state key `players/<id>` is written in the tick, so the player shows up on clients on the next tick.

#### `ansekai.on("leave", function(ctx, player) ...)`
Removes the player from `players` and deletes state key `"players/<id>"`. Clients get it in `change.removed`.

#### `ansekai.on("message", function(ctx, player, message) ...)`
Handles a message the client sent with `room.send`. If the player exists, `message.kind == "hello"`, and the name length is at most 16, then the name is stored as a string. A longer name is ignored silently (the client also limits the edit box to 16). Other messages are ignored.

#### `ansekai.tick(function(ctx, seconds) ...)`
Runs every room tick. For each player: `ansekai.room.sync.position(id)` gives the last accepted position of the player's synced cube (or nil if none). For each gem: if the horizontal distance on x and z is both under 1.1 and the cube's y is under 1.6, the player scores: `score + 1`, the gem moves to a new random place, the new place is written to state `gems/<i>`, `ansekai.room.broadcast` sends `{kind="pick", by=<player>, gem=<i>, at={x,y,z}}` of the old place to everybody, and `ansekai.data.increment(player, "gems", 1)` adds one to the player's saved data counter `gems` (Player Data, kept after the room is gone). Finally the state `players/<id>` is written with hue, score, name. Because the position is the server's accepted one, a cheater cannot just claim a gem. Edge cases: two players on one gem in the same tick: the first in iteration order wins, the gem then moves, so the second no longer matches (the loop reads the updated `gems` entry).

### `main.gd` — the whole game (Main node of `main.tscn`)

`extends Node3D`. `main.tscn` has: `Arena` (Node3D) with `Floor` (40 x 1 x 40 box, at y -0.5) and walls `North`/`South` (41 x 1.6 x 0.5 at z -20.25 / 20.25) and `West`/`East` (0.5 x 1.6 x 41 at x -20.25 / 20.25), all `StaticBody3D` with a child `Shape`; and `Ball`, a `RigidBody3D` (sphere radius 0.6, bounce 0.4, at y 0.6) with an `AnsekaiSync` child (`authority = 1`, which is SERVER, `key = "ball"`). Export Scene (the `AnsekaiWorldExport` tool) sends the still bodies as the "world" of the room: the room then checks every move against the walls and moves the ball itself.

#### Exports and constants

- `@export var url` = `"http://127.0.0.1:4000"`: server address. `@export var game_key` = a 32 hex key of the author's local game: replace it with your game key from the SDK page of the panel. In `_ready`, if `url` is not the default, it wins over the saved one; if `game_key` is not empty it wins over the saved one.
- `TEMPLATE = "cubes"`: the room template name in the panel (same as `cubes.luau`/`cubes.kumi.json`).
- `SPEED = 6.0` m/s walking; `JUMP = 7.5`; `GRAVITY = 22.0`; `PUSH = 0.6` impulse on the ball. The room lets `res://cube.tscn` go 11 m/s, jump included: the template says so, on a server up to Ansekai 1.18 the `max_speed = 11.0` of `cube.tscn`, so 6 horizontal plus the vertical speed stays under it.
- `SETTINGS = "user://cube-party.cfg"`: a `ConfigFile` with section `play`, keys `url`, `key`, `name`. Every window on the machine shares it.

#### Variables
`ansekai` (AnsekaiClient), `room` (AnsekaiRoom or null), `me` (own player id string), `cube` (own cube), `gems` (Dictionary: index string to MeshInstance3D), `scores` (player id to `{name, score, hue}`; cube.gd reads it), `landed`, `view_yaw`, `view_pitch` (start -0.45), `clock`, `camera`, and UI nodes: `front` (the start screen container), `url_edit`, `key_edit`, `name_edit`, `play_button`, `status`, `hud`, `board`, `count_label`, `ping_label`, `toasts`, `hint`.

#### `_ready() -> void`
Adds the node to group `party` (cube.gd finds it by that). Calls `build_world()` and `build_ui()`. Creates `AnsekaiClient.new()` and adds it as a child. Loads the `ConfigFile` and fills the three edit boxes (see rules above). If a profile name is given on the command line, sets `ansekai.storage_path = "user://ansekai-<profile>.json"` so each window has its own saved session (two windows = two players).

#### `profile_name() -> String`
Looks through `OS.get_cmdline_user_args() + OS.get_cmdline_args()` for an argument starting with `--profile=` and returns the rest (cut with `substr(10)`) made safe with `validate_filename()`. Empty string if none. Only `_ready` calls it.

#### `colored(color: Color, emission := 0.0) -> StandardMaterial3D`
Makes a material with the color, roughness 0.45, and glow if `emission > 0` (`emission_energy_multiplier`). Used for walls, ball, towers, gems and burst bits.

#### `build_world() -> void`
Builds all the visuals in code: a procedural sky with `Environment` (filmic tonemap, glow), a `DirectionalLight3D` with shadows, a checkered floor texture from a 2x2 image (nearest filter, uv scale 60), then for each child of `$Arena` it reads `Shape` (must be a `BoxShape3D`) and adds a box mesh of the same size (floor gets the checker material, the walls a blue-gray one). Then a sphere mesh (radius 0.6) as a child of `$Ball` with an orange material; four colored towers in the corners (heights 4 to 7, decoration only); and the `Camera3D` (fov 65, at 0,14,26). It assumes the scene has `Arena`, `Ball` and that every child of `Arena` has a `Shape` of box type, else it crashes.

#### `make_cube() -> void`
Loads `res://cube.tscn`, places it at a random spot (x and z in -8..8), adds it, and calls `name_it("You")`. Its `AnsekaiSync` registers the cube with the room once the client has joined, and removes it when the cube is freed. Called by `play` just before `join`.

#### `make_gem() -> MeshInstance3D`
A 0.5 box turned 45 degrees on two axes (a diamond look) with a bright cyan glowing material. Added as a child and returned. Called by `on_state`.

#### `build_ui() -> void`
Builds the whole UI in code on a `CanvasLayer`. Start screen (`front`): a rounded dark card with title "Cube Party", a lead text, three edit boxes (server; game key with `secret = true`; name with `max_length = 16`), the Play button wired to `play`, a status label (pink) and a keys hint. HUD (`hud`, hidden at first): top-left board panel with `count_label`, `board`, `ping_label`; `toasts` box top-right (x offset -280); a `hint` label "Click to look around" bottom center. Mouse filters are set to ignore so they do not block the game.

#### `toast(text: String, color := Color.WHITE) -> void`
Adds a right-aligned outlined label to `toasts`, then a tween: wait 2.5 s, fade alpha to 0 in 0.6 s, then `queue_free`. Called by `on_state` (a player left) and `on_message` (a gem was taken).

#### `play() -> void` (async, the Play button)
The joining flow. Steps:
1. Empty game key: shows a status message and returns.
2. Saves url, key and name to `SETTINGS`.
3. Sets `ansekai.url` and `ansekai.game_key` (the comment says the client is made with the first call, so fields count until then). Disables the button, status "Connecting...".
4. `await ansekai.me().done`: if not `ok` it calls `stop("Can't reach the server: ...")`. If `body.player == null` (no session saved), `await ansekai.guest().done` makes a guest account; on failure it stops with a hint to turn on Guest in Auth of the game.
5. `me = ansekai.player().id`.
6. `ansekai.request("rooms.list", {"template": TEMPLATE})`: picks the first room whose `players < maxPlayers`. If none (or the list failed), `rooms.create` with the template; on failure it stops with a hint to add the cubes template; else uses `made.body.room.id`.
7. `make_cube()`, `room = ansekai.join(room_id)` and connects the signals: `state_changed` to `on_state`, `message` to `on_message`, `failed`/`closed`/`lost` to `stop(...)` with a message, `joined` to `on_joined`.
Every ansekai call returns an object with a `done` signal; awaiting it gives a result dictionary with `ok`, `body`, `error`, `status`.
Race: pressing Play twice is stopped by `play_button.disabled = true`.

#### `on_joined(_info, _players) -> void`
Sends `{"kind":"hello","name": chosen or "Cube"}` to the room (the Luau `message` handler), hides the start card, shows the HUD, clears the status.

#### `stop(why: String) -> void`
The one place to leave the game after an error or close. Shows `why`, re-enables Play, shows the start card, hides the HUD, sets `room = null`, makes the mouse visible, frees the cube and all gem nodes, clears `gems` and `scores`. (It does not call `room.leave()`; the room is dropped by being set to null. Unclear: whether the room object frees itself on drop; the code does not do it by hand.)

#### `on_state(change: Dictionary) -> void`
The handler of `state_changed`. `change.set` is a dictionary key to value; `change.removed` is a list of keys. Keys `gems/<i>`: make the gem node if new and set its position (value is a Vector3 from the Luau vector). Keys `players/<id>`: store `scores[id]`; for the own id also paint the own cube. Removed `players/<id>`: toast "<name> left" (not for oneself) and erase from `scores`. Finally `update_board()`. Other keys are ignored.

#### `on_message(data) -> void`
Handler of `message` (broadcasts from the room). Only a Dictionary with `kind == "pick"`. Builds who ("You", the name in `scores`, or "A cube"), toasts in cyan for the own player, makes a `burst` at `data.at`, and if the own player took it, squashes up the own cube body (scale 1.35 and back).

#### `burst(at: Vector3) -> void`
Ten small glowing cubes fly out in random upward directions over 0.5 s (tween with parallel, shrink to zero), then `queue_free`.

#### `update_board() -> void`
Sorts `scores` by score descending and writes the top 6 as lines "N. name   score" (own marked "(you)") into `board`, and "N cube(s) in the arena" into `count_label`.

#### `_unhandled_input(event: InputEvent) -> void`
Only while `room != null`. Mouse click captures the mouse; Esc frees it; mouse motion while captured changes `view_yaw` (x * 0.005) and `view_pitch` (clamped -1.2 to -0.1).

#### `_process(delta: float) -> void`
Adds to `clock`. Shows the ping label as milliseconds: `room.ping()` is multiplied by 1000 and rounded (`"%d ms"`), so `ping()` is in seconds; a negative value means unknown and the label is empty. Spins and bobs each gem. Shows the "click to look around" hint when in a room and the mouse is not captured. Calls `follow(delta)`.

#### `_physics_process(delta: float) -> void`
If in a room and a cube exists, `walk(delta)`.

#### `walk(delta: float) -> void`
Reads W/A/S/D by physical keys, makes a direction relative to `view_yaw` (forward is `(-sin yaw, 0, -cos yaw)`), sets horizontal velocity to `direction * SPEED`, turns the cube toward where it goes with `lerp_angle`, jumps on Space only when `is_on_floor()` (velocity.y = `JUMP`, `landed = false`), applies gravity, `move_and_slide()`. Then for each slide collision whose collider is a `RigidBody3D` (the ball) it applies an impulse `-normal * PUSH`. The comment says the room hands the ball to the pushing player for a while. When the cube lands after a jump, a squash tween plays. Walls stop the cube here (they are in the scene) and also in the room (the exported world).

#### `follow(delta: float) -> void`
Third-person camera: target is the cube plus 0.6 up; the camera sits 8 m behind along yaw/pitch and lerps toward it (factor `min(1, delta*8)`), then `look_at(target)`. Before playing (`room == null` or no cube) it circles the arena slowly at radius 26, height 14 looking at the origin.

### `test/e2e.gd` — the plugin against a real server

`extends SceneTree`. Run: `godot --headless --path SDKs/godot/demo --script res://test/e2e.gd -- <url> <game key> <template> [<game id> <deploy key> <template with a world> <template with a ball>]`. The backend's end to end tests run it. The first three args are required; the next four are optional and turn on the world tests (3 args needed for exported+synced, 4 for held). Output: `ok` + exit 0, or `FAILED step: detail` + exit 1.

#### `fail(step: String, detail = "") -> void`
Prints the failure line and `quit(1)`. Callers `return` after it.

#### `_initialize() -> void`
Godot calls it when the SceneTree starts. Sets `Engine.max_fps = 60` (synced body moves go once a frame), makes an `AnsekaiClient` with `url = args[0]`, `game_key = args[1]`, `storage_path = ""` (no session file, a fresh guest each run), `threads = 2`, adds it to `root`. Checks `AnsekaiClient.version()` is not empty and `threads == 2`. Then `run(args[2], args.slice(3))`. It is not awaited, `run` is a coroutine.

#### `run(template: String, worlds: Array) -> void` (async)
The main script, in order:
1. `me()` before any login must be ok with `body.player == null`.
2. Connect `session_changed`, call `guest()`, check `player()` matches, then that the `ANSEKAI_SIGNED_IN` reason was heard. The calls with a code by mail end with `not_signed_in` while nobody is signed in, with `no_email` for a guest and with `code_expired` for a ticket nobody gave. `forgot_password` ends with `mail_off`, the game of the test has no mail account.
3. Content: `load_content("tr_TR")` gives language `"tr"`; `text("menu.play") == "Oyna"`; text templates with `{price}` fill (`"50 altına al"`); default text fallback; `config("shop.gems", 0) == 120`; `config` with float default returns a float; wrong type falls back to the default. (The test expects the game to have this content published by the test setup.)
4. Player Data: `data.set` with a Vector3 inside; `data.get` returns a Vector3 back and whole numbers as ints. A missing key gives error `"key_not_found"`, status 404.
5. Realtime: `subscribe("godot")`, `realtime.set` on `godot/one` = 7, waits up to 300 frames for the `changed` signal, `feed.stop()`.
6. Files: 70000 bytes of `index % 251`, `upload`, `download` whole, `download(id, 10, 5)` (offset 10, length 5 equals `bytes.slice(10, 15)`), `download_file` to `user://godot.copy`.
7. Cancel: `upload` then `ansekai.cancel(call)`: the result error must be `"aborted"`.
8. Room: `find_match(template)`, `join`, waits (600 frames) for `joined` and a state change. `AnsekaiTimeline.create(2)`, two `push`es and `sample(10.5)` must give the middle `[2, 1]`. `room.time() - room.render_time()` must be about 0.1 and `protocol()` not empty. `room.send(...)` with a Vector3 must be ok. `room.leave()`.
9. If 3+ world args: `exported(worlds[0], worlds[1])`, then `synced(worlds[2])`. If 4+: `held(worlds[3])`. Then `print("ok")`, `quit(0)`.
Parameter mapping: `worlds` is `[game id, deploy key, template with a world, template with a ball]`. Note: `exported` is called with `worlds[0], worlds[1]` and `synced` with `worlds[2]`, as the header usage line says.

#### `exported(game_id, deploy_key) -> bool` (async)
Builds a scene in code: StaticBody3D `Floor` (60x1x60 at y -0.5), `Wall` (1x6x20 at x 5), `Hidden` (in group `ansekai_ignore`, so it is skipped), a hero scene (`test/hero.tscn`, a CharacterBody3D, must be left out of the world), and a server ball. Calls `AnsekaiWorldExport.export_scene(scene, "Arena")` and expects `bodies == 2`, `objects == 1`, `keys_given == 1`, and that the ball got a 12-character key. Parses the file bytes: the header has a u32 at offset 8 giving the JSON length, the JSON starts at byte 12; the first object must have the same key, `motion == "dynamic"`, `shape.type == "sphere"`. Then `AnsekaiWorldUpload.send(root, url, game_id, deploy_key, "Godot Arena", bytes)` must be ok with `version == 1`, `world.bodies == 2`, `world.engine == "godot"`. A second upload with a wrong deploy key (`ansekai_dk_wrong`) must fail with status 401. Frees the scene. Note: `version == 1` means the game must have no world with that name before.

#### `synced(template) -> bool` (async)
Two players in one room with a world. Makes a second `AnsekaiClient` (`other`) as a guest, creates a room with `rooms.create`, both join (waits with `until`). Calls: `mine.sync_spawn({prefab:"Crate", data, shape:"box", size, center})`; the other must see it in `sync_objects()` with the same prefab/data and a Quaternion `rotation`; `sync_despawn` removes it for the other. Then `AnsekaiSync.register("res://test/hero.tscn")` and a hero (`hero.tscn`, `max_speed = 6`) with `sync.client = ansekai` and data name "Godot": its copy must appear for the other client (a CharacterBody3D in the tree that is not the hero), and `is_mine()` false, data name kept. It walks the hero to x = 4 at 4.5 m/s (wall near face at 4.5) and the copy must follow within 0.05. Then walks toward x = 7 (through the wall) at 6 m/s for 2 s: `sync.corrected` must fire and the hero must be at x < 4.5 (the room puts it back). If `corrected` has not fired after those 2 s, the hero stands still for up to 5 more s (a `walk` with speed 0) to give the room time to correct it. Last, `hero.free()` and the copy must go away.

#### `ball_scene(key: String, at: Vector3) -> RigidBody3D`
Makes a `RigidBody3D` named `Ball` with a sphere (radius 0.5) and an `AnsekaiSync` named `AnsekaiSync` with `authority = AnsekaiSync.Authority.SERVER`, the given key and `client = ansekai`. Used by `exported` (empty key, so one is generated) and `held`.

#### `held(template) -> bool` (async)
The ball of the scene is the ball of the room. Adds the ball (key "ball"), creates a room, joins, waits until the sync object is found. The ball must be frozen (the room draws it) and not held. Adds a hero at x -3, walks it into the ball (up to 6 s) until `sync.is_held()`: a touch gives the ball to this player and the ball is not frozen. Then walks away to x -4 and waits up to 5 s for the server to take it back (the comment says a second after the last touch). Frees the hero and leaves.

#### `walk(hero, to, speed, seconds) -> bool` (async)
Moves `hero.global_position.x` toward `to` at `speed` m/s for `seconds` of real time (each frame by the real time passed), stops early when the `corrected` signal fires. It connects and disconnects its own handler. Always returns true.

#### `until(condition: Callable, seconds := 20.0) -> bool` (async)
Waits frame by frame until the callable is true; false after the timeout (default 20 s).

### `test/party.gd` — plays Cube Party against a real server

`extends SceneTree`. Two modes:
- `godot --headless --path SDKs/godot/demo --script res://test/party.gd -- export <url> <game id> <deploy key>`
- `... -- play <url> <game key>`
The backend's end to end tests run it twice.

#### `fail(step, detail)` and `until(condition, seconds := 20.0)`
Same as in `e2e.gd`.

#### `_initialize() -> void`
Reads user args, sets `Engine.max_fps = 60`; `args[0] == "export"` calls `export_arena(args[1..3])`, anything else calls `play(args[1], args[2])`.

#### `export_arena(url, game_id, deploy_key) -> void` (async)
Instantiates `main.tscn`, runs `AnsekaiWorldExport.export_scene(scene, "main.tscn")`, frees it. Expects exactly 5 bodies (floor and 4 walls), 1 object (the ball), 0 keys given (the ball already has key `"ball"`). Uploads it as the world "Cube Arena" with `AnsekaiWorldUpload.send`, prints `world <id>` (the caller reads this id) and `ok`.

#### `play(url, game_key) -> void` (async)
Instances `main.tscn`, sets `url` and `game_key`, adds it as the current scene, waits one frame, sets `main.ansekai.storage_path = ""` (a fresh guest) and calls `main.play()`. Waits until the room is joined with 6 gems and own score entry. Waits until the cube's and the ball's `sync_object` are not 0. Walks the cube onto gem "1" and waits up to 5 s for `score >= 1`. Walks toward x = 23 and checks the cube is at x <= 19.75. Note: the helper `walk` sets `position` directly, which does not collide with the local walls, so a cube at 19.75 here is most likely the room putting it back (unclear: the test does not check `corrected` in this step, and where the number 19.75 comes from is not explained in the code). Then sets `main.cube.position.x = 24.0` at once (like a cheater) and expects the `corrected` signal within 5 s and the cube back at x <= 19.75. Prints `ok`.
Note: this test sets the position directly (no physics keys); `main.gd` `walk` is not used. Its own `walk(cube, to, stop)` moves `position` with `move_toward`, not `move_and_slide`.

#### `walk(cube, to, stop) -> void` (async)
Moves the cube by `move_toward` each physics frame at 6 m/s for at most 10 s, until near the target or `stop` is true.

### Other files in the demo folder (read for context)
- `cubes.kumi.json` — the Kumi graph source of `cubes.luau` (nodes like `start`, `forRange`, `room.state.set`...).
- `cube.tscn`, `main.tscn`, `test/hero.tscn` — scenes described above. The hero is a CharacterBody3D with a capsule (radius 0.4, height 1.8) and an `AnsekaiSync` with `max_speed = 6.0`.
- `project.godot` — name "Ansekai Demo", main scene `res://main.tscn`, Godot 4.7 feature flag, and `ansekai/sync/scenes` with `res://cube.tscn`: the scenes copies are made from.
- `addons/ansekai/` — the plugin copy used by the demo (separate parts of the guide).
- `*.uid` files — Godot ids, not edited by hand.

## Settings, constants and limits

| Name | Value | Meaning |
|---|---|---|
| `TEMPLATE` | `"cubes"` | room template in the panel |
| `SPEED` | 6.0 | walk speed m/s |
| `JUMP` | 7.5 | jump velocity |
| `GRAVITY` | 22.0 | gravity |
| `PUSH` | 0.6 | impulse on the ball |
| `SETTINGS` | `user://cube-party.cfg` | saved url, key, name |
| `max_speed` (cube.tscn) | 11.0 | the most a room up to Ansekai 1.18 lets a cube move, the template says it on newer ones |
| `max_speed` (hero.tscn) | 6.0 | same for the test hero |
| name limit | 16 | in `name_edit.max_length` and in the Luau `message` handler |
| gems | 6, x/z -17..17, y 0.6 | in `cubes.luau` |
| gem pick | dx, dz < 1.1 and y < 1.6 | in the tick |
| arena | floor 40x40, walls at +-20.25 | `main.tscn`; `party.gd` expects the cube at x <= 19.75 |
| default url | `http://127.0.0.1:4000` | `main.gd` |
| board rows | 6 | `update_board` |
| toast | 2.5 s then 0.6 s fade | `toast` |
| test timeouts | 20 s default in `until`, 600 frames join, 300 frames realtime | tests |
| upload test size | 70000 bytes | `e2e.gd` |

## Things that bite

- `cubes.luau` is generated. Never edit it; edit the Kumi graph (`cubes.kumi.json`) and save again.
- The default `game_key` in `main.gd` is a local game key of the author; it will not work on your server. Replace it, or clear it so the saved or typed one is used.
- If `url` is left at the default in the Main node, the saved url overrides it; if it is changed, the node wins.
- `cube.gd` needs the node `Main` in group `party` with a `scores` dictionary; without it copies stay white.
- `build_world` crashes if an `Arena` child has no `Shape` child of `BoxShape3D`.
- The walls exist twice: locally in the scene (stops the cube) and in the room via Export Scene (the room's check). If you change one, upload the world again.
- The server template `cubes` must exist in the panel (copy of `cubes.luau`), and Guest login must be on, or `play` stops with a hint.
- Gem positions are written as Luau `vector`; the client receives them as `Vector3` (`on_state` uses `value` as a position directly).
- The speed the room allows must stay above walk speed plus jump speed or the room will put the cube back. It is in the template of the room, `max_speed` only counts on servers up to Ansekai 1.18.
- `stop` frees the cube; the `AnsekaiSync` child removes it from the room.
- A new synced scene must be listed in the project settings or registered, else the other players see nothing and the log warns.
- Tests: `e2e.gd` needs the game to have test content published (tr texts, `shop.gems = 120`) published; `exported` expects the world version to be 1 (a fresh game). `party.gd play` expects the game to have the Cube Arena world and the cubes template.
- `fail()` only quits; callers must `return` straight after, else the test continues.
- Frame-based waits depend on `Engine.max_fps = 60`; running slower can time out.

## How to change it

1. Add a new gem rule or a new score source: change the Kumi graph `cubes.kumi.json` in the panel, save to regenerate `cubes.luau`; if it writes a new state key, read it in `main.gd` `on_state`.
2. Make cubes faster: raise `SPEED` in `main.gd` and the speed of `res://cube.tscn` in the template of the room (keep it above speed plus jump), and `max_speed` in `cube.tscn` for servers up to Ansekai 1.18.
3. Change the arena size: edit shapes in `main.tscn`, export the world again (`AnsekaiWorldExport.export_scene`, upload), change the gem range in the graph, and the corner towers in `build_world`, and the `19.75` checks in `test/party.gd`.
4. Add a new test step to the plugin test: add a block inside `run` in `test/e2e.gd` that ends with `return fail(...)` on error; for world tests add a function like `held` and call it from the `worlds.size()` checks.
5. Show more on the HUD: add the node in `build_ui`, fill it in `update_board` or `_process`.
