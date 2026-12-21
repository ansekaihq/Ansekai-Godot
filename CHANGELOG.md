# Changelog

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
