extends Node

# The synced objects of every room the clients of the game joined: their own ones and the copies of those of other players, made from their scene
# The plugin adds it as the autoload AnsekaiSyncRooms, the first AnsekaiSync adds it when the plugin is off

const PATH := "/root/AnsekaiSyncRooms"


static var _made: Node


# The one of the game, made on the first call; it is in the tree from the next frame
static func of(tree: SceneTree) -> Node:
	var rooms := tree.root.get_node_or_null(PATH)

	if rooms != null:
		return rooms

	if not is_instance_valid(_made):
		_made = load("res://addons/ansekai/sync/sync_rooms.gd").new()
		_made.name = "AnsekaiSyncRooms"
		tree.root.add_child.call_deferred(_made)

	return _made


# For every watched room: {"objects": {number: AnsekaiSync or null}, "missing": {scene: true}, "client": the AnsekaiClient that joined it}
var _watched := {}


func _process(_delta: float) -> void:
	for client in get_tree().get_nodes_in_group("ansekai_clients"):
		for room in client.rooms():
			if not _watched.has(room):
				_watch(room, client)

	for room in _watched.keys():
		if room.is_ended():
			_end(room)


# The newest room a client is in, a new object of this player goes there
func room_of(client: Node) -> AnsekaiRoom:
	if client == null:
		return null

	var rooms: Array = client.rooms()

	for index in range(rooms.size() - 1, -1, -1):
		if rooms[index].is_joined():
			if not _watched.has(rooms[index]):
				_watch(rooms[index], client)
			return rooms[index]

	return null


func _watch(room: AnsekaiRoom, client: Node) -> void:
	_watched[room] = {"objects": {}, "missing": {}, "client": client}
	room.sync_spawned.connect(_make.bind(room))
	room.sync_despawned.connect(_gone.bind(room))
	room.sync_corrected.connect(_corrected.bind(room))
	room.sync_authority.connect(_authority.bind(room))

	# What the room told of before it was watched
	for data in room.sync_objects().values():
		_make(data, room)


# Tell the room about an object of this player, it answers with its number
func spawn(sync: AnsekaiSync, room: AnsekaiRoom, options: Dictionary) -> void:
	var made = await room.sync_spawn(options).done

	# Gone while the room answered: the object goes away from the room too
	if not is_instance_valid(sync) or not sync.is_inside_tree() or room.is_ended():
		if made.ok and not room.is_ended():
			room.sync_despawn(made.body.object)
		return

	sync._spawned(room, made)

	if made.ok and _watched.has(room):
		_watched[room].objects[int(made.body.object)] = sync


func forget(room: AnsekaiRoom, object: int) -> void:
	if _watched.has(room):
		_watched[room].objects.erase(object)


# An object of another player: the scene it names, only a scene of the game with an AnsekaiSync in it
func _make(data: Dictionary, room: AnsekaiRoom) -> void:
	var objects: Dictionary = _watched[room].objects
	var object := int(data.get("object", 0))

	if objects.has(object):
		return

	# A body of the server is in the scene already, its key finds it
	if data.get("authority", "") == "server":
		var placed := AnsekaiSync.placed(str(data.get("key", "")))

		if placed == null and not _watched[room].missing.has(data.get("key")):
			_watched[room].missing[data.get("key")] = true
			push_warning("Ansekai: the world of the room has a body of key \"%s\" this scene has no AnsekaiSync of, export the scene again" % data.get("key"))
		elif placed != null:
			placed._bind_world(room, object)

		objects[object] = placed
		return

	var path := str(data.get("prefab", ""))
	var scene: PackedScene = null

	if path.begins_with("res://") and (path.ends_with(".tscn") or path.ends_with(".scn")) and ResourceLoader.exists(path, "PackedScene"):
		scene = load(path)

	var made: Node = scene.instantiate() if scene != null else null
	var sync := _sync_of(made)

	if sync == null:
		if made != null:
			made.free()

		if not _watched[room].missing.has(path):
			_watched[room].missing[path] = true
			push_warning("Ansekai: another player made a synced \"%s\", it is no scene of this game with an AnsekaiSync in it" % path)

		objects[object] = null
		return

	objects[object] = sync
	sync._become_copy(room, object, data)

	var parent := get_tree().current_scene if get_tree().current_scene != null else get_tree().root

	parent.add_child(made)

	if made is Node3D:
		made.global_transform = Transform3D(Basis(data.get("rotation", Quaternion.IDENTITY)).scaled(made.scale), data.get("position", Vector3.ZERO))


func _sync_of(node: Node) -> AnsekaiSync:
	if node == null:
		return null

	for child in node.get_children():
		if child is AnsekaiSync:
			return child

	return null


func _gone(object: int, room: AnsekaiRoom) -> void:
	var sync = _watched[room].objects.get(object)

	_watched[room].objects.erase(object)

	if is_instance_valid(sync) and not sync.is_mine():
		sync.get_parent().queue_free()


# Who holds a body of the server now: the client of that player moves it, every other one draws it
func _authority(held: Dictionary, room: AnsekaiRoom) -> void:
	var sync = _watched[room].objects.get(int(held.get("object", 0)))

	if not is_instance_valid(sync) or sync.authority != AnsekaiSync.Authority.SERVER:
		return

	var client: Node = _watched[room].client
	var player = client.player() if is_instance_valid(client) else null
	var mine: bool = held.get("owner") != null and player is Dictionary and held.get("owner") == player.get("id")

	sync._authority_changed(mine, held)


func _corrected(correction: Dictionary, room: AnsekaiRoom) -> void:
	var sync = _watched[room].objects.get(int(correction.get("object", 0)))

	if is_instance_valid(sync) and sync.is_mine():
		sync._correct(correction)


# Copies go with their room, an own object goes to the next room its player joins
func _end(room: AnsekaiRoom) -> void:
	for sync in _watched[room].objects.values():
		if is_instance_valid(sync):
			sync._room_ended()

	# An ended room sends nothing more, its signals may stay connected
	_watched.erase(room)
