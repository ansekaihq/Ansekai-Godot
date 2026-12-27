extends SceneTree

# The plugin against a real server, the end to end tests of the backend run it:
#   godot --headless --path SDKs/godot/demo --script res://test/e2e.gd -- <url> <game key> <template> [<game id> <deploy key> <template with a world> <template with a ball>]
# The template with a world has a floor at y 0 and a wall whose near face is at x 4.5, the one with a ball has a ball of key "ball" at x 0 on its floor
# It prints "ok" and quits with 0, or prints the step that failed and quits with 1

var ansekai: AnsekaiClient


func fail(step: String, detail = "") -> void:
	print("FAILED %s: %s" % [step, detail])
	quit(1)


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()

	# Frames of a game, the moves of synced bodies go once a frame
	Engine.max_fps = 60
	ansekai = AnsekaiClient.new()
	ansekai.url = args[0]
	ansekai.game_key = args[1]
	ansekai.storage_path = ""
	ansekai.threads = 2
	root.add_child(ansekai)

	if AnsekaiClient.version().is_empty() or ansekai.threads != 2:
		fail("settings", [AnsekaiClient.version(), ansekai.threads])
		return
	run(args[2], args.slice(3))


func run(template: String, worlds: Array) -> void:
	await process_frame

	# Nobody signed in yet, me says so
	var nobody = await ansekai.me().done

	if not nobody.ok or nobody.body.player != null:
		return fail("me before guest", nobody)

	for early in [await ansekai.verify_email().done, await ansekai.change_email("hero@example.com", "secret pass").done, await ansekai.confirm_email("nothing", "ABCD EFGH").done]:
		if early.error != "not_signed_in":
			return fail("codes by mail for nobody", early)

	var heard := []
	ansekai.session_changed.connect(func(reason, player, error): heard.append(reason))

	var guest = await ansekai.guest().done

	if not guest.ok or ansekai.player() == null or ansekai.player().id != guest.body.player.id:
		return fail("guest", guest)

	await process_frame

	if not heard.has(AnsekaiClient.ANSEKAI_SIGNED_IN):
		return fail("session signal", heard)

	# A guest has no email to prove or to change, a ticket nobody gave ends like an old one, and this game has no mail account that could send a code
	var prove = await ansekai.verify_email().done
	var change = await ansekai.change_email("hero@example.com", "secret pass").done
	var confirm = await ansekai.confirm_email("nothing", "ABCD EFGH").done
	var forgot = await ansekai.forgot_password("hero@example.com").done
	var reset = await ansekai.reset_password("nothing", "ABCD EFGH", "a new password").done

	if ansekai.player().verified != false or prove.error != "no_email" or change.error != "no_email" or confirm.error != "code_expired" \
			or forgot.error != "mail_off" or reset.error != "code_expired":
		return fail("codes by mail for a guest", [ansekai.player(), prove, change, confirm, forgot, reset])

	# The tests published texts and config, tr_TR like a device gets tr
	var content = await ansekai.load_content("tr_TR").done

	if not content.ok or ansekai.get_content_language() != "tr" or ansekai.text("menu.play") != "Oyna":
		return fail("content", content)

	if ansekai.text("shop.buy", {"price": 50}) != "50 altına al" or ansekai.text("menu.quit", {}, "Quit") != "Quit" or ansekai.config("shop.gems", 0) != 120 \
			or typeof(ansekai.config("match.seconds", 1.0)) != TYPE_FLOAT or ansekai.config("shop.gems", "text") != "text":
		return fail("texts and config", content)

	# A Vector3 goes to Player Data and comes back one, whole numbers come back as ints
	await ansekai.request("data.set", {"key": "spot", "value": {"at": Vector3(1.5, 2, -3), "count": 3}}).done
	var spot = await ansekai.request("data.get", {"key": "spot"}).done

	if not spot.ok or spot.body.entry.value.at != Vector3(1.5, 2, -3) or typeof(spot.body.entry.value.count) != TYPE_INT:
		return fail("a vector in data", spot)

	var missing = await ansekai.request("data.get", {"key": "nothing"}).done

	if missing.ok or missing.error != "key_not_found" or missing.status != 404:
		return fail("an error of the server", missing)

	# Realtime: a change of the path comes as a signal
	var changes := []
	var feed := ansekai.subscribe("godot")
	feed.changed.connect(func(path, value, deleted, revision): changes.append([path, value]))
	await ansekai.request("realtime.set", {"path": "godot/one", "value": 7}).done

	for frame in 300:
		if changes.any(func(change): return change[0] == "godot/one" and change[1] == 7):
			break
		await process_frame

	if not changes.any(func(change): return change[0] == "godot/one" and change[1] == 7):
		return fail("a realtime change", changes)

	feed.stop()

	# Files: bytes up and back, a part of them, a file of the disk
	var bytes := PackedByteArray()
	for index in 70000:
		bytes.append(index % 251)

	var up = await ansekai.upload(bytes, {"name": "godot.bin"}).done

	if not up.ok:
		return fail("upload", up)

	var down = await ansekai.download(up.body.file.id).done
	var part = await ansekai.download(up.body.file.id, 10, 5).done

	if not down.ok or down.body != bytes or part.body != bytes.slice(10, 15):
		return fail("download", [down.error, part.error])

	var saved = await ansekai.download_file(up.body.file.id, "user://godot.copy").done

	if not saved.ok or FileAccess.get_file_as_bytes("user://godot.copy") != bytes:
		return fail("download to the disk", saved)

	# A call that is stopped ends with aborted
	var stopped := ansekai.upload(bytes, {"name": "stopped.bin"})
	ansekai.cancel(stopped)
	var gone = await stopped.done

	if gone.error != "aborted":
		return fail("cancel", gone)

	# A room: matching opens it, joining gives its state, the timeline draws a value between two snapshots
	var matched = await ansekai.find_match(template).done

	if not matched.ok:
		return fail("match", matched)

	var room := ansekai.join(matched.body.id)
	var joined := [false]
	var states := []
	room.joined.connect(func(info, players): joined[0] = true)
	room.state_changed.connect(func(change): states.append(change))
	room.failed.connect(func(error): fail("join", error))

	for frame in 600:
		if joined[0] and states.size() > 0:
			break
		await process_frame

	if not joined[0] or states.is_empty():
		return fail("join and state", [joined, states])

	var line := AnsekaiTimeline.create(2)
	line.push(10.0, PackedFloat64Array([0.0, 0.0]))
	line.push(11.0, PackedFloat64Array([4.0, 2.0]))
	var middle := line.sample(10.5)

	if middle.size() != 2 or not is_equal_approx(middle[0], 2.0) or not is_equal_approx(middle[1], 1.0):
		return fail("timeline", middle)

	if absf(room.time() - room.render_time() - 0.1) > 0.01 or room.protocol().is_empty():
		return fail("room clock", [room.time(), room.render_time(), room.protocol()])

	var reply = await room.send({"kind": "hello", "at": Vector3(1, 2, 3)}).done

	if not reply.ok:
		return fail("a message to the room", reply)

	room.leave()

	if worlds.size() >= 3 and not await exported(worlds[0], worlds[1]):
		return

	if worlds.size() >= 3 and not await synced(worlds[2]):
		return

	if worlds.size() >= 4 and not await held(worlds[3]):
		return

	print("ok")
	quit(0)


# A scene made here goes to Worlds: its still shapes and nothing that moves or is ignored
func exported(game_id: String, deploy_key: String) -> bool:
	var scene := Node3D.new()
	var parts := [["Floor", Vector3(0, -0.5, 0), Vector3(60, 1, 60)], ["Wall", Vector3(5, 3, 0), Vector3(1, 6, 20)], ["Hidden", Vector3(0, 1, 9), Vector3(1, 1, 1)]]

	for part in parts:
		var body := StaticBody3D.new()
		var shape := CollisionShape3D.new()

		body.name = part[0]
		body.position = part[1]
		shape.shape = BoxShape3D.new()
		shape.shape.size = part[2]
		body.add_child(shape)
		scene.add_child(body)

	scene.get_node("Hidden").add_to_group("ansekai_ignore")
	scene.add_child(load("res://test/hero.tscn").instantiate())
	scene.add_child(ball_scene("", Vector3(0, 0.5, 2)))

	var world := AnsekaiWorldExport.export_scene(scene, "Arena")
	var key: String = scene.get_node("Ball/AnsekaiSync").key
	scene.free()

	# The hero of a player stays out, the ball of the server goes in as an object that moves and gets a key
	if world.bodies != 2 or world.objects != 1 or world.keys_given != 1 or key.length() != 12:
		fail("export", [world.bodies, world.objects, world.keys_given, key])
		return false

	var text: String = world.bytes.slice(12, 12 + world.bytes.decode_u32(8)).get_string_from_utf8()
	var document = JSON.parse_string(text)

	if document.objects[0].key != key or document.objects[0].motion != "dynamic" or document.objects[0].shape.type != "sphere":
		fail("the object in the file", document.objects)
		return false

	var sent := await AnsekaiWorldUpload.send(root, ansekai.url, game_id, deploy_key, "Godot Arena", world.bytes)

	if not sent.ok or sent.body.version != 1 or sent.body.world.bodies != 2 or sent.body.world.engine != "godot":
		fail("upload a world", sent)
		return false

	var refused := await AnsekaiWorldUpload.send(root, ansekai.url, game_id, "ansekai_dk_wrong", "Godot Arena", world.bytes)

	if refused.ok or refused.status != 401:
		fail("a wrong deploy key", refused)
		return false

	return true


# Two players in a room with a world: one walks a hero, the other sees its copy; through the wall the room puts the hero back
func synced(template: String) -> bool:
	var other := AnsekaiClient.new()

	other.url = ansekai.url
	other.game_key = ansekai.game_key
	other.storage_path = ""
	root.add_child(other)

	var guest = await other.guest().done
	var made = await ansekai.request("rooms.create", {"template": template}).done

	if not guest.ok or not made.ok:
		fail("a room with a world", [guest, made])
		return false

	var mine := ansekai.join(made.body.room.id)
	var theirs := other.join(made.body.room.id)

	if not await until(func(): return mine.is_joined() and theirs.is_joined()):
		fail("join a room with a world", [mine.is_joined(), theirs.is_joined()])
		return false

	# The calls: an object with its data reaches the other player
	var spawned = await mine.sync_spawn({"prefab": "Crate", "data": {"color": "red"}, "shape": "box", "size": Vector3(1, 1, 1), "center": Vector3(0, 0.5, 0)}).done

	if not spawned.ok or not await until(func(): return theirs.sync_objects().has(spawned.body.object)):
		fail("sync_spawn", [spawned, theirs.sync_objects()])
		return false

	var crate: Dictionary = theirs.sync_objects()[spawned.body.object]

	if crate.prefab != "Crate" or crate.data.color != "red" or typeof(crate.rotation) != TYPE_QUATERNION:
		fail("what the other player heard", crate)
		return false

	await mine.sync_despawn(spawned.body.object).done

	if not await until(func(): return not theirs.sync_objects().has(spawned.body.object)):
		fail("sync_despawn", theirs.sync_objects())
		return false

	# The node: a hero of this player, its copy made by the other one from the same scene, which the game has to list
	AnsekaiSync.register("res://test/hero.tscn")

	var hero: CharacterBody3D = load("res://test/hero.tscn").instantiate()
	var sync: AnsekaiSync = hero.get_node("AnsekaiSync")

	sync.client = ansekai
	sync.data = {"name": "Godot"}
	root.add_child(hero)

	var copies := func() -> Array:
		return root.find_children("*", "CharacterBody3D", true, false).filter(func(node): return node != hero)

	if not await until(func(): return sync.sync_object != 0 and copies.call().size() == 1):
		fail("a copy of the hero", [sync.sync_object, copies.call()])
		return false

	var copy: Node3D = copies.call()[0]

	if copy.get_node("AnsekaiSync").is_mine() or copy.get_node("AnsekaiSync").data.name != "Godot":
		fail("the copy", copy.get_node("AnsekaiSync").data)
		return false

	# To the wall at 4.5 m/s, the copy follows a little behind
	if not await walk(hero, 4.0, 4.5, 1.5) or not await walk(hero, 4.0, 0, 0.6):
		fail("a fair walk", hero.global_position)
		return false

	if absf(copy.global_position.x - 4.0) > 0.05:
		fail("the copy follows", copy.global_position)
		return false

	# Through the wall: slow enough, but its way crosses the wall
	var put_back := [false]
	sync.corrected.connect(func(): put_back[0] = true)
	await walk(hero, 7.0, 6.0, 2.0)

	if not put_back[0]:
		await walk(hero, hero.global_position.x, 0, 5.0)

	if not put_back[0] or hero.global_position.x >= 4.5:
		fail("the room puts the hero back", hero.global_position)
		return false

	# The hero goes, so does its copy
	hero.free()

	if not await until(func(): return copies.call().is_empty()):
		fail("the copy goes with the hero", copies.call())
		return false

	return true


# A ball of the server: a RigidBody3D with a sphere and an AnsekaiSync of the authority SERVER
func ball_scene(key: String, at: Vector3) -> RigidBody3D:
	var ball := RigidBody3D.new()
	var shape := CollisionShape3D.new()
	var sync := AnsekaiSync.new()

	ball.name = "Ball"
	ball.position = at
	shape.shape = SphereShape3D.new()
	shape.shape.radius = 0.5
	sync.name = "AnsekaiSync"
	sync.authority = AnsekaiSync.Authority.SERVER
	sync.key = key
	sync.client = ansekai
	ball.add_child(shape)
	ball.add_child(sync)
	return ball


# The ball of the scene is the ball of the room: a touch of the hero gives it to this player, a second after the last one the server has it again
func held(template: String) -> bool:
	var ball := ball_scene("ball", Vector3(0, 0.5, 0))
	var sync: AnsekaiSync = ball.get_node("AnsekaiSync")

	root.add_child(ball)

	var made = await ansekai.request("rooms.create", {"template": template}).done

	if not made.ok:
		fail("a room with a ball", made)
		return false

	var room := ansekai.join(made.body.room.id)

	if not await until(func(): return room.is_joined() and sync.sync_object != 0):
		fail("the ball of the scene finds the ball of the room", [room.is_joined(), sync.sync_object])
		return false

	if not ball.freeze or sync.is_held():
		fail("the room draws the ball", [ball.freeze, sync.is_held()])
		return false

	var hero: CharacterBody3D = load("res://test/hero.tscn").instantiate()

	hero.get_node("AnsekaiSync").client = ansekai
	hero.position = Vector3(-3, 0, 0)
	root.add_child(hero)

	if not await until(func(): return hero.get_node("AnsekaiSync").sync_object != 0):
		fail("the hero in the room with a ball", hero.get_node("AnsekaiSync").sync_object)
		return false

	var start := Time.get_ticks_msec()

	while not sync.is_held() and Time.get_ticks_msec() - start < 6000:
		await walk(hero, 0.0, 4.0, 0.1)

	if not sync.is_held() or ball.freeze:
		fail("a touch gives this player the ball", [sync.is_held(), ball.freeze])
		return false

	await walk(hero, -4.0, 6.0, 1.0)

	if not await until(func(): return not sync.is_held(), 5.0) or not ball.freeze:
		fail("the server takes the ball back", [sync.is_held(), ball.freeze])
		return false

	hero.free()
	room.leave()
	return true


# Move the hero toward x at a speed for some seconds of real time, or until the room put it back
func walk(hero: Node3D, to: float, speed: float, seconds: float) -> bool:
	var sync: AnsekaiSync = hero.get_node("AnsekaiSync")
	var put_back := [false]
	var heard := func(): put_back[0] = true
	var start := Time.get_ticks_msec()
	var last := start

	sync.corrected.connect(heard)

	while Time.get_ticks_msec() - start < seconds * 1000 and not put_back[0]:
		await process_frame

		var now := Time.get_ticks_msec()
		var step := speed * (now - last) / 1000.0

		last = now
		hero.global_position.x = to if absf(to - hero.global_position.x) <= step else hero.global_position.x + signf(to - hero.global_position.x) * step

	sync.corrected.disconnect(heard)
	return true


func until(condition: Callable, seconds := 20.0) -> bool:
	var start := Time.get_ticks_msec()

	while not condition.call():
		if Time.get_ticks_msec() - start > seconds * 1000:
			return false
		await process_frame

	return true
