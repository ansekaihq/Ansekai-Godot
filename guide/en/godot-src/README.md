# godot-src: module index

## What this module is

Ansekai is a game backend: accounts, data, rooms, files and content for games. Tsunagi is its io_uring network engine (the server side, not used here). This module is `src/` of the repo Ansekai-Godot: the Godot plugin of Ansekai.

The plugin is a GDExtension. That is a native shared library (`.so`, `.dll`, `.dylib`) that Godot loads at start and that adds new classes to the engine. It is written in C++ with godot-cpp, the official C++ bindings of Godot.

The plugin does not speak the network protocol itself. It wraps the native SDK (repo Ansekai-Native, header `ansekai/ansekai.h`), which is built into the plugin as a static library. The plugin only does the Godot side:

- turns Godot values into JSON text and back (`wire`),
- turns SDK callbacks into Godot signals and awaitable requests,
- runs the SDK poll once per frame, so everything happens on the main thread.

## Where it sits in the system

```
GDScript game code
   |  (await client.guest().done, room.message signal, ...)
   v
src/  (this module: AnsekaiClient, AnsekaiRequest, AnsekaiRoom, AnsekaiSubscription, AnsekaiTimeline)
   |  (C API: ansekai_call, ansekai_join, ansekai_poll, ...)
   v
Ansekai-Native SDK (static, inside the same library)
   |  (HTTP / WebSocket / WebTransport / TCP / UDP, TLS)
   v
Ansekai server (main and node servers)
```

- Who calls it: Godot itself (it loads the library and calls `ansekai_library_init`) and then game scripts, plus the addon scripts in `demo/addons/ansekai/sync` (AnsekaiSync nodes find the client through the group `ansekai_clients`).
- What it calls: godot-cpp (Godot API) and the native SDK C API.

## File to part table

All details are in [part-1.md](part-1.md).

| File | What it holds | Where |
|---|---|---|
| `CMakeLists.txt` | Builds the shared library, fetches godot-cpp and the native SDK, hides symbols | [part-1](part-1.md#ansekaisdksgodotcmakeliststxt--builds-the-shared-library) |
| `build-macos.sh` | Builds the universal (arm64 + x86_64) Mac library | [part-1](part-1.md#ansekaisdksgodotbuild-macossh--builds-a-universal-mac-library) |
| `src/register_types.cpp` | Entry `ansekai_library_init`, registers the five classes | [part-1](part-1.md#ansekaisdksgodotsrcregister_typescpp--the-entry-point-and-class-registration) |
| `src/exports.map`, `src/exports.txt` | Linker lists: export only `ansekai_library_init` (Linux/Android, Apple) | [part-1](part-1.md#what-this-part-is) |
| `src/wire.hpp`, `src/wire.cpp` | Variant to JSON and back (`$v` wrapper for Vector3, whole floats to ints) | [hpp](part-1.md#ansekaisdksgodotsrcwirehpp--declares-the-json-conversion), [cpp](part-1.md#ansekaisdksgodotsrcwirecpp--godot-values-to-sdk-json-and-back) |
| `src/request.hpp`, `src/request.cpp` | `AnsekaiRequest`: one async call, signal `done` | [part-1](part-1.md#ansekaisdksgodotsrcrequesthpp-and-requestcpp--one-call-to-the-server) |
| `src/client.hpp`, `src/client.cpp` | `AnsekaiClient` node: settings, auth, calls, content, uploads, matchmaking | [part-1](part-1.md#ansekaisdksgodotsrcclienthpp-and-clientcpp--the-node-that-owns-everything) |
| `src/room.hpp`, `src/room.cpp` | `AnsekaiRoom`: events as signals, messages, AnsekaiSync calls | [part-1](part-1.md#ansekaisdksgodotsrcroomhpp-and-roomcpp--a-room-this-player-joined) |
| `src/subscription.hpp`, `src/subscription.cpp` | `AnsekaiSubscription`: a Realtime Database listener | [part-1](part-1.md#ansekaisdksgodotsrcsubscriptionhpp-and-subscriptioncpp--a-realtime-database-listener) |
| `src/timeline.hpp`, `src/timeline.cpp` | `AnsekaiTimeline`: smoothing of snapshots | [part-1](part-1.md#ansekaisdksgodotsrctimelinehpp-and-timelinecpp--smoothing-of-other-players) |
| settings and constants | defaults, limits, error strings | [part-1](part-1.md#settings-constants-and-limits) |
| pitfalls | things that bite | [part-1](part-1.md#things-that-bite) |
| recipes | how to change it | [part-1](part-1.md#how-to-change-it) |

Architecture of the module (flows, threads, failure, tests): [../../../src/ARCHITECTURE.md](../../../src/ARCHITECTURE.md).

## Key concepts

- **Room**: a live match on the server with its own code, state and players. `AnsekaiRoom` is the player's side of it.
- **Plugin (server side)**: Luau code that runs in a room; here called "the code of the room".
- **Sync (AnsekaiSync)**: opt-in synchronisation of moving objects between players, with server checks (anti-cheat). Needs the binary room format.
- **World**: the static scene (walls, floor) the server uses to check moves.
- **Realtime Database (RTDB)**: a tree of values; a subscription hears changes at a path.
- **Handle**: a number the native SDK gives for a room or subscription.
- **Poll**: the SDK queues events; `ansekai_poll` runs the callbacks on the calling thread. The node calls it in `_process`.
- **Pending**: a small record the client keeps for each running call (owner, request, flags). Raw `new`/`delete`.
- **Content**: texts and remote config published in the panel, loaded by `load_content`.
- **`$v` wrapper**: how a Vector3 travels as JSON: `{"$v":[x,y,z]}`.

## Reading order for a newcomer

1. "What this part is" and "How it works from start to finish" in [part-1.md](part-1.md#how-it-works-from-start-to-finish).
2. `register_types.cpp`, then `request` (the smallest class).
3. `wire` (the data rules), then `client` (the big one: `native`, `begin`, `on_done`, `close`).
4. `room`, `subscription`, `timeline`.
5. [Things that bite](part-1.md#things-that-bite), then [ARCHITECTURE.md](../../../src/ARCHITECTURE.md), then the recipes [How to change it](part-1.md#how-to-change-it).
6. Last, `CMakeLists.txt` and `build-macos.sh`.
