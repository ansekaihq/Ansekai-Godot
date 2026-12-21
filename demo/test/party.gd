extends SceneTree

# Cube Party, the demo, against a real server: the end to end tests of the backend run it twice
#   godot --headless --path SDKs/godot/demo --script res://test/party.gd -- export <url> <game id> <deploy key>
#   godot --headless --path SDKs/godot/demo --script res://test/party.gd -- play <url> <game key>
# export sends the arena of main.tscn as the world "Cube Arena" and prints its id; play opens main.tscn as a guest, walks the cube onto a gem and
# into a wall, then puts it past the wall. It prints "ok" and quits with 0, or prints the step that failed and quits with 1


func fail(step: String, detail = "") -> void:
	print("FAILED %s: %s" % [step, detail])
	quit(1)


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()

	Engine.max_fps = 60

	if args[0] == "export":
		export_arena(args[1], args[2], args[3])
	else:
		play(args[1], args[2])


# The floor and the four walls are still bodies, the ball goes in as an object that moves with its key
func export_arena(url: String, game_id: String, deploy_key: String) -> void:
	await process_frame

	var scene: Node3D = load("res://main.tscn").instantiate()
	var world := AnsekaiWorldExport.export_scene(scene, "main.tscn")

	scene.free()

	if world.bodies != 5 or world.objects != 1 or world.keys_given != 0:
		return fail("export", [world.bodies, world.objects, world.keys_given, world.skipped])

	var sent := await AnsekaiWorldUpload.send(root, url, game_id, deploy_key, "Cube Arena", world.bytes)

	if not sent.ok:
		return fail("upload", sent)

	print("world %s" % sent.body.world.id)
	print("ok")
	quit(0)


func play(url: String, game_key: String) -> void:
	var main: Node3D = load("res://main.tscn").instantiate()

	main.url = url
	main.game_key = game_key
	root.add_child(main)
	current_scene = main
	await process_frame

	# A guest of this run only, no session file of another server
	main.ansekai.storage_path = ""
	main.play()

	if not await until(func(): return main.room != null and main.room.is_joined() and main.gems.size() == 6 and main.scores.has(main.me)):
		return fail("joined with the gems", [main.room != null, main.gems.size(), main.scores])

	var sync: AnsekaiSync = main.cube.get_node("AnsekaiSync")
	var ball: AnsekaiSync = main.get_node("Ball/AnsekaiSync")

	if not await until(func(): return sync.sync_object != 0 and ball.sync_object != 0):
		return fail("the cube and the ball in the room", [sync.sync_object, ball.sync_object])

	# The room reads where the cube is, a cube on a gem gets the point
	var gem: Vector3 = main.gems["1"].position

	await walk(main.cube, Vector3(gem.x, 0, gem.z), func(): return false)

	if not await until(func(): return main.scores[main.me].score >= 1, 5.0):
		return fail("a gem", main.scores[main.me])

	# The walls stop the cube here like in the room; one put past the east wall at once, the way a cheat would, the room puts back
	var put_back := [false]

	await walk(main.cube, Vector3(23, 0, main.cube.position.z), func(): return false)

	if main.cube.position.x > 19.75:
		return fail("the wall stops the cube", main.cube.position)

	sync.corrected.connect(func(): put_back[0] = true)
	main.cube.position.x = 24.0

	if not await until(func(): return put_back[0], 5.0) or main.cube.position.x > 19.75:
		return fail("the room puts the cube back", [put_back[0], main.cube.position])

	print("ok")
	quit(0)


# At 6 m a second like the keys, until it is there or the condition holds
func walk(cube: Node3D, to: Vector3, stop: Callable) -> void:
	var last := Time.get_ticks_msec()
	var start := last

	while cube.position.distance_to(to) > 0.01 and not stop.call() and Time.get_ticks_msec() - start < 10000:
		await physics_frame

		var now := Time.get_ticks_msec()

		cube.position = cube.position.move_toward(to, 6.0 * (now - last) / 1000.0)
		last = now


func until(condition: Callable, seconds := 20.0) -> bool:
	var start := Time.get_ticks_msec()

	while not condition.call():
		if Time.get_ticks_msec() - start > seconds * 1000:
			return false
		await process_frame

	return true
