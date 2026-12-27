# Ansekai for Godot

A GDExtension for Godot 4.5 and newer. The native SDK is built into it, so a game ships one library for each platform and needs nothing else. Every call returns an `AnsekaiRequest` to `await`, rooms and the Realtime Database talk in signals, and a `Vector3` goes to the server and comes back as one.

```gdscript
@onready var ansekai: AnsekaiClient = $Ansekai

func _ready():
	ansekai.url = "https://ansekai.dev"
	ansekai.game_key = "key from the SDK page of the panel"

	var result = await ansekai.guest().done

	if not result.ok:
		print(result.error)   # like "method_disabled" or "network_error"
		return

	await ansekai.request("data.set", {"key": "spot", "value": Vector3(1, 2, 3)}).done
	var spot = (await ansekai.request("data.get", {"key": "spot"}).done).body.entry.value   # a Vector3
```

Add an **AnsekaiClient** node to a scene, or to a scene that is an autoload so every scene reaches it. Its settings are `url`, `game_key`, `storage_path`, `timeout_ms`, `threads` (calls that can wait on the network at once, 3), `ca_pem` and `insecure_tls`, they count until the first call makes the client. `AnsekaiClient.version()` is the version of the native SDK inside. It runs the callbacks of the SDK in its `_process`, so every signal and every `await` comes on the main thread. The session stays in `user://ansekai.json` and comes back on the next run.

## Calls

A result is a Dictionary: `ok`, `error` (empty when it worked), `status`, `retry_after` and `body`, the answer of the server as the docs of each module show it, like `{"entry": {"key", "value", ...}}` for `data.get`. Whole numbers come back as ints, a `{"$v": [x, y, z]}` of the server as a `Vector3`.

| Method | Does |
| --- | --- |
| `guest()`, `login(email, password)`, `register(email, password)`, `upgrade(email, password)`, `logout()`, `me()` | Auth, the signal `session_changed(reason, player, error)` tells every change, like a session the server ended |
| `google(id_token)`, `upgrade_google(id_token)` | Google sign in with the ID token the game got from a Google sign in plugin of its platform. The game needs Google on and the client ID in the panel, `upgrade_google` gives a guest the account and keeps its id |
| `forgot_password(email, language = "")` | Mails a code to a player who forgot the password, `body.ticket` goes to `reset_password`. The answer is the same for an email nobody has. The game needs a mail account in the panel, `mail_off` says that it has none |
| `reset_password(ticket, code, password)` | Sets a new password with the ticket and the code. Every session of the player ends, sign in with the new password after it |
| `verify_email(language = "")` | Mails a code to the signed in player, `body.ticket` goes to `confirm_email` |
| `change_email(email, password, language = "")` | Asks to move the account to another email, a wrong password is `invalid_credentials`. With `body.currentCode` true the old address got a code too, `confirm_email` needs both |
| `confirm_email(ticket, code, current_code = "")` | Finishes either of the two, `verified` of the player is true then. A wrong code is `wrong_code`, after five of them or when its time is over `code_expired` |
| `player()` | The signed in player without asking the server, `null` when nobody is: `id`, `email` (`null` for a guest), `guest` and `verified`, true once the player proved the email. A server before 1.21 doesn't send `verified` and a session from that time has none until `me()`, `player().get("verified", false)` reads it safely |
| `request(method, params)` | Any method of a module: `data.get`, `realtime.set`, `plugins.call`, `cache.increment`, `storage.list` and every other one |
| `subscribe(path)` | An `AnsekaiSubscription`, its signal `changed(path, value, deleted, revision)` gives what is there and every change, `stop()` ends it |
| `find_match(template, region = "")` | Waits in line, the body is the room matching opened, join it by its `id` |
| `join(room_id, binary = true)` | An `AnsekaiRoom` |
| `listen_assigned()` | The signal `assigned(room)` when code of the game sends this player to a room |
| `upload(bytes, options)`, `upload_file(path, options)` | A file of the player, options are `name`, `access`, `folder`, `contentType`, or `id` to replace one |
| `download(file_id, offset = 0, length = 0)`, `download_file(file_id, path)` | The bytes as a `PackedByteArray`, or straight to a path like `user://save.bin`. A broken download to a path goes on where it stopped |
| `transfer_progress(request)` | `running`, `done` and `total` of an upload or a download |
| `cancel(request)` | Stops a call, it ends with `aborted` |
| `load_content(language = "")` | Gets the texts and remote config of the Content page, in the language of the device by default. `ok` is false with `no_content` while the game published nothing |
| `text(key, params = {}, fallback = "")`, `has_text(key)` | A text, `{name}` in it takes `params.name`. A missing key gives the fallback, or the key itself |
| `config(key, fallback)` | A value of remote config, the fallback when it is missing or of another type |
| `get_content_language()`, `get_content_version()` | What `load_content` got |

A call that got no answer has `status` 0. After `network_error` no server ran it, after `connection_lost` and `timeout` one may have: read what is there before a write like `data.increment` goes again, the plugin never repeats one by itself. The handler of any signal may free the client or change the scene.

## Codes by mail

```gdscript
var ticket := ""

func _on_forgot_pressed():
	var asked = await ansekai.forgot_password($Email.text).done

	if asked.ok:
		ticket = asked.body.ticket
	elif asked.error == "mail_off":
		print("this game has no mail account in the panel")

func _on_code_entered(code: String):
	var reset = await ansekai.reset_password(ticket, code, $Password.text).done

	if reset.ok:
		await ansekai.login($Email.text, $Password.text).done
	else:
		print(reset.error)   # like "wrong_code" or "code_expired"
```

A code counts for 30 minutes and with the ticket of the call that asked for it, so keep the ticket until the player typed the code. The mail is in Turkish on a Turkish device and in English on every other one, name a language like `"tr"` to change that. `confirm_email` changes the player and keeps the session: `session_changed` comes with `ANSEKAI_UPGRADED`, after a change of the email every other session of the player ends. An email that was proven on another device shows in `player()` after `me()`. An account that only has Google proves its email before it changes it, `verify_first` says so. The calls need a server of Ansekai 1.21.

## Content

```gdscript
await ansekai.load_content().done
$Play.text = ansekai.text("menu.play")
$Price.text = ansekai.text("shop.buy", {"price": 120})
var gems: int = ansekai.config("shop.gems", 100)
```

The device keeps the last version in the session file: a start with nothing new is one small request, a start offline gets the kept one. A player gets its own language, then its base like `tr` for `tr_TR`, then the default one of the game, and a text missing in a language holds the default one. No player has to be signed in.

## Rooms

```gdscript
var matched = await ansekai.find_match("duel").done
var room := ansekai.join(matched.body.id)

room.joined.connect(func(info, players): print("in the room"))
room.state_changed.connect(func(change): print(change.set))
room.message.connect(func(data): print(data))
room.closed.connect(func(reason, result): print(reason))

func _physics_process(delta):
	room.input({"kind": "move", "at": position})
```

| Member | Does |
| --- | --- |
| `send(message)` | A message the code of the room hears in `ansekai.on("message")`, `await` its `done` to know it was taken |
| `input(message)` | The same without waiting, for every frame |
| `state()` | Everything the code wrote with `ansekai.room.state` |
| `time()`, `render_time(delay = 0.1)`, `ping()` | The clock of the room, the moment others are drawn at, the round trip in seconds |
| `protocol()` | `websocket`, `webtransport`, `tcp` or `udp` |
| `leave()` | Leaves the room |
| `is_joined()`, `is_ended()` | True from `joined` until the room ends or this player leaves it, and once it ended |
| `sync_spawn(options)` and the other `sync_` calls | Synced bodies, see below |
| Signals | `joined`, `message`, `state_changed`, `closed`, `kicked`, `lost`, `failed`, `sync_spawned`, `sync_despawned`, `sync_corrected` |

Others move smoothly on a timeline drawn at the render time of the room, and a shot sent with that time is checked by the room against the same moment:

```gdscript
var enemy := AnsekaiTimeline.create(4)   # x, y, z and a turn

func on_state(change):
	var them = change.set.get("players/" + enemy_id)
	if them:
		enemy.push(change.time, [them.at.x, them.at.y, them.at.z, them.yaw])

func _process(delta):
	var now := enemy.sample(room.render_time(), 1 << 3)   # the fourth number is an angle
	if not now.is_empty():
		enemy_node.position = Vector3(now[0], now[1], now[2])
		enemy_node.rotation.y = now[3]
```

## Worlds and synced bodies

A room can check where players go. Turn the plugin on in **Project › Project Settings › Plugins**, open a level and choose **Project › Tools › Ansekai: Export Scene...**: every `CollisionShape3D` of a `StaticBody3D` goes to **Worlds** of the game, boxes, spheres, capsules, cylinders, convex and concave shapes and heightmaps. It needs the id of the game and a deploy key of it that writes, from **Settings › Deploy keys** in the panel; the key stays on your machine beside the settings of the editor, in `ansekai/deploy_keys.cfg` that only your user reads, never in a file of the project. The world goes to the home of the game, over HTTPS whenever the server is. A node in the group `ansekai_ignore` is left out with everything under it. The world is locked in the panel and the next export of the same name is its next version. Pick it in the **World** card of a room template and publish.

Put an **AnsekaiSync** node under the body of a scene a player makes while the game runs, like its character, and that body is the same in every client of the room without a line of code. Once a client of the game joined a room, the node tells the room about the body and sends where it is every frame; the other clients make the same scene and move it smoothly a little behind the room.

They only make scenes your game listed, whatever another player names. Add each one, like `res://hero.tscn`, to **Project › Project Settings › Ansekai › Sync › Scenes**, the list is there once the plugin is on, or register it in code before joining a room:

```gdscript
func _ready():
	AnsekaiSync.register("res://hero.tscn")   # or a PackedScene
```

A scene that is missing in the list is named in the log, with the way to add it.

In a room with a world the server checks every move: a way through a wall, a place inside one, too much speed or a jump is taken back, the body is put where the server last accepted it and the code of the room hears a `cheat` with how suspicious the player is. What it checks with is set in the panel: the template of the room has the shape, the speed, the step and the skin for the path of each scene. A server up to Ansekai 1.18 takes them from the node and the first `CollisionShape3D` of the body, a capsule, a cylinder, a sphere or a box.

| AnsekaiSync | |
| --- | --- |
| `prefab` | The scene other clients make, the one the body is the root of when it is empty |
| `max_speed` | Up to Ansekai 1.18: meters a second at most, 0 checks no speed. The template of the room decides on newer servers |
| `step` and `skin` | Up to Ansekai 1.18: stairs as high as the step and a wall as close as the skin are no hit. The template of the room decides on newer servers |
| `only_mine` | Turned off on the copies of others, like the script that reads the keys or a camera |
| `client` | The client whose rooms it goes to, the first `AnsekaiClient` of the game when empty |
| `authority`, `key` | PLAYER for what a player makes, SERVER for a body of the level; Export Scene gives a body of the server its key |
| `data`, `corrected` | JSON the copies get, and the signal of the moment the room put the body back |
| `AnsekaiSync.register(scene)` | Lets copies of a scene be made, like the list in the project settings |

A body placed in the level that every client shares, like a ball, a crate or a door, gets an **AnsekaiSync** with the `authority` **SERVER**. Export Scene gives it a `key` and sends it with the world as an object that moves: dynamic for a `RigidBody3D` that isn't frozen, kinematic otherwise, so the code of the room moves it like a door with `ansekai.room.world:object(key):moveTo`. In a room the server moves it with physics and every client draws it. A player whose body touches a dynamic one holds it for a while: the `RigidBody3D` moves with the physics of Godot at once on that client, the server checks those moves like any other, and a second after the last touch the server moves it again. `is_held()` says when this player holds it, `AnsekaiRoom` has the signal `sync_authority`.

The autoload `AnsekaiSyncRooms`, which the plugin adds, makes the copies of others, also in a client that has no synced body of its own. A copy is made only from a listed scene with an **AnsekaiSync** in it. Synced bodies need the binary format of rooms, the default of `join`. `AnsekaiRoom` has the same as calls, `sync_spawn`, `sync_move`, `sync_sample`, `sync_despawn` and `sync_objects`, with the signals `sync_spawned`, `sync_despawned` and `sync_corrected`.

## The demo: Cube Party

`demo` is a small game for many players: every player is a cube in one arena, the room drops glowing gems and the first cube on one gets the point. The cubes are synced bodies, the room checks every move against the walls of the arena, and a ball in the middle is moved by the room and pushed by the cubes.

| File | What it shows |
| --- | --- |
| `main.tscn` | The arena as still bodies Export Scene sends, and a ball with an **AnsekaiSync** of the authority Server |
| `cube.tscn`, `cube.gd` | The cube of a player: a `CharacterBody3D` with an **AnsekaiSync**, the copies of other players come from the same scene |
| `main.gd` | Signing in as a guest, finding an arena with room with `rooms.list` or opening one with `rooms.create`, `join`, walking with `move_and_slide`, the gems and scores from the state of the room |
| `cubes.kumi.json`, `cubes.luau` | The room template drawn in Kumi: gems the room places, the first cube on a gem gets it by where the room accepted the cube with **Synced position**, and the gems of a player in Player Data |

1. In the panel, turn on **Guest** in **Auth** of the game.
2. In **Rooms**, create a template called `cubes`, paste `cubes.luau` and switch the editor to **Kumi**, it draws the graph. Set the tick rate to 16, turn on **Players can open rooms** and **Close when it stays empty**.
3. Open `demo` in Godot, open `main.tscn` and choose **Project › Tools › Ansekai: Export Scene...** with a deploy key that writes. In the **World** card of the `cubes` template pick the world, then publish the template. Without a world the cubes still play, but nothing checks the walls and there is no ball. In the synced objects of the template, give `res://cube.tscn` a box of 1 x 1 x 1 with its center at 0, 0.5, 0 and 11 meters a second.
4. Optionally add `gems` as a **Server** key in **Player Data**, so only the room counts gems.
5. Build the plugin, select the Main node and put the game key of your game in it, then run. Open it twice, or on two machines, and both cubes are in the same arena.

## Install

Search for Ansekai in the **AssetLib** tab of the Godot editor and install it, or download `ansekai-godot-<version>.zip` from the [releases](https://github.com/ansekaihq/Ansekai-Godot/releases) and copy its `addons/ansekai` into your project. Turn the plugin on in **Project › Project Settings › Plugins** if Godot asks. It has the libraries of Windows, macOS, Linux (x86_64 and arm64), Android and iOS. A web export can't load it yet, a game in the browser uses the Web SDK.

On macOS a downloaded library may be held back as unsigned the first time: run `xattr -dr com.apple.quarantine addons/ansekai` in the project once.

## Build

The plugin is built with CMake, godot-cpp and the native SDK come by themselves: next to it when this repository sits in `SDKs/godot` of Ansekai, from `ANSEKAI_NATIVE_DIR` when that names a checkout of [Ansekai-Native](https://github.com/ansekaihq/Ansekai-Native), or from GitHub at the commit `CMakeLists.txt` names. On a Mac with Xcode:

```sh
brew install cmake ninja
./build-macos.sh
```

That puts `libansekai.macos.template_debug.universal.dylib` and the release one in `demo/addons/ansekai/bin`. On Linux, with CMake, Ninja, a C++ compiler, Git and Python 3:

```sh
for target in template_debug template_release; do
    cmake -S . -B build/$target -G Ninja -DCMAKE_BUILD_TYPE=Release -DGODOTCPP_TARGET=$target
    cmake --build build/$target
done
```

On Windows, with Visual Studio 2022 or newer and its **Desktop development with C++**, which brings CMake, and with Git and Python 3, in PowerShell:

```powershell
foreach ($target in "template_debug", "template_release") {
    cmake -S . -B build/$target -A x64 "-DGODOTCPP_TARGET=$target"
    cmake --build build/$target --config Release
}
```

That puts `libansekai.windows.template_debug.x86_64.dll` and the release one in `demo/addons/ansekai/bin`. Python generates the bindings of godot-cpp on every platform.

A game copies `demo/addons/ansekai` into its own project. The library exports only the entry Godot calls, the Mbed TLS inside never meets the one of Godot.

`demo/test/e2e.gd` runs the plugin against a real server without a screen, the end to end tests of the backend run it when `ANSEKAI_E2E_GODOT` names a Godot. `demo/test/local.gd` needs no server: `godot --headless --path demo --script res://test/local.gd` prints `ok`.

## Documentation

- [Guide](guide/README.md), Turkish [guide/README.tr.md](guide/README.tr.md): every module, file and function in plain words, next to the `ARCHITECTURE.md` files
- [CONTRIBUTING.md](CONTRIBUTING.md), Turkish [CONTRIBUTING.tr.md](CONTRIBUTING.tr.md): how to change the code and send it
- [Threat model of Ansekai](https://github.com/ansekaihq/Ansekai/blob/main/THREAT_MODEL.md): what is trusted, what is attacked and what stops it
