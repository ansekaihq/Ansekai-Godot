# Architecture of src (the Godot plugin)

Detailed per-function notes: [../guide/en/godot-src/part-1.md](../guide/en/godot-src/part-1.md). Index: [../guide/en/godot-src/README.md](../guide/en/godot-src/README.md). Turkish: [ARCHITECTURE.tr.md](ARCHITECTURE.tr.md).

## What it is

A GDExtension (native library) for Godot 4.5 and later. It adds five classes: `AnsekaiClient` (a Node), and `AnsekaiRequest`, `AnsekaiRoom`, `AnsekaiSubscription`, `AnsekaiTimeline` (RefCounted). Ansekai is the game backend; the real work (network, TLS, protocols) is in the native SDK from the repo Ansekai-Native, linked statically. This module is a thin Godot layer.

## Parts and how they talk

```
            register_types.cpp  (ansekai_library_init, registers the 5 classes)

 GDScript --> AnsekaiClient (Node) ----owns----> native ansekai_client*  (SDK)
                |   |   |
                |   |   +-- pending_  : set of Pending {owner, request, bytes, content}
                |   +------ rooms_    : vector of Ref<AnsekaiRoom>
                |   +------ subscriptions_ : map handle -> Ref<AnsekaiSubscription>
                |
                +-- begin() -> AnsekaiRequest (signal done)
                +-- join()  -> AnsekaiRoom    (signals)
                +-- subscribe() -> AnsekaiSubscription (signal changed)

 AnsekaiTimeline  : stands alone, wraps ansekai_timeline (no client)
 wire.cpp         : to_json / from_json, used by client, request, room, subscription
```

- `AnsekaiRoom` and `AnsekaiSubscription` talk to the SDK through their owner (`owner_->native()`). After `detach()` they do nothing.
- `AnsekaiRequest` is only a result holder; the client creates it and finishes it.

## Main data flows

### An async call

```
guest() -> request("auth.guest", {}) -> to_json(params)
        -> begin(bytes, launch, content)
             no client?  -> fail_later("invalid_key" | "network_error")
             new Pending; id = launch(client, on_done, pending)
             id == 0?    -> delete Pending, fail_later("invalid_request")
             else        -> pending_.insert, request.set_id(id)
 ... frames pass; _process -> ansekai_poll(client_)
 SDK -> on_done(user, result)
        -> pending_.erase, AnsekaiRequest::result_of (from_json body or raw bytes)
        -> content call? store/clear content_
        -> delete Pending, request->finish(result) -> emit done
 game: await request.done continues
```

### A room

```
join(room, binary) -> ansekai_join -> AnsekaiRoom attached, kept in rooms_ , emit room_joined
poll -> AnsekaiRoom::on_event(type) -> signal: joined / message / state_changed /
        closed / kicked / lost / failed / sync_spawned / sync_despawned /
        sync_corrected / sync_authority
send()/sync_spawn()/sync_despawn() -> begin(...) -> request;  input()/sync_move() -> direct SDK call, bool
```

### Data conversion

```
Variant --wire::out--> (Vector3 -> {"$v":[x,y,z]}) --JSON.stringify--> text --> SDK
SDK text --JSON.parse_string--> wire::in (whole float -> int, {"$v":[3 numbers]} -> Vector3) --> Variant
```

## State and where it lives

- Memory only. This module has no database and writes no file itself.
- The session (login) file is written by the native SDK at `storage_path` (default `user://ansekai.json`, empty means not saved). The plugin only turns `user://` and `res://` into real paths (`disk`).
- In `AnsekaiClient`: settings (url, game_key, storage_path, timeout_ms, ca_pem, insecure_tls, threads), `client_`, `failed_`, `content_` (version, language, texts, config), `pending_`, `rooms_`, `subscriptions_`.
- In `AnsekaiRoom`: handle, owner, joined/ended flags, `others_` (sync objects of other players by object number).
- Settings are read once, when the first call makes the native client (`native()`).

## Threads and locks

- The plugin has no threads and no locks of its own.
- The SDK may use worker threads for network (`threads` setting, default 3), but all callbacks to the plugin run inside `ansekai_poll`, called from `AnsekaiClient::_process` on the Godot main thread.
- So every signal, await and container change happens on the main thread. Do not call client methods from other threads (unclear: the SDK header may allow some; the plugin does not guard anything).
- `AnsekaiTimeline` belongs to one thread, per the SDK header.

## How it fails and recovers

- A failed call gives a result Dictionary with `ok` false and an `error` string; local failures have status 0: `invalid_key`, `network_error`, `invalid_request`, `room_not_found`. A call that left and got no answer ends with `connection_lost` or `timeout`, the server may have run it.
- A handler of any signal may free the client or take it out of the tree: the answers that wait are dropped, the SDK ends once the poll is over.
- `fail_later` answers on the next idle frame, so `await` set up right after the call still hears it.
- If the native client cannot be made, `failed_` is set and `native()` returns null at once; setting `url` or `game_key` resets it.
- Rooms report `lost` (connection dropped), `failed`, `closed`, `kicked`; each calls `end()`.
- Session changes arrive as `session_changed` (reasons 1 signed in, 2 signed out, 3 ended, 4 upgraded, which also comes when `confirm_email` proved or changed the email).
- `close()` (on `_exit_tree` and destructor): detaches rooms and subscriptions, destroys the native client, deletes pending records without signals. Safe twice. After that a new call makes a new native client, but old rooms and subscriptions are gone.
- No automatic retry here (unclear: retries, if any, are in the native SDK). A rate limit gives error `rate_limited` and `retry_after`.

## Security boundaries

- Trusts: the native SDK for TLS, tokens and the session file; JSON that the SDK hands over.
- Checks: `AnsekaiTimeline::push` ignores arrays shorter than `count` (no read past the end); `wire::in` converts `$v` only for arrays of exactly 3 numbers; `native()` passes empty `storage_path` and `ca_pem` as null.
- `insecure_tls` skips the certificate check; per the SDK header it works only for this machine: localhost, 127.x and ::1.
- The library exports only `ansekai_library_init` (`exports.map`, `exports.txt`), so the Mbed TLS in the plugin never meets the one Godot has.
- The server decides about movement (anti-cheat); the plugin only forwards and applies `sync_corrected`.
- `game_key` is a client key, not a secret deploy key (unclear: exact rights are defined by the server).

## Performance limits

- One `ansekai_poll` per frame; work is proportional to events that frame.
- `rooms_` is never pruned until `close()`: joining many rooms grows it.
- Each `Pending` is a heap allocation; each call copies strings into a lambda.
- `wire::out` and `wire::in` copy values deeply.
- `sync_move` is meant to be called every frame per owned object.

## How it is tested

- No C++ unit tests in this module (unclear: none found in the repo).
- `demo/test/e2e.gd`: headless Godot script against a real server; runs the plugin end to end. Used by the backend end-to-end tests.
- `demo/test/local.gd`: the scripts of the plugin without a server: the list of synced scenes, the address a world goes to, the file of the deploy key, and what the calls with a code by mail send to a small server inside the script.
- `demo/test/party.gd`: runs the demo (Cube Party) against a real server: `export` sends the arena as a world, `play` plays as a guest.
- `.github/workflows/build.yml`: builds Linux x86_64/arm64, Windows, macOS, Android arm64, iOS arm64 and packs the addon. Its actions are named by their commit; only the job `release`, on a tag, may write, and it runs nothing of the repository.

## How to add or change

1. New server call: declare in `client.hpp`, implement in `client.cpp` with `request("module.method", params)` or `begin(false, lambda)`, bind in `_bind_methods` with `DEFVAL` for optional arguments.
2. New setting: member plus getter/setter, copy into `ansekai_options` in `native()`, bind, `ADD_PROPERTY`. Read only at first call.
3. New room event: add a `case` in `AnsekaiRoom::on_event`, use `from_json` (and `pose()` for poses), add `ADD_SIGNAL`.
4. New class: new `.hpp/.cpp` with `GDCLASS`, add to `add_library` in `CMakeLists.txt`, `GDREGISTER_CLASS` in `initialize` (before `AnsekaiClient` if used by it).
5. New Godot type in JSON: add cases in `out` and `in` in `wire.cpp` with a wrapper key like `$v`; the server and other SDKs must agree.
6. Keep the `Pending` triple intact: freed in `on_done`, in `begin` on failure, in `close`.
7. Export list: never add symbols to `exports.map` / `exports.txt`.
8. macOS build: `build-macos.sh` on a Mac with Xcode.
