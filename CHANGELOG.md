# Changelog

## 1.6.0

- On Ansekai-Native 1.5.0.
- Added: `forgot_password` and `reset_password`, `verify_email`, `change_email` and `confirm_email`. The codes come from the mail account a game connects in the panel, in the language of the device unless the game names one. The player has `verified` once the email is proven, `session_changed` tells it with `ANSEKAI_UPGRADED`. Needs a server of 1.21.
- Changed: `me()` keeps the player it gets on the device, so an email that was proven on another device shows in `player()` too.
- Tests: `demo/test/local.gd` checks what these calls send with a small server of its own.

## 1.5.1

- On Ansekai-Native 1.4.2.
- Fixed: a new connection carries no call before the server answered on it once. On a network that lets a connection open and swallows what goes on it no write is lost there anymore, the calls go over HTTP meanwhile and a room takes its WebSocket after 4 seconds.
- Fixed: a connection that didn't open or fell silent rests for a minute and is tried again then. WebTransport too, it was off for the life of the client.
- Fixed: calls to a module that takes only its own connection end within `timeout_ms` when the network blocks it, and calls of other modules go on meanwhile.
- Fixed: a download over a connection the network swallows goes over HTTP after 2 seconds, each waited its whole time.
- Fixed: realtime waits longer after every connection that ends soon after it opened, it asked again without a pause.

## 1.5.0

- Sync, **you have to do something**: a copy of the body of another player is only made from a scene your game listed. Add every scene with an `AnsekaiSync` that players make, like the character, to **Project Settings › Ansekai › Sync › Scenes**, or call `AnsekaiSync.register("res://hero.tscn")` before joining a room, in every build. Until then the others don't see that body; the log says which scene is missing and how to add it, also on the client of the player who made it.
- Sync: the shape, the speed, the step and the skin a room checks a body with come from the template of the room in the panel, for the path of its scene, on servers after Ansekai 1.18. `max_speed`, `step`, `skin` and the `CollisionShape3D` of the node only count on older ones.
- Sync: a `prefab` the editor wrote as a `uid://` goes to the room as its path.
- Changed: a call that left before its connection broke ends with the new error `connection_lost`, the server may have run it. Calls that change something, uploads too, are never sent twice by the SDK. After `connection_lost` and `timeout` a game reads what is there before it repeats a write like `data.increment`; after `network_error` no server ran the call.
- Changed: the client stops uploads, downloads and waits in line at once when it leaves the tree and holds the game up for 3 seconds at most.
- Changed: the answer of a sign in that a newer sign in or sign out overtook signs nobody in and ends with `aborted`, and no signal of a room comes after `leave()`.
- Fixed: a handler of any signal of a request, a room, a subscription or the client may free the AnsekaiClient or change the scene.
- Fixed: `input()` and `sync_move()` never wait for the network.
- Security: the deploy key of Export Scene moved out of the project, into `ansekai/deploy_keys.cfg` beside the settings of the editor, a file only its user reads. One kept by an older version moves there the next time the dialog opens.
- Security: with a server over HTTPS a world only goes to a home over HTTPS, `AnsekaiWorldUpload.send` ends with `invalid_url` otherwise, and it follows no redirect.
- Tests: `demo/test/local.gd` checks the list of scenes, the addresses, the deploy key and a client that ends in a handler without a server.
- CI: the actions, godot-cpp and Ansekai-Native are named by their commit, and only the job of a release may write.

## 1.4.0

- On Ansekai-Native 1.4.0, with the objects of the world a player holds after a touch.
- Demo: Cube Party moves its cubes as synced bodies, `cube.tscn` with an AnsekaiSync, and the room counts a gem by where it accepted the cube. The arena is in `main.tscn` for Export Scene, with a ball the room moves and the cubes push. `test/party.gd` plays it against a server.
- Bodies of the server: `AnsekaiSync` has the `authority` SERVER for a body placed in the level, like a ball or a door, with a `key` Export Scene gives it. Export Scene sends it with the world as an object that moves, a room moves it with physics and every client draws it; a player that touches it holds it and moves it with the physics of Godot until the room takes it back. `AnsekaiRoom` has the signal `sync_authority`.

## 1.3.0

- On Ansekai-Native 1.3.0, with its synced objects.
- Worlds: the plugin has **Project › Tools › Ansekai: Export Scene...**, it sends every `CollisionShape3D` of a `StaticBody3D` in the edited scene, boxes, spheres, capsules, cylinders, convex and concave shapes and heightmaps, to Worlds of the game with a deploy key that writes, kept in the metadata of the editor. The group `ansekai_ignore` leaves a node out.
- Sync: an `AnsekaiSync` node makes the body over it the same in every client of the room with no code, sends where it is every frame, makes the same scene for the bodies of others through the autoload `AnsekaiSyncRooms` and draws them a little behind the room, and puts its own body where the room says when the server took a move back. `AnsekaiRoom` has `sync_spawn`, `sync_move`, `sync_sample`, `sync_despawn`, `sync_objects`, `is_joined` and `is_ended`, with the signals `sync_spawned`, `sync_despawned` and `sync_corrected`; `AnsekaiClient` has `rooms()` and `room_joined`.

## 1.2.2

- Security: on Ansekai-Native 1.2.2, `insecure_tls` skips the check of a certificate only for localhost and 127.x, any other host is checked; a game given over HTTPS never takes a home over plain HTTP.

## 1.2.1

- Security: on Ansekai-Native 1.2.1, the session file is written for the user of the machine alone and a UDP link proves a new network of the device to the server.
- CI: the workflows only read by default, a job that publishes asks for more itself, and no checkout leaves its token for the steps after it, so a script of a dependency can't take it.
- The README lists `get_content_language()` and `get_content_version()`.

## 1.2.0

- Content: `load_content(language)` gets the texts and remote config the panel published, `text(key, params)` and `config(key, fallback)` read them. On Ansekai-Native 1.2.0.

## 1.1.0

- Google sign in: `google(id_token)` signs in with the ID token the game got from Google, `upgrade_google(id_token)` gives a guest the Google account and keeps its id. On Ansekai-Native 1.1.0.

Earlier versions are on the releases page of GitHub.
