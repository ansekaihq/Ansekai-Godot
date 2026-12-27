# godot-demo — part 2: the scripts of the plugin

## What this part is

The GDScript half of the plugin, in `demo/addons/ansekai`. A game copies this folder. The classes `AnsekaiClient` and `AnsekaiRoom` it uses come from the library (guide module `godot-src`). Three things live here: bodies that are the same in every client of a room (`sync/`), worlds the server checks moves against (`world/`), and the editor side of both (`plugin.gd`).

```
own body:   AnsekaiSync._process -> SyncRooms.spawn -> room.sync_spawn (path of its scene)
            every frame -> room.sync_move
other one:  room.sync_spawned -> SyncRooms._make -> is the path in the list of the game?
              yes -> load + instantiate + _become_copy -> _draw every frame
              no  -> a warning that says how to add it, nothing is made
```

## Files

### `sync/sync_rooms.gd` — copies of the bodies of others

The autoload `AnsekaiSyncRooms`. The plugin adds it; without the plugin the first `AnsekaiSync` makes it with `of(tree)`.

The list of scenes:

- `SCENES`: the project setting `ansekai/sync/scenes`, a `PackedStringArray` of paths, in **Project Settings › Ansekai › Sync › Scenes**.
- `register(scene)`: adds a path or a `PackedScene` to the list. Something that is no `res://` scene gives an error and is not added. Games call it as `AnsekaiSync.register`.
- `is_registered(path)`: reads the setting once, then looks the path up. The name another player sends is only ever looked up here: a scene that is not listed is not loaded, not even to look inside it.
- `path_of(scene)`: turns a `uid://`, which the editor may write, into the path.
- `_how_to_list(path)`: the sentence of the warnings that says how to add a scene.

The rooms:

- `_process`: watches every room of every `AnsekaiClient`, lets go of the ended ones.
- `room_of(client)`: the newest joined room, a new own body goes there.
- `spawn(sync, room, options)`: tells the room about an own body. Warns once for each scene when it is not listed, since the others will not see it.
- `_make(data, room)`: an object the room told of. One of the server is found in the scene by its key. One of a player is made from its scene when that is listed and has an `AnsekaiSync` under its body. Anything else is remembered as null and warned of, at most `MAX_MISSING` (16) names for each room.
- `_gone`, `_authority`, `_corrected`, `_end`, `forget`: the object went away, who holds it now, a move was taken back, the room ended, an own body left the tree.

### `sync/ansekai_sync.gd` — the node under a body

`AnsekaiSync`. Exports: `authority` (PLAYER or SERVER), `key`, `prefab`, `max_speed`, `step`, `skin`, `delay`, `only_mine`, `client`. `data` goes to the copies.

- `max_speed`, `step`, `skin` and the first `CollisionShape3D` of the body (`_options`) are what a server up to Ansekai 1.18 checks with. Newer ones take the values of the room template for the path of the scene.
- `register(scene)`: static, the same as in `sync_rooms.gd`.
- `is_mine()`, `is_held()`, `placed(key)`.
- `_process` sends the place of an own or held body every frame and draws every other one with `_draw`. `_correct` puts the body where the room says and emits `corrected`.

### `world/world_export.gd` and `world/world_upload.gd` — a scene as a world

`AnsekaiWorldExport.export_scene(root)` writes the still collision and the bodies of the server into the file of a world.

`AnsekaiWorldUpload.send(owner, url, game_id, deploy_key, name, file)` asks the server for a ticket with the deploy key, then sends the file to the home of the game. `_goes_to(url, home)` decides whether that home counts: with an https server only an https one, and no address with a space or a line end in it. The error is `invalid_url` otherwise. `_call` follows no redirect, the key and the file go only where they were sent.

### `world/deploy_key.gd` — the deploy key on this machine

`read(folder, project)` and `write(folder, project, key)` keep one key for each project in `deploy_keys.cfg`. The folder is closed to other users before the key is written (0700) and the file after (0600), since Godot saves a file as a new one. Windows has no such rights, there the folder of the user keeps others out.

### `plugin.gd` — the editor

Adds the autoload, the menu **Project › Tools › Ansekai: Export Scene...** and the setting with the list of scenes (`_add_setting`). The dialog keeps url, game id and world name in the metadata of the project and the deploy key with `deploy_key.gd` in the folder `ansekai` beside the settings of the editor. `_move_key` takes a key of version 1.4 out of the metadata.

### `test/local.gd` — what the plugin decides by itself

`godot --headless --path demo --script res://test/local.gd`, after one `--import`. It prints `ok` or the step that failed.

- `scenes`: names that are not listed make nothing and load nothing, warnings stop at `MAX_MISSING`, a scene of the setting and a registered one make a copy at its place.
- `addresses`: `_goes_to` with good and bad homes.
- `keys`: a key comes back for its project and only its user opens the file and the folder.
- `closing`: six answers wait and the handler of the first one frees the client, or takes it out of the tree: the others are dropped and nothing else happens.
- `codes`: the class `Server`, a small HTTP server in the script, answers the five calls with a code by mail. It checks what each one sends, the language of the device, that a wrong code changes neither the player nor the session, that a proven email changes `player()` and comes as `ANSEKAI_UPGRADED` once, that `me()` keeps the player the server knows, and that a client may end while an answer waits. The first player has no `verified`, like on a server before 1.21.

## Things that bite

- The list has to be the same in every build of the game that plays together: each client looks a name up in its own list.
- `register` counts for the whole run and has to come before the room tells of an object; a copy that was refused is not made later.
- The path of a scene is its name in the template of the room. Moving the scene in the project changes it.

## How to change it

1. Let a new scene be synced: add an `AnsekaiSync` under its body, list the scene, give its path a shape and a speed in the template of the room.
2. A new field for the copies: put it in `data` before the body reaches the room.
3. A new setting of the plugin: add it in `_add_setting` with its initial value, read it with `ProjectSettings.get_setting` and a fallback, since the plugin may be off.
