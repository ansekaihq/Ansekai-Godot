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

	if not scenes() or not addresses() or not keys():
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
