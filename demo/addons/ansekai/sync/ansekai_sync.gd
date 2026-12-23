@icon("res://addons/ansekai/sync/ansekai_sync.svg")
class_name AnsekaiSync
extends Node

# Put it under the body of a scene a player makes while the game runs, like its character or a thrown crate, and that body is the same in every
# client of the room: no code. Once a client of the game joined a room it tells the room about the body and sends where it is every frame, the other
# clients make the same scene and move it smoothly. They only make scenes the game listed: Project Settings > Ansekai > Sync > Scenes, or register below
# In a room whose template has a world the server checks every move against it: a way through a wall, a place inside one, too much speed or a jump is
# taken back and the body is put where the server last accepted it. The shape, the speed, the step and the skin it checks with are set in the panel, for
# the path of the scene in the template of the room. A server up to Ansekai 1.18 takes the ones of this node and the first CollisionShape3D of the body:
# a capsule, a cylinder, a sphere or a box
# With the authority SERVER it is a body placed in the scene, like a ball or a door: Export Scene sends it with the world and the server moves it with
# physics; a player that touches it holds it for a while and moves it with the physics of Godot, the server checks those moves too

enum Authority { PLAYER, SERVER }

## Emitted on its own client when the room took a move back, after the body was put where the room says
signal corrected

## PLAYER: a body a player makes and moves, like its character. SERVER: a body of the scene the server moves, like a ball or a door
@export var authority := Authority.PLAYER

## The id of a body of the server, the same in every build: Export Scene gives one to a body that has none, a client finds its body by it
@export var key := ""

## What other clients make for it, a scene of the game. Empty is the scene the body is the root of
@export_file("*.tscn", "*.scn") var prefab := ""

## Only for a server up to Ansekai 1.18: meters a second it may go at most, 0 checks no speed. On newer ones the template of the room says how fast this scene may go, in the panel
@export var max_speed := 0.0

## Only for a server up to Ansekai 1.18: stairs as high as this are no wall. On newer ones it is set in the template of the room
@export var step := 0.3

## Only for a server up to Ansekai 1.18: touching a wall this close is no hit. On newer ones it is set in the template of the room
@export var skin := 0.08

## Seconds behind the room the copies of others are drawn, more is smoother on a bad network
@export var delay := 0.1

## Turned off on the copies other players see, like the script that reads the keys, a camera or an audio listener
@export var only_mine: Array[NodePath] = []

## The client whose rooms it goes to, empty is the first AnsekaiClient of the game
@export var client: AnsekaiClient

## JSON up to 1 KB the copies get, like a name or a color: set it before the body reaches the room, a copy has what its owner set
var data = null

## The number the room gave the body, 0 before it did
var sync_object := 0

## The id of the player that moves a copy, empty on its own client
var owner_id := ""

var _room: AnsekaiRoom
var _copy := false
var _held := false        # A body of the server this player holds now, it moves it with its own physics
var _was_frozen := false  # How a RigidBody3D of the server was before a room drew it
var _spawning := false
var _retry_at := 0
var _last := Vector3.ZERO


# The bodies of the server in the scene, by key: a room finds them here
static var _placed := {}


func _ready() -> void:
	# After the scripts that move the body this frame
	process_priority = 100


func _enter_tree() -> void:
	if authority == Authority.SERVER and key != "":
		_placed[key] = self


func _exit_tree_placed() -> void:
	if authority == Authority.SERVER and _placed.get(key) == self:
		_placed.erase(key)


## Let copies of a scene be made for other players, by its path or as a PackedScene, like the list in Project Settings > Ansekai > Sync > Scenes
## Call it before joining a room, in every build of the game. A scene that isn't listed is never made because another player names it
static func register(scene: Variant) -> void:
	preload("res://addons/ansekai/sync/sync_rooms.gd").register(scene)


static func placed(name: String) -> AnsekaiSync:
	var found = _placed.get(name)

	return found if is_instance_valid(found) else null


## True while this player holds a body of the server
func is_held() -> bool:
	return _held


## True on the client that moves it, false on a copy of another player
func is_mine() -> bool:
	return not _copy


func _process(delta: float) -> void:
	var body := get_parent() as Node3D

	if body == null:
		return

	# Before a room has it the scene plays on its own; held, its moves go every frame; otherwise it is where the server says
	if authority == Authority.SERVER:
		if _room == null:
			return

		if _held:
			var pose := _body_pose(body)
			var velocity: Vector3 = (pose.origin - _last) / delta if delta > 0 else Vector3.ZERO

			_room.sync_move(sync_object, pose.origin, pose.basis.get_rotation_quaternion(), velocity)
			_last = pose.origin
		else:
			_draw(body)
		return

	if _copy:
		_draw(body)
		return

	var rooms := preload("res://addons/ansekai/sync/sync_rooms.gd").of(get_tree())

	if not rooms.is_inside_tree():
		return

	var room: AnsekaiRoom = rooms.room_of(_client())

	# The room ended or this player went to another one, the body goes there anew
	if _room != null and _room != room:
		_room_ended()

	if room == null:
		return

	if sync_object == 0:
		if not _spawning and Time.get_ticks_msec() >= _retry_at:
			_spawning = true
			rooms.spawn(self, room, _options(body))
		return

	# Every frame, even when it stands still: a correction lost on the way comes again only while moves come
	var velocity := (body.global_position - _last) / delta if delta > 0 else Vector3.ZERO

	_room.sync_move(sync_object, body.global_position, body.global_basis.get_rotation_quaternion(), velocity)
	_last = body.global_position


func _client() -> Node:
	if client != null:
		return client

	return get_tree().get_first_node_in_group("ansekai_clients")


func _spawned(room: AnsekaiRoom, made: Dictionary) -> void:
	_spawning = false

	if not made.ok:
		push_warning("Ansekai: %s couldn't be synced: %s%s" % [get_parent().name, made.error, ", join the room with binary on" if made.error == "sync_needs_binary" else ""])
		_retry_at = Time.get_ticks_msec() + 5000
		return

	_room = room
	sync_object = int(made.body.object)
	_last = (get_parent() as Node3D).global_position


# What the room hears of it, with what a server up to Ansekai 1.18 checks: the first shape of the body, scaled, its center from the place of the body as it is now
func _options(body: Node3D) -> Dictionary:
	var scale := body.global_basis.get_scale().abs()
	var width := maxf(scale.x, scale.z)
	var options := {
		"prefab": preload("res://addons/ansekai/sync/sync_rooms.gd").path_of(prefab if prefab != "" else body.scene_file_path),
		"max_speed": max_speed,
		"step": step,
		"skin": skin,
		"position": body.global_position,
		"rotation": body.global_basis.get_rotation_quaternion(),
	}

	if data != null:
		options.data = data

	for child in body.get_children():
		if not child is CollisionShape3D or child.shape == null:
			continue

		var shape: Shape3D = child.shape

		if shape is CapsuleShape3D or shape is CylinderShape3D:
			# An upright capsule: its whole height in Godot, only the straight part for the room
			var radius: float = shape.radius * width

			options.shape = "capsule"
			options.radius = radius
			options.height = maxf(shape.height * scale.y - 2 * radius, 0)
		elif shape is SphereShape3D:
			options.shape = "sphere"
			options.radius = shape.radius * maxf(width, scale.y)
		elif shape is BoxShape3D:
			options.shape = "box"
			options.size = shape.size * scale
		else:
			continue

		# The room adds the center without turning it, so it is the one of the body as it stands now
		options.center = body.global_basis * child.position
		break

	return options


# Where the room puts it: a RigidBody3D is moved through the physics server, or it would move back
func _correct(correction: Dictionary) -> void:
	var body := get_parent() as Node3D

	# A body of the server is checked by its first shape, the body sits around it
	_place(body, correction.get("position", body.global_position), correction.get("rotation", Quaternion.IDENTITY))

	var at := body.global_transform

	if body is RigidBody3D:
		PhysicsServer3D.body_set_state(body.get_rid(), PhysicsServer3D.BODY_STATE_TRANSFORM, at)
		body.linear_velocity = correction.get("velocity", Vector3.ZERO)

	body.global_transform = at
	_last = _body_pose(body).origin if authority == Authority.SERVER else at.origin
	corrected.emit()


func _become_copy(room: AnsekaiRoom, object: int, spawned: Dictionary) -> void:
	_copy = true
	_room = room
	sync_object = object
	owner_id = str(spawned.get("owner", ""))
	data = spawned.get("data")

	for path in only_mine:
		var node := get_parent().get_node_or_null(path)

		if node == null:
			continue

		node.process_mode = Node.PROCESS_MODE_DISABLED

		if node is Camera3D:
			node.current = false

	# Others move a copy, the physics of this client would pull it away
	if get_parent() is RigidBody3D:
		get_parent().freeze_mode = RigidBody3D.FREEZE_MODE_KINEMATIC
		get_parent().freeze = true


# The pose of the body the server knows: the first shape of a body of the server, the body sits around it
func _shape_of(body: Node3D) -> Transform3D:
	for child in body.get_children():
		if child is CollisionShape3D:
			return child.transform

	return Transform3D.IDENTITY


func _body_pose(body: Node3D) -> Transform3D:
	var pose := body.global_transform * _shape_of(body)

	return Transform3D(pose.basis.orthonormalized(), pose.origin)


func _place(body: Node3D, position: Vector3, rotation: Quaternion) -> void:
	var scale := body.global_basis.get_scale()

	if authority == Authority.SERVER:
		var shape := _shape_of(body)
		var pose := Transform3D(Basis(rotation), position) * Transform3D(shape.basis.orthonormalized(), shape.origin).affine_inverse()

		body.global_transform = Transform3D(pose.basis.orthonormalized().scaled(scale), pose.origin)
	else:
		body.global_transform = Transform3D(Basis(rotation).scaled(scale), position)


# A room has a body of the server: it is drawn from the snapshots and its own physics wait, unless this player holds it
func _bind_world(room: AnsekaiRoom, object: int) -> void:
	_room = room
	sync_object = object
	_held = false

	if get_parent() is RigidBody3D:
		_was_frozen = get_parent().freeze
		get_parent().freeze_mode = RigidBody3D.FREEZE_MODE_KINEMATIC
		get_parent().freeze = true


# Who holds it now: this player moves it with the physics of Godot from where the room says, anyone else and it is drawn again
func _authority_changed(mine: bool, held: Dictionary) -> void:
	var body := get_parent() as Node3D

	_held = mine
	_place(body, held.get("position", Vector3.ZERO), held.get("rotation", Quaternion.IDENTITY))
	_last = _body_pose(body).origin

	if body is RigidBody3D:
		body.freeze = not mine or _was_frozen

		if mine and not _was_frozen:
			body.linear_velocity = held.get("velocity", Vector3.ZERO)


# A copy where its owner was a little while ago, blended between the snapshots around that moment
func _draw(body: Node3D) -> void:
	if _room.is_ended():
		_room_ended()
		return

	var pose := _room.sync_sample(sync_object, _room.render_time(delay))

	if not pose.is_empty():
		_place(body, pose.position, pose.rotation)


func _room_ended() -> void:
	if authority == Authority.SERVER:
		if get_parent() is RigidBody3D:
			get_parent().freeze = _was_frozen

		_room = null
		sync_object = 0
		_held = false
		return

	if _copy:
		get_parent().queue_free()
		return

	_room = null
	sync_object = 0
	_spawning = false


func _exit_tree() -> void:
	_exit_tree_placed()

	if _room == null or sync_object == 0 or authority == Authority.SERVER:
		return

	preload("res://addons/ansekai/sync/sync_rooms.gd").of(get_tree()).forget(_room, sync_object)

	if not _copy and not _room.is_ended():
		_room.sync_despawn(sync_object)

	if not _copy:
		_room = null
		sync_object = 0
