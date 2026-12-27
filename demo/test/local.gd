extends SceneTree

# What the plugin decides by itself, it needs no server:
#   godot --headless --path demo --script res://test/local.gd
# It prints "ok" and quits with 0, or prints the step that failed and quits with 1

const SyncRooms := preload("res://addons/ansekai/sync/sync_rooms.gd")
const DeployKey := preload("res://addons/ansekai/world/deploy_key.gd")
const HERO := "res://test/hero.tscn"

var _rooms: Node
var _room: AnsekaiRoom


func _initialize() -> void:
	run()


func run() -> void:
	await process_frame
	_rooms = SyncRooms.of(self)
	await process_frame

	if not scenes() or not addresses() or not keys() or not await closing() or not await codes():
		quit(1)
		return

	print("ok")
	quit(0)


func check(ok: bool, step: String, detail: Variant = "") -> bool:
	if not ok:
		print("FAILED %s: %s" % [step, detail])
	return ok


# The room tells of an object of another player, how many copies there are then
func hear(object: int, prefab: String) -> int:
	_room.sync_spawned.emit({"object": object, "owner": "other", "prefab": prefab, "data": null, "position": Vector3(object, 0, 0), "rotation": Quaternion.IDENTITY})
	return root.find_children("*", "CharacterBody3D", true, false).size()


# A copy is made from a scene the game listed and from no other one, whatever the name says
func scenes() -> bool:
	_room = AnsekaiRoom.new()
	_rooms._watch(_room, null)

	for name in [HERO, "res://test/../test/hero.tscn", "res://../hero.tscn", "user://hero.tscn", "/tmp/hero.tscn", "uid://b0000000000", "res://main.gd", "a\nb", ""]:
		if not check(hear(1, name) == 0, "a scene the game didn't list", name):
			return false
		_room.sync_despawned.emit(1)

	if not check(not ResourceLoader.has_cached(HERO), "a scene the game didn't list isn't loaded either"):
		return false

	for index in 100:
		hear(100 + index, "res://nothing-%d.tscn" % index)

	if not check(_rooms._watched[_room].missing.size() <= SyncRooms.MAX_MISSING, "warnings have an end", _rooms._watched[_room].missing.size()):
		return false

	# The one of the project settings, then one the code registered
	if not check(hear(2, "res://cube.tscn") == 1, "a scene of the project settings"):
		return false

	AnsekaiSync.register(HERO)

	if not check(hear(3, HERO) == 2, "a scene the game registered"):
		return false

	var hero: Node3D = root.find_children("Hero", "CharacterBody3D", true, false)[0]

	return check(hero.position == Vector3(3, 0, 0) and not hero.get_node("AnsekaiSync").is_mine(), "the copy", hero.position)


# The file of a world goes to an https home when the server is https
func addresses() -> bool:
	for pair in [["https://ansekai.dev", "https://n1.example.com"], ["http://127.0.0.1:4000", "http://127.0.0.1:4001"], ["http://127.0.0.1:4000", "https://n1.example.com"]]:
		if not check(AnsekaiWorldUpload._goes_to(pair[0], pair[1]), "a home", pair):
			return false

	for pair in [["https://ansekai.dev", "http://n1.example.com"], ["HTTPS://ansekai.dev", "http://n1.example.com"], ["https://ansekai.dev", "ftp://n1.example.com"],
			["https://ansekai.dev", "n1.example.com"], ["http://127.0.0.1", "http://n1.example.com/ HTTP/1.1"], ["https://ansekai.dev", "https://n1.example.com\r\nX: 1"]]:
		if not check(not AnsekaiWorldUpload._goes_to(pair[0], pair[1]), "no home", pair):
			return false

	return true


# A deploy key comes back for its project, and only its user opens the file
func keys() -> bool:
	var folder := OS.get_user_data_dir().path_join("keys-%d" % OS.get_process_id())
	var path := folder.path_join(DeployKey.FILE)

	if not check(DeployKey.read(folder, "one") == "", "no key yet") or not check(DeployKey.write(folder, "one", "first") == OK, "keep a key"):
		return false

	# A file others can read is closed with the next key
	FileAccess.set_unix_permissions(path, 0x1a4)

	if not check(DeployKey.write(folder, "two", "second") == OK and DeployKey.read(folder, "one") == "first" and DeployKey.read(folder, "two") == "second", "a key for each project"):
		return false

	var closed := OS.has_feature("windows") or (FileAccess.get_unix_permissions(path) == DeployKey.OWNER_FILE and FileAccess.get_unix_permissions(folder) == DeployKey.OWNER_FOLDER)

	DirAccess.remove_absolute(path)
	DirAccess.remove_absolute(folder)
	return check(closed, "only its user reads the key")


# A handler that frees the client, like one that changes the scene, ends the answers that waited behind it and nothing else
func closing() -> bool:
	for way in ["free", "exit_tree"]:
		var client := AnsekaiClient.new()
		var heard := []

		client.url = "http://127.0.0.1:1"
		client.game_key = "nobody"
		client.storage_path = ""
		root.add_child(client)

		for index in 6:
			client.request("data.get", {"key": "x"}).done.connect(func(result):
				heard.append(result.error)
				if is_instance_valid(client) and client.is_inside_tree():
					if way == "free":
						client.free()
					else:
						root.remove_child(client))

		# Every answer waits before the first one is heard
		client.set_process(false)
		await create_timer(0.5).timeout
		client.set_process(true)
		await create_timer(0.3).timeout

		if not check(heard == ["network_error"], "a client that ends in a handler", [way, heard]):
			return false

		if is_instance_valid(client):
			client.free()

	return true


# A server with an answer for each path, [status, body]. It keeps what it was asked, a path without an answer is 404
class Server:
	var url: String
	var answers: Dictionary
	var asked := {}
	var _listener := TCPServer.new()
	var _open := []

	func _init(given: Dictionary) -> void:
		answers = given
		_listener.listen(0, "127.0.0.1")
		url = "http://127.0.0.1:%d" % _listener.get_local_port()

	func poll() -> void:
		while _listener.is_connection_available():
			_open.append({"stream": _listener.take_connection(), "text": ""})

		for one in _open:
			one.stream.poll()

			if one.stream.get_status() != StreamPeerTCP.STATUS_CONNECTED:
				continue

			if one.stream.get_available_bytes() > 0:
				one.text += one.stream.get_utf8_string(one.stream.get_available_bytes())

			var head: int = one.text.find("\r\n\r\n")

			if head < 0:
				continue

			var size := 0

			for line in one.text.left(head).split("\r\n"):
				if line.to_lower().begins_with("content-length:"):
					size = line.get_slice(":", 1).to_int()

			if one.text.to_utf8_buffer().size() < head + 4 + size:
				continue

			var path: String = one.text.get_slice(" ", 1)
			var answer: Array = answers.get(path, [404, {"error": "not_found"}])
			var body := JSON.stringify(answer[1])

			asked[path] = JSON.parse_string(one.text.substr(head + 4, size)) if size > 0 else null
			one.text = ""
			one.stream.put_data(("HTTP/1.1 %d Answer\r\nContent-Type: application/json\r\nContent-Length: %d\r\n\r\n" % [answer[0], body.length()] + body).to_utf8_buffer())


# What the calls with a code by mail send, what a wrong code leaves as it is and what a right one changes
func codes() -> bool:
	# A server before 1.21 doesn't say verified
	var old := {"id": "1", "email": "hero@example.com", "guest": false}
	var moved := {"id": "1", "email": "new@example.com", "guest": false, "verified": true}
	var known := {"id": "1", "email": "other@example.com", "guest": false, "verified": true}
	var signed_in := [AnsekaiClient.ANSEKAI_SIGNED_IN, old]
	var server := Server.new({
		"/api/players/login": [200, {"token": "t", "player": old, "expiresAt": null}],
		"/api/players/forgot": [200, {"ticket": "one"}],
		"/api/players/reset": [400, {"error": "wrong_code"}],
		"/api/players/verify": [200, {"ticket": "two"}],
		"/api/players/email": [200, {"ticket": "three", "currentCode": true}],
		"/api/players/confirm": [400, {"error": "wrong_code"}],
		"/api/players/me": [200, {"player": known}],
	})
	var asked := server.asked
	var client := AnsekaiClient.new()
	var heard := []

	process_frame.connect(server.poll)
	client.url = server.url
	client.game_key = "key"
	client.storage_path = ""
	client.session_changed.connect(func(reason, player, _error): heard.append([reason, player]))
	root.add_child(client)

	# Without a session, the language of the device unless the game names one
	var forgot = await client.forgot_password("hero@example.com").done

	if not check(forgot.ok and forgot.body.ticket == "one" and asked["/api/players/forgot"] == {"email": "hero@example.com", "locale": OS.get_locale()},
			"forgot_password", [forgot, asked]):
		return false

	await client.forgot_password("hero@example.com", "tr").done

	if not check(asked["/api/players/forgot"].locale == "tr", "the language of a mail", asked):
		return false

	var reset = await client.reset_password("one", "ABCD EFGH", "yeni şifre €").done

	if not check(reset.error == "wrong_code" and asked["/api/players/reset"] == {"ticket": "one", "code": "ABCD EFGH", "password": "yeni şifre €"},
			"reset_password", [reset, asked]):
		return false

	await client.login("hero@example.com", "secret pass").done

	var verify = await client.verify_email("tr").done
	var change = await client.change_email("new@example.com", "secret pass", "tr").done

	if not check(verify.body.ticket == "two" and asked["/api/players/verify"] == {"locale": "tr"}, "verify_email", [verify, asked]) \
			or not check(change.body == {"ticket": "three", "currentCode": true}, "change_email", change) \
			or not check(asked["/api/players/email"] == {"email": "new@example.com", "password": "secret pass", "locale": "tr"}, "what change_email sends", asked):
		return false

	# Nobody hears of a wrong code and the player is who it was
	var wrong = await client.confirm_email("two", "ABCD EFGH").done

	if not check(wrong.error == "wrong_code" and asked["/api/players/confirm"] == {"ticket": "two", "code": "ABCD EFGH", "currentCode": ""}, "a wrong code", [wrong, asked]) \
			or not check(client.player() == old and heard == [signed_in], "a wrong code changes nothing", [client.player(), heard]):
		return false

	# The right one changes the player, once and without another sign in
	server.answers["/api/players/confirm"] = [200, {"player": moved}]

	var confirm = await client.confirm_email("three", "ABCD EFGH", "JKLM NPQR").done

	await process_frame

	if not check(asked["/api/players/confirm"] == {"ticket": "three", "code": "ABCD EFGH", "currentCode": "JKLM NPQR"}, "confirm_email", asked) \
			or not check(confirm.ok and confirm.body.player == moved and client.player() == moved, "a proven email", [confirm, client.player()]) \
			or not check(heard == [signed_in, [AnsekaiClient.ANSEKAI_UPGRADED, moved]], "who hears of a proven email", heard):
		return false

	# What happened on another device comes with me, and nobody hears of it
	await client.me().done
	await process_frame

	if not check(client.player() == known and heard.size() == 2, "a player the server knows better", [client.player(), heard]):
		return false

	# A client that ends takes the call that waits with it
	var waiting := client.confirm_email("three", "ABCD EFGH")

	client.free()
	await create_timer(0.3).timeout
	process_frame.disconnect(server.poll)
	return check(not waiting.is_finished() and heard.size() == 2, "a client that ends while a code is on its way", heard)
