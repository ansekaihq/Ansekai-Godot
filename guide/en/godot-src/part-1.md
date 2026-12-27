# godot-src — part 1: the GDExtension sources and build scripts

## What this part is

Ansekai is a game backend (accounts, data, rooms, files, content). This part is the Godot plugin of Ansekai. It is a GDExtension: a native shared library (`.so`, `.dll`, `.dylib`) that Godot loads at start and that adds new classes to the engine. The classes are written in C++ with godot-cpp (the official C++ bindings of Godot).

The plugin does not talk to the server by itself. It wraps the native SDK (the C library in the repo Ansekai-Native, header `ansekai/ansekai.h`). The native SDK is built into the plugin as a static library, so each platform ships one file. The plugin only does the Godot side: it turns Godot values into JSON and back, turns callbacks into signals, and runs the SDK poll once per frame.

Words used here:
- **Ansekai**: the game backend (server and panel).
- **Tsunagi**: the io_uring network engine of the server. Not used in this part.
- **room**: a live match on the server with its own code, state and players.
- **plugin (server side)**: Luau code in a room; here we only say "the code of the room".
- **sync**: AnsekaiSync, opt-in synchronisation of moving objects between players, with server checks (anti-cheat).
- **world**: the static scene (walls, floor) the server uses to check moves.
- **Realtime Database (RTDB)**: a tree of values; a subscription hears changes at a path.
- **handle**: a number the native SDK gives for a room or subscription.
- **poll**: the SDK queues events; `ansekai_poll` runs the callbacks on the calling thread.

Files in this part: two build files (`CMakeLists.txt`, `build-macos.sh`) and the sources `register_types.cpp`, `client.*`, `request.*`, `room.*`, `subscription.*`, `timeline.*`, `wire.*`. The linker export lists `src/exports.map` and `src/exports.txt` are referenced by CMake but are not in this chunk (they only export `ansekai_library_init`).

## How it works from start to finish

```
Godot starts
  -> loads libansekai...  -> calls ansekai_library_init (register_types.cpp)
  -> registers AnsekaiRequest, AnsekaiRoom, AnsekaiSubscription, AnsekaiTimeline, AnsekaiClient

Game scene has an AnsekaiClient node (url, game_key set)
  _ready()   -> joins group "ansekai_clients", enables processing
  guest()    -> request("auth.guest") -> begin() -> native() makes the SDK client (once)
             -> ansekai_call(...) returns an id, request object is returned
  _process() -> ansekai_poll(client_) every frame
             -> SDK calls on_done on the main thread
             -> AnsekaiRequest::result_of builds a Dictionary
             -> request->finish() emits "done"  ->  `await request.done` continues
  join(room)   -> ansekai_join -> AnsekaiRoom::on_event -> signals (joined, message, state_changed, ...)
  subscribe(p) -> ansekai_subscribe -> AnsekaiSubscription::on_change -> signal "changed"
  _exit_tree() / destructor -> close(): detach rooms and subscriptions, ansekai_destroy, free pending calls
```

Data direction: Godot Variant -> `wire::out` (Vector3 becomes `{"$v":[x,y,z]}`) -> JSON text -> SDK. SDK JSON text -> `wire::in` (whole floats become ints, `{"$v":[..]}` becomes Vector3) -> Variant.

Everything runs on the main thread because the SDK callbacks are only called inside `ansekai_poll`, which the node calls from `_process`.

## Files

### `Ansekai/SDKs/godot/CMakeLists.txt` — builds the shared library

Project `ansekai_godot` (C and C++, CMake 3.24 or newer). It fetches godot-cpp, finds or fetches the native SDK, builds one shared library and puts it in the demo project.

#### `CMAKE_POLICY_DEFAULT_CMP0091 NEW`
Chooses the Visual Studio C runtime selection mode, so godot-cpp and Mbed TLS (which asks for an old CMake) use the same runtime.

#### `godot_cpp` (FetchContent)
Takes godot-cpp from GitHub at the commit of the tag `godot-4.5-stable`. A tag can move, a commit can't; a commit needs the whole history, so the clone isn't shallow. Comment says an extension built on 4.5 runs in 4.5 and later Godots. `GODOTCPP_SYSTEM_HEADERS` is forced ON so warnings of godot-cpp headers do not show.

#### Native SDK options
- `ANSEKAI_SHARED` forced OFF: the SDK is static, inside the plugin.
- `ANSEKAI_EXAMPLES` forced OFF: no example programs.
- `ANSEKAI_NATIVE_DIR` (path cache variable, default empty): a checkout of Ansekai-Native. If empty and `../native/CMakeLists.txt` exists next to this folder, that one is used.
- `ANSEKAI_NATIVE_REF` (a commit by default, with its version in a comment): what is fetched from `https://github.com/ansekaihq/Ansekai-Native` when no local checkout is found. The workflow reads the same line, so raising the native SDK is one change here.
If no directory is known, `FetchContent` is used; else `add_subdirectory(${ANSEKAI_NATIVE_DIR} native)`.

#### Target `ansekai_godot`
SHARED library from the seven .cpp files (`register_types`, `client`, `request`, `room`, `subscription`, `timeline`, `wire`). `src` is a private include dir. It links `godot-cpp` and `ansekai` privately. Properties: C++17, no extensions, hidden symbol visibility, PIC, prefix `lib`, output name `ansekai` plus the godot-cpp suffix (platform, target, arch), output directory `demo/addons/ansekai/bin` (the `$<1:...>` trick stops multi-config generators from adding a config subfolder).

#### Export restriction
Only the entry Godot calls leaves the library, because Godot has its own Mbed TLS and the one inside the plugin must not collide with it. On Apple: suffix `.dylib` and `-exported_symbols_list src/exports.txt`. On other non-Windows: `--version-script=src/exports.map`. On Windows nothing is added here (unclear: how Windows hides symbols; hidden visibility preset is the only thing set in this file, and `GDE_EXPORT` marks the entry).

#### Warnings
On GNU or Clang, `-Wall -Wextra` for this target.

### `Ansekai/SDKs/godot/build-macos.sh` — builds a universal Mac library

Bash script (`set -euo pipefail`). Builds the plugin for Apple Silicon and Intel in one file. Needs Xcode, CMake and Ninja (`brew install cmake ninja`).

Steps in order:
1. Find the script folder (`root`). Xcode path is `XCODE_DEVELOPER` or `/Applications/Xcode.app/Contents/Developer`.
2. Set `clang` and `sdk` by full path inside Xcode, because the linker of the Command Line Tools can be older than its SDK. If either is missing, print a message and exit 1.
3. `unset SDKROOT`, export `DEVELOPER_DIR`, print compiler, SDK and clang version.
4. For each target `template_debug` and `template_release`: delete the cached `CMakeCache.txt` and `CMakeFiles` of `build/macos-<target>` (a failed configure would keep the compiler it found), run cmake with Ninja, Release type, those compilers, the SDK as sysroot, architectures `arm64;x86_64`, deployment target 11.0, and `GODOTCPP_TARGET=<target>`; then `cmake --build`.
5. `ls -la` the demo `addons/ansekai/bin`.
Note: `-DCMAKE_CXX_COMPILER="$clang++"` has no variable named `clang++`. Bash reads the variable `$clang` and then the plain text `++`, so the C++ compiler path is the clang path with `++` added (`.../usr/bin/clang++`). The script does not check that this file exists (unclear: it normally sits next to `clang` in the Xcode toolchain).

### `Ansekai/SDKs/godot/src/register_types.cpp` — the entry point and class registration

#### `initialize(level)` (private, anonymous namespace)
Called by Godot for every initialization level. Does nothing unless the level is `MODULE_INITIALIZATION_LEVEL_SCENE`. At scene level it registers, in this order, `AnsekaiRequest`, `AnsekaiRoom`, `AnsekaiSubscription`, `AnsekaiTimeline`, `AnsekaiClient` with `GDREGISTER_CLASS`. Helper classes first, the client last.

#### `terminate(level)` (private)
Empty. Nothing to clean up at shutdown.

#### `ansekai_library_init(get_proc_address, library, initialization)` (extern "C", `GDE_EXPORT`)
The only exported symbol. Name must match `entry_symbol` in `ansekai.gdextension` (that file is not in this chunk; the demo folder has it). Builds a godot-cpp `InitObject`, registers `initialize` and `terminate`, sets the minimum level to SCENE, returns `init.init()` (true on success).

### `Ansekai/SDKs/godot/src/wire.hpp` — declares the JSON conversion

Namespace `ansekai_godot` with `to_json(Variant) -> String` and `from_json(const char*) -> Variant`. Comment: a Vector3 goes as `{"$v": [x, y, z]}` and comes back as Vector3; JSON numbers come as floats like everywhere in Godot, a whole one as an int.

### `Ansekai/SDKs/godot/src/wire.cpp` — Godot values to SDK JSON and back

Used by client, request, room and subscription. No state.

#### `numbers(x, y, z)` (private)
Makes an Array of three floats. Used to build the `$v` wrapper.

#### `out(value)` (private)
Copies a Variant deeply into a form the JSON writer can handle. Vector3 and Vector3i become `{"$v":[x,y,z]}`. Vector2 becomes `{"$v":[x,y,0]}` (so it comes back as a Vector3, the z is lost as a type). Dictionaries are copied with keys turned to Strings (non-string keys are stringified). Arrays are copied recursively. Everything else is returned as is (other types such as Color or PackedByteArray are left to `JSON.stringify` and may become strings or null; (unclear: exact output)).
Example: `{"at": Vector3(1,2,3)}` becomes `{"at":{"$v":[1.0,2.0,3.0]}}`.

#### `in(value)` (private)
The reverse. A FLOAT that is whole and under 2^53 in size becomes an int (so a kill count stays `3`, not `3.0`). Arrays are rebuilt recursively. A Dictionary with exactly one key `$v` holding an array of 3 numbers becomes a Vector3. Other dictionaries are rebuilt with values converted. A `$v` array of another size stays a normal dictionary. Everything else is returned unchanged. Edge: any whole-number float from the server, like a real `2.0`, becomes int 2.

#### `ansekai_godot::to_json(value)`
`JSON.stringify(out(value))`. Returns a String.

#### `ansekai_godot::from_json(text)`
Returns null Variant for a null pointer or empty string. Otherwise `in(JSON.parse_string(utf8 text))`. Invalid JSON gives null from Godot (no error reported).

### `Ansekai/SDKs/godot/src/request.hpp` and `request.cpp` — one call to the server

`AnsekaiRequest` extends `RefCounted`. It is the object every async call returns. You `await request.done`; the signal carries a Dictionary result with keys `ok`, `error`, `status`, `retry_after`, `body` and `protocol` (the SDK result fills `protocol` with the connection the module asks for, like `websocket`; it is empty when the one in use is right).

#### `get_id()` / `set_id(id)`
The SDK call id (0 until the call started). Property `id` (read only) is bound. `AnsekaiClient::begin` sets it; `AnsekaiClient::cancel` and `transfer_progress` read it.

#### `is_finished()`
True after `finish` ran.

#### `get_result()`
The stored result Dictionary (empty before finish). Useful if the game missed the signal.

#### `finish(result)`
Marks finished, stores the result, emits `done(result)`. Runs on the main thread inside the poll of the client (or deferred, for early failures). It is also bound to scripts (so `call_deferred("finish", ...)` works). A game should not call it by hand. Calling it twice would emit twice.

#### `fail_later(error)`
For a call that could not start. Uses `call_deferred("finish", failure(error))`, so it answers on the next idle frame; an `await` set up right after the call still hears it.

#### `result_of(result, bytes)` (static)
Turns an SDK `ansekai_result` into a Dictionary: `ok` (error is null), `error` (string or empty), `status` (the HTTP status, 0 when no answer came), `retry_after` (seconds to wait, set with the error `rate_limited`), `protocol` (string or empty, see above). Body: if `bytes` is true and no error, a PackedByteArray copy of `body`/`body_size`; otherwise `from_json(body)`. Only `AnsekaiClient::on_done` calls it. The SDK writes `"null"` as body when there is none, which `from_json` turns into null.

#### `failure(error)` (static)
Builds the standard failed result: ok false, given error, status 0, retry_after 0, protocol empty, body null.

#### `_bind_methods()`
Binds `get_id`, `is_finished`, `get_result`, `finish`; property `id`; signal `done(result: Dictionary)`.

### `Ansekai/SDKs/godot/src/client.hpp` and `client.cpp` — the node that owns everything

`AnsekaiClient` extends `Node`. One per game. Holds the native client, the settings, the pending calls, the joined rooms and the subscriptions, and the loaded content (texts and remote config).

Usage:
```gdscript
ansekai.url = "https://ansekai.dev"
ansekai.game_key = "key from the SDK page of the panel"
var result = await ansekai.guest().done
```

#### Helpers in the anonymous namespace
- `text(String) -> std::string`: UTF-8 copy.
- `disk(path) -> std::string`: if the path starts with `res://` or `user://`, globalizes it through `ProjectSettings`, else returns it unchanged. Used for storage, uploads and downloads.
- `account(email, password) -> Dictionary`: `{"email","password"}`.

#### `~AnsekaiClient()` and `_exit_tree()`
Both call `close()`.

#### `_ready()`
Adds the node to group `ansekai_clients` (AnsekaiSync, the sync nodes in `demo/addons/ansekai/sync`, finds the client by this group) and enables processing.

#### `_process(delta)`
If the native client exists, calls `ansekai_poll`. This is the only place SDK callbacks run, so all signals and awaits come on the main thread. Cost: one call per frame; nothing happens before the first call made the client.
A handler of a signal in it may free the node, like one that changes the scene, so nothing of the node is touched after the poll.

#### `close()` (private)
Detaches every room and subscription (they answer nothing more), destroys the native client, deletes every pending record (calls still waiting are dropped without their signals), clears the containers. Safe to call twice. Order matters: rooms and subscriptions are detached before the native client dies.
It may run inside a poll, in a handler of the game: the SDK then drops the answers that still wait and ends once that poll is over.

#### `native()`
Returns the SDK client, making it on the first call from the settings. If a previous attempt failed (`failed_`) returns null at once. Builds `ansekai_options` via `ansekai_options_init`: url, game key, storage path (null if the property is empty, so no session saved), timeout, CA PEM (null if empty), insecure TLS flag, `sdk = "godot"` (the owner of a game can turn Godot off on the SDK page; the server knows the plugin by this), threads. After creating, registers `on_session` with `ansekai_on_session`. Needs a valid URL and key to succeed (the native SDK decides; (unclear: exact validation, it is in the SDK)). Settings changes after the client exists have no effect, except url and game_key which reset the failure flag only.

#### `Launch` (type alias in `client.hpp`)
`std::function<uint64_t(ansekai_client*, ansekai_callback, void*)>`: a small function that starts one SDK call and returns its id (0 = did not start). `begin` takes one.

#### `begin(bytes, launch, content)`
The common start of every async call. Creates an `AnsekaiRequest`. If no client, `fail_later("invalid_key")` when url or game key is empty, else `"network_error"`. Otherwise allocates a `Pending {owner, request, bytes, content}` and calls `launch(client, on_done, pending)`. The SDK returns an id; 0 means the call did not start (the SDK never calls back then): the pending is deleted and `fail_later("invalid_request")`. Otherwise the pending is stored in `pending_` and the id set on the request. `bytes` means the answer body is raw bytes (downloads); `content` means the answer becomes the client's texts and config. Called by `request`, `find_match`, `load_content`, uploads/downloads and by `AnsekaiRoom::send`, `sync_spawn`, `sync_despawn`. Caution: the returned request is the only owner of the result; the Pending holds a Ref, so the request lives until the call ends.

#### `on_done(user, result)` (static)
SDK callback. Removes the pending from the set, builds the result Dictionary, and, for a content call: if ok with a Dictionary body, stores it as `content_`; if the error is `no_content`, clears `content_`. Deletes the pending (after taking a Ref to the request first) and calls `finish`. The content is stored before the signal, so an await sees it.

#### `on_session(user, change)` (static)
Emits signal `session_changed(reason, player, error)`. `reason` is one of the constants (below). `player` is parsed from JSON; `error` is empty string when null.

#### `on_assigned(user, room)` (static)
Emits `assigned(room_dictionary)` with the parsed JSON of the room the matchmaker assigned. Only registered by `listen_assigned(true)`.

#### `forget(subscription)`
Removes a subscription: finds its handle in `subscriptions_`, calls `ansekai_unsubscribe` if the client is alive, detaches it, erases it. Called by `AnsekaiSubscription::stop`. Unknown handle: returns quietly.

#### Settings (setters and getters)
- `set_url` / `get_url`: server URL. Setting resets `failed_`.
- `set_game_key` / `get_game_key`: key from the SDK page of the panel. Setting resets `failed_`.
- `set_storage_path` / `get_storage_path`: file where the session is kept; default `user://ansekai.json`. Empty means do not save.
- `set_timeout_ms` / `get_timeout_ms`: default 10000.
- `set_ca_pem` / `get_ca_pem`: extra trusted CA certificates in PEM (multiline in the inspector).
- `set_insecure_tls` / `get_insecure_tls`: skip the certificate check, for local tests only. Per the SDK header it only works for this machine, localhost, 127.x and ::1; other hosts are always checked.
- `set_threads` / `get_threads`: calls that can wait on the network at once; values of 0 or less become 3; inspector range 1 to 32 (the setter itself does not cap).
All of them are "read when the first call makes the client".

#### `version()` (static)
String of `ansekai_version()`, the native SDK version inside the plugin, like "1.0.0".

#### Auth methods
All build a request with the generic `request()`:
- `register_player(email, password)` -> `auth.register` (bound in GDScript as `register`, because `register` is fine there).
- `login(email, password)` -> `auth.login`.
- `guest()` -> `auth.guest` (anonymous account).
- `upgrade(email, password)` -> `auth.upgrade` (guest becomes email account, same player id).
- `google(id_token)` -> `auth.google` with `{"idToken"}`; the token comes from Google on the player's platform.
- `upgrade_google(id_token)` -> `auth.upgrade` with `{"idToken"}`.
- `logout()` -> `auth.logout`.
- `me()` -> `auth.me`. The SDK keeps the player it gets, `player()` gives that one from then on and `session_changed` stays silent.
The SDK stores the session in the storage path.

#### `forgot_password(email, language)`, `reset_password(ticket, code, password)`
A player without the password gets a code by mail. `forgot_password` calls `auth.forgot` with `{"email", "locale"}`, its body is `{"ticket"}`, also for an email nobody has, so nobody learns who plays. `reset_password` calls `auth.reset` with `{"ticket", "code", "password"}`. Neither needs a session and none starts: every session of the player ends and the game calls `login` with the new password.

#### `verify_email(language)`, `change_email(email, password, language)`, `confirm_email(ticket, code, current_code)`
For the signed in player. `verify_email` calls `auth.verify` with `{"locale"}`, its body is `{"ticket"}`. `change_email` calls `auth.email` with `{"email", "password", "locale"}`, its body is `{"ticket", "currentCode"}`: with `currentCode` true the address the account has now got a code of its own. `confirm_email` calls `auth.confirm` with `{"ticket", "code", "currentCode"}` and finishes either of the two, `current_code` is empty when nothing asked for it. Its body is `{"player"}`, the session goes on and `session_changed` comes with `ANSEKAI_UPGRADED`. After a change of the email every other session of the player ends.

Without a session these three answer `not_signed_in`. Errors to show the player: `wrong_code`, `code_expired` (five wrong codes, a ticket whose time is over or a used one), `invalid_credentials` (the password of `change_email` is wrong), `invalid_password` (the new one has less than 8 characters, it costs no try), `mail_off` (no mail account in the panel), `email_taken`, `already_verified`, `no_email` (a guest), `verify_first` (an account without a password changes its email only once it proved the one it has).

#### `language_of(language)` (anonymous namespace)
The language a call asks for: the given one, or `OS.get_locale` like `tr_TR` when it is empty. Used by `load_content`, `forgot_password`, `verify_email` and `change_email`.

#### `player()`
Returns the signed-in player as a Variant (Dictionary) or null. Calls `ansekai_player` twice: first with a null buffer to learn the size, then to fill it (the usual two-call size pattern). Makes the client if needed. Null when not signed in. The Dictionary is what the server sent: `id`, `email` (null for a guest), `guest` and `verified` (true once the player proved the email). A server before 1.21 doesn't send `verified` and a session from that time has none until `me()`. GDScript stops at a missing key, so read it with `player().get("verified", false)`.

#### `request(method, params)`
Any method of a module, like `data.set` with `{"key":"level","value":3}`. Converts params with `to_json`, copies the strings into the lambda, and calls `ansekai_call` through `begin`. Default params is an empty dictionary.

#### `protocol(module)`
Returns which transport the SDK uses for a module: `websocket`, `webtransport`, `tcp`, `udp` or `http`. Falls back to `"http"` when there is no client or the SDK returns null.

#### `subscribe(path)`
Makes a `AnsekaiSubscription`. Without a client it returns an unattached subscription (it never fires). Calls `ansekai_subscribe` with the subscription as user pointer; handle 0 means failure (returned object has handle 0 and never fires). On success attaches and stores it in `subscriptions_` (the map keeps it alive so the SDK pointer stays valid).

#### `find_match(template_name, region)`
Starts matchmaking for a room template. Empty region becomes null (server decides). Uses `ansekai_match`. The result body tells the game the room (unclear: exact body shape, decided by the server). Cancel with `cancel_match`. Bound with name `find_match`, argument name `template`.

#### `load_content(language)`
Loads texts and remote config published in the panel. Empty language means the device locale (`OS.get_locale`, like `tr_TR`, which the server reads as `tr-TR`). Calls `ansekai_content` with the `content` flag so the answer is kept.

#### `content_text(key, params, fallback)` (GDScript name `text`)
Returns the text for a key from the loaded content; if missing, the fallback, and if the fallback is empty, the key itself. Then replaces each `{name}` with `params.name`. Example: text `"Hello {name}"`, params `{"name":"Mia"}` gives `"Hello Mia"`. Before any load it returns the key.

#### `has_text(key)`
True when the key is in the loaded texts.

#### `content_config(key, fallback)` (GDScript name `config`)
Returns a remote config value. Missing: the fallback. If the fallback is a float and the value is an int, converts to float. If the fallback is null or has the same type as the value, returns the value; otherwise the fallback (type protection).

#### `get_content_language()` / `get_content_version()`
Language and version of the loaded content (empty / 0 before load or after `no_content`).

#### `cancel_match()`
Calls `ansekai_cancel_match` if the client exists. Does not create a client.

#### `join(room_id, binary)`
Joins a room. Creates an `AnsekaiRoom`; if there is no client, the room emits `failed("network_error")` deferred; if the SDK returns handle 0, `failed("invalid_request")` deferred. Otherwise attaches the room, keeps it in `rooms_` (the SDK may call a room back after it left, so the client keeps every room it joined), emits `room_joined(room)` and returns it. `binary` (default true) chooses the binary format; the sync functions work only in the binary format. Note the connect-signals-after-return pattern: signals for events come later in the poll, so connecting right after `join` is fine.

#### `rooms()`
Array of joined rooms that have not ended (newest last).

#### `listen_assigned(listen)`
Registers or clears (null callback) the callback for assignments, with `ansekai_on_assigned`. Default true. Makes the client if needed.

#### `upload(bytes, options)`
Uploads bytes from memory. Copies the bytes into a std::string for the lambda. `options` are converted to JSON (keys are decided by the SDK; (unclear: list of option keys)).

#### `upload_file(path, options)`
Uploads a file from disk (path may be `user://`, `res://` or any path). The SDK reads the file.

#### `download(file_id, offset, length)`
Downloads into memory; `begin` is called with `bytes = true` so `body` is a PackedByteArray. Offset and length default to 0 (length 0 is probably "to the end"; (unclear: the SDK defines it)).

#### `download_file(file_id, path)`
Downloads straight to a file on disk. Body is JSON.

#### `transfer_progress(request)`
Returns `{running, done, total}` for an upload or download request. `running` false when no client, an invalid request, or the SDK says no transfer is running.

#### `cancel(request)`
Stops a call; it ends with the error "aborted". Does nothing without a client, invalid ref, or id 0.

#### `_bind_methods()`
Binds all the above. Properties: `url`, `game_key`, `storage_path`, `timeout_ms`, `ca_pem`, `insecure_tls`, `threads`. Name changes for scripts: `register_player` is `register`, `content_text` is `text`, `content_config` is `config`. Defaults: `request` params empty, `find_match` region empty, `load_content`, `forgot_password`, `verify_email` and `change_email` language empty, `confirm_email` current_code empty, `text` params empty and fallback empty, `config` fallback null, `join` binary true, `listen_assigned` true, `upload`/`upload_file` options empty, `download` offset and length 0. Signals: `session_changed(reason:int, player, error:String)`, `assigned(room:Dictionary)`, `room_joined(room)`. Constants: `ANSEKAI_SIGNED_IN` (1), `ANSEKAI_SIGNED_OUT` (2), `ANSEKAI_SESSION_ENDED` (3, error says "not_signed_in" or "token_expired"), `ANSEKAI_UPGRADED` (4). Static method `version`.

#### Private members worth knowing
`Pending` (owner, request, bytes, content), `client_`, `failed_`, `content_` (dictionary with version, language, texts, config), `pending_` (set), `rooms_`, `subscriptions_` (map by handle).

### `Ansekai/SDKs/godot/src/room.hpp` and `room.cpp` — a room this player joined

`AnsekaiRoom` extends `RefCounted`. Made by `AnsekaiClient::join`. Events come as signals inside the poll. It talks to the SDK through its owner (`owner_->native()`), so after `detach()` every call becomes harmless (returns false, 0, empty).

#### Helpers (anonymous namespace)
- `pose(data)`: converts `position` and `velocity` arrays of 3 into Vector3 and `rotation` array of 4 into Quaternion, in place. Needed because SDK events may carry pose as arrays. Leaves other sizes alone.
- `number(options, name, fallback)`: reads an int or float option as float, else the fallback.
- `vector(options, name, out[3])`: copies a Vector3 option into a float array; leaves the array alone if missing.

#### `attach(owner, handle)` / `detach()`
Set owner and handle; detach clears the owner only.

#### `native()` (private)
`owner_->native()` or null.

#### `on_event(user, event)` (static)
SDK room callback. Parses `event->data` JSON and switches on type:
- `ANSEKAI_ROOM_JOINED`: sets joined, emits `joined(info, players)` (players default empty array).
- `ANSEKAI_ROOM_MESSAGE`: emits `message(data)`. This is what the code of the room sent with send or broadcast.
- `ANSEKAI_ROOM_STATE`: emits `state_changed(change)`. Change has set, removed, full, time per the SDK header; the full state is available through `state()`.
- `ANSEKAI_ROOM_CLOSED`: calls `end()`, emits `closed(reason, result)`.
- `ANSEKAI_ROOM_KICKED`: `end()`, `kicked`. The player can join again.
- `ANSEKAI_ROOM_LOST`: `end()`, `lost` (connection dropped but the room did not end).
- `ANSEKAI_ROOM_FAILED`: `end()`, `failed(error)`, error defaults to `network_error`.
- `ANSEKAI_ROOM_SYNC_SPAWNED`: poses converted, stored in `others_` under its object number, emits `sync_spawned`.
- `ANSEKAI_ROOM_SYNC_DESPAWNED`: removes from `others_`, emits `sync_despawned(object)`.
- `ANSEKAI_ROOM_SYNC_CORRECTED`: the server took a move back (through a wall, too fast, a jump); emits `sync_corrected` with pose converted. The game must put the object there.
- `ANSEKAI_ROOM_SYNC_AUTHORITY`: who holds an object changed; poses converted, then emits `sync_authority`.
- default: ignored.
It holds a `Ref` to the room while the signal goes out: a handler that frees the client lets go of the last one otherwise.

#### `get_handle()`
The SDK handle as int.

#### `send(message)`
Sends a message the code of the room hears in `ansekai.on("message")`. Returns a request; done fires when the room took it. If detached: request fails with `room_not_found`. Message goes through `to_json`.

#### `input(message)`
Same but no wait and no request, for inputs each frame. Returns true if sent; false when the room is gone or the SDK refuses. Calls `ansekai_room_input`.

#### `leave()`
Calls `end()` first (so it is marked ended at once), then `ansekai_room_leave`. No signal is emitted for leaving yourself.
No signal of the room comes after it either, also not one that was waiting.

#### `end()` (private)
joined false, ended true, clears `others_`.

#### `is_joined()` / `is_ended()`
True from the `joined` event until the room ends or this player leaves; and once ended.

#### `sync_spawn(options)`
Makes an object of this player in the room and tells others. Needs the binary format. Options (all optional): `shape` ("capsule" default, "sphere", "box"), `radius`, `height`, `max_speed`, `step`, `skin` (floats, SDK defaults from `ansekai_sync_options_init`; from `shape` to `skin`, `size` and `center` they only count on servers up to Ansekai 1.18, newer ones check with the template of the room), `size` (Vector3 for box), `center`, `position` (Vector3), `rotation` (must be a Quaternion, other types are ignored; `size`, `center` and `position` must be Vector3), `prefab` (a string, for example a scene path, other players use it to draw it), `data` (any value, sent as JSON). Strings are copied into the lambda so they stay alive; the lambda sets `made.prefab` and `made.data` just before `ansekai_sync_spawn` (the SDK copies them when it returns). Done result body has the object number (`made.body.object` in the header example). Detached: `room_not_found`.

#### `sync_despawn(object)`
Takes one of its objects away; others get `sync_despawned`. Detached: `room_not_found`.

#### `sync_move(object, position, rotation, velocity)`
Sends where one of its objects is now. Call it every frame, even when it stands still. Returns false for an object that is not its own or a gone room. Velocity defaults to zero Vector3. With a world, the server checks the move.

#### `sync_sample(object, time)`
Where another player's object was at a room time. Returns `{position, rotation, velocity}` or an empty Dictionary before its first snapshot. Use with `render_time`.

#### `sync_objects()`
A copy of `others_`: objects of other players still there, by object number, each as `sync_spawned` gave it.

#### `state()`
The full state the room code wrote with `ansekai.room.state`, as a Dictionary. Empty if detached or empty. Uses the two-call size pattern of `ansekai_room_state`.

#### `time()`, `render_time(delay)`, `ping()`
Room clock in seconds since 1970 (0 when gone); the moment others should be drawn at, given a delay (the binding default is 0, and the SDK turns a delay of 0 or less into 0.1 seconds; 0 when gone); round trip in seconds (-1 when gone, also negative before the room measured it).

#### `protocol()`
Transport of the room: websocket, webtransport, tcp or udp; empty when gone.

#### `_bind_methods()`
Binds everything above (`get_handle` plus read only property `handle`). Signals: `joined(info, players)`, `message(data)`, `state_changed(change)`, `closed(reason, result)`, `kicked`, `lost`, `failed(error)`, `sync_spawned(object)`, `sync_despawned(object:int)`, `sync_corrected(correction)`, `sync_authority(authority)`.

### `Ansekai/SDKs/godot/src/subscription.hpp` and `subscription.cpp` — a Realtime Database listener

`AnsekaiSubscription` extends `RefCounted`. Shows what is at a path now and every change at and under it.

#### `attach(owner, handle)` / `detach()`
Set or clear the owner. `detach` keeps the handle.

#### `on_change(user, change)` (static)
Emits `changed(path, value, deleted, revision)`. Value is parsed JSON. `deleted` is true when the node was removed.
It holds a `Ref` to the subscription while the signal goes out, a handler may stop it.

#### `get_handle()`
SDK handle as int (0 if the subscribe failed).

#### `stop()`
Asks the owner to `forget` it. A change on its way is not delivered. Does nothing when detached.

#### `_bind_methods()`
Binds `get_handle`, `stop`; property `handle`; signal `changed`.

### `Ansekai/SDKs/godot/src/timeline.hpp` and `timeline.cpp` — smoothing of other players

`AnsekaiTimeline` extends `RefCounted` and wraps `ansekai_timeline`. You push snapshots (a time and N numbers) and ask for values at a later time; it blends the snapshots around it.

```gdscript
var line := AnsekaiTimeline.create(4)           # x, y, z, yaw
line.push(change.time, [at.x, at.y, at.z, yaw])
var now := line.sample(room.render_time(), 1 << 3)  # the fourth number is an angle
```

#### `~AnsekaiTimeline()`
Calls `ansekai_timeline_destroy` (unclear: whether the SDK accepts null, which happens when the timeline was never made). A timeline belongs to one thread and needs no client, per the SDK header.

#### `create(count, kept)` (static)
Makes a timeline of `count` numbers per snapshot (count below 1 becomes 1). `kept` is how many seconds of snapshots stay behind the newest (default 1.0 in the binding; the SDK uses 1 when it is 0 or less).

#### `push(time, values)`
Adds a snapshot. Ignored if there is no timeline or the array has fewer than `count` numbers (it would read past the end).

#### `sample(time, angles)`
Returns count numbers at the time, blended between the neighbouring snapshots; empty array when there is none yet. `angles` is a bitmask: bit i set means number i is an angle in radians and turns the short way round. Default 0.

#### `clear()`
Throws away all snapshots.

#### `_bind_methods()`
Binds static `create`, `push`, `sample`, `clear`. No signals.

## Settings, constants and limits

| Name | Value | Meaning |
|---|---|---|
| godot-cpp | commit of `godot-4.5-stable` | API level; runs in 4.5 and later |
| `ANSEKAI_NATIVE_REF` | a commit | The commit of Ansekai-Native when fetched |
| `ANSEKAI_NATIVE_DIR` | empty, or `../native` if present | Local native SDK checkout |
| `ANSEKAI_SHARED`, `ANSEKAI_EXAMPLES` | OFF | SDK built static, no examples |
| CXX_STANDARD | 17 | Plugin language level |
| Output dir | `demo/addons/ansekai/bin` | Where the library lands |
| macOS deployment target | 11.0 | Minimum macOS |
| macOS architectures | `arm64;x86_64` | Universal build |
| `url` | empty | Server URL |
| `game_key` | empty | Key from the SDK page of the panel |
| `storage_path` | `user://ansekai.json` | Session file; empty = not saved |
| `timeout_ms` | 10000 | Call timeout |
| `threads` | 3 (range 1-32 in inspector) | Parallel calls on the network |
| `insecure_tls` | false | Skips TLS checks |
| `sdk` option | `"godot"` | Name the server sees |
| Group | `ansekai_clients` | Used by AnsekaiSync to find the client |
| Session reasons | 1 signed in, 2 signed out, 3 ended, 4 upgraded (also a proven or changed email) | `session_changed` reason |
| Error strings made here | `invalid_key`, `network_error`, `invalid_request`, `room_not_found` | Local failures |
| Timeline `kept` | 1.0 s default | History kept behind the newest |
| Float to int rule | whole and under 2^53 | `wire::in` |

## Things that bite

- Settings are read once. Change `url` or `game_key` after the first call and the already-made native client keeps the old values (only the failure flag resets). Set them before the first call.
- `native()` is created lazily by the first call, including `player()`, `protocol()`, `subscribe()`, `join()`, `listen_assigned()`. `cancel_match()`, `cancel()` and `transfer_progress()` do not create it.
- Callbacks only run inside `_process`. If the node is not in the tree, or processing is off, nothing is delivered. Leaving the tree calls `close()`, which drops pending calls without any signal and destroys the client. A client node cannot be reused after `_exit_tree` without a new first call (the node can make a new native client then, but rooms and subscriptions are lost).
- `forget`, `close` and room storage: rooms are never removed from `rooms_` until close, so an app that joins many rooms grows the vector (ended rooms are only hidden by `rooms()`).
- `Pending` objects are raw `new`/`delete`; they are freed in `on_done`, in `begin` on failure, and in `close`. Keep that triple intact.
- Whole floats from the server become ints. A real `2.0` is `2`. Vector2 sent to the server returns as a Vector3 with z 0.
- `sync_*` needs the binary room format (`join(room, true)`, which is the default). `sync_move` must run every frame.
- A `done` signal can fire before the game connects if it connects late; `fail_later` is deferred to protect awaits, and `get_result()`/`is_finished()` exist as a fallback.
- Error results from the plugin itself have status 0.
- The plugin must export only `ansekai_library_init`; exporting more can make Godot's Mbed TLS and the SDK's meet.
- `to_json` of unusual types (Color, PackedByteArray, Object) is not handled by `out` (unclear: result).
- `upload`/`download` options keys are defined by the SDK, not here.
- `error` of a call without an answer: `network_error` no server ran it, `connection_lost` and `timeout` one may have. The plugin and the SDK never repeat a write by themselves.
- Any signal may end the client. A new callback of the SDK has to hold what it emits on with a `Ref` and touch nothing of the client afterwards.

## How to change it

1. **Add a new server call to the client.** In `client.hpp` declare `godot::Ref<AnsekaiRequest> my_call(...)`. In `client.cpp` implement it with `request("module.method", params)` if it is a plain method, or with `begin(false, lambda)` calling a new `ansekai_*` function of the native SDK (copy strings into the lambda by value). Bind it in `_bind_methods` with `ClassDB::bind_method(D_METHOD(...), ...)`, adding `DEFVAL` for optional arguments.
2. **Add a new setting.** Add a member and a getter/setter in `client.hpp`/`client.cpp`, copy it into `ansekai_options` in `native()`, bind the methods and add `ADD_PROPERTY` in `_bind_methods`. Remember it is only read at first call.
3. **Add a new room event.** Add the enum value in the native SDK, handle it in `AnsekaiRoom::on_event` with a `case`, parse with `from_json` (use `pose()` for poses), then add `ADD_SIGNAL` in `AnsekaiRoom::_bind_methods`.
4. **Add a new class.** Create `name.hpp/.cpp` with `GDCLASS`, add the `.cpp` to `add_library` in `CMakeLists.txt`, include it and add `GDREGISTER_CLASS` in `initialize` of `register_types.cpp` (before `AnsekaiClient` if the client uses it).
5. **Support a new Godot type in JSON.** Add a `case` in `out` and the reverse in `in` in `wire.cpp`, using a wrapper key like `$v`. The server code and the other SDKs must know the same wrapper (unclear: where the server side of `$v` lives).
6. **Build for macOS.** Run `build-macos.sh` on a Mac with Xcode; set `XCODE_DEVELOPER` if Xcode is elsewhere.
