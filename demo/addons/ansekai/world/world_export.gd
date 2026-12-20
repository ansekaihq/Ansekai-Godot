class_name AnsekaiWorldExport
extends RefCounted

# The still collision of a scene as the file of a world, docs/worlds.md of Ansekai:
# "AWLD", the format, the size of the JSON, the JSON, zeros up to 4 bytes, then the data
# Every CollisionShape3D of a StaticBody3D goes in, one under a node of the group ansekai_ignore stays out. A body with an AnsekaiSync of the
# authority SERVER goes in as an object that moves, with its key: dynamic for a RigidBody3D that isn't frozen, kinematic otherwise. Godot is y up and right handed
# like the server, so places go as they are; a scale is baked into the shape, the server never scales
#   var world := AnsekaiWorldExport.export_scene(EditorInterface.get_edited_scene_root())
#   world.bytes, world.bodies, world.objects, world.triangles, world.skipped, world.keys_given

const MAX_CONVEX_POINTS := 256
const MAX_HEIGHTFIELD := 2049

var _bodies := []
var _objects := []
var _keys := {}
var _keys_given := 0
var _moving = null # The object being added: {"key", "motion", "mass"}, null for a still body
var _data := PackedByteArray()
var _triangles := 0
var _skipped := []


static func export_scene(root: Node, scene := "") -> Dictionary:
	var world := AnsekaiWorldExport.new()

	world._walk(root, root)

	var source := {"engine": "godot", "version": Engine.get_version_info().string, "scene": scene if scene != "" else root.scene_file_path.get_file()}
	var document := {"bodies": world._bodies, "source": source}

	if not world._objects.is_empty():
		document.objects = world._objects

	var text := JSON.stringify(document).to_utf8_buffer()
	var file := PackedByteArray()

	file.append_array("AWLD".to_ascii_buffer())
	file.resize(12)
	file.encode_u32(4, 1)
	file.encode_u32(8, text.size())
	file.append_array(text)
	file.resize((file.size() + 3) / 4 * 4)
	file.append_array(world._data)

	return {"bytes": file, "bodies": world._bodies.size(), "objects": world._objects.size(), "triangles": world._triangles, "skipped": world._skipped,
		"keys_given": world._keys_given}


func _walk(node: Node, root: Node) -> void:
	if node.is_in_group("ansekai_ignore") or node is AnsekaiSync:
		return

	# A body with an AnsekaiSync moves: one of the server goes in as an object, one of a player stays out
	var sync := _sync_of(node)

	if sync != null:
		if sync.authority == AnsekaiSync.Authority.SERVER:
			_add_object(node, sync, root)
		return

	if node is CollisionShape3D and node.get_parent() is StaticBody3D and node.shape != null and not node.disabled:
		_add(String(node.get_parent().name), node, _placed(node, root))

	for child in node.get_children():
		_walk(child, root)


func _sync_of(body: Node) -> AnsekaiSync:
	for child in body.get_children():
		if child is AnsekaiSync:
			return child
	return null


# A body of the server is its first shape, a copy made in the editor has the key of the one it was copied from and gets another
func _add_object(body: Node, sync: AnsekaiSync, root: Node) -> void:
	var shape: CollisionShape3D = null

	for child in body.get_children():
		if child is CollisionShape3D and child.shape != null and not child.disabled:
			shape = child
			break

	if shape == null:
		_skipped.append("%s (an AnsekaiSync of the server with no CollisionShape3D)" % body.name)
		return

	if sync.key == "" or _keys.has(sync.key):
		sync.key = "%08x%04x" % [randi(), randi() & 0xffff]
		_keys_given += 1

	_keys[sync.key] = true
	_moving = {"key": sync.key, "motion": "dynamic" if body is RigidBody3D and not body.freeze else "kinematic", "mass": body.mass if body is RigidBody3D else 1.0}
	_add(String(body.name), shape, _placed(shape, root))
	_moving = null


# The place of a node from the root of the scene: an exporter may run on a scene that isn't in a tree
func _placed(node: Node, root: Node) -> Transform3D:
	var at := Transform3D.IDENTITY

	while node != null and node != root.get_parent():
		if node is Node3D:
			at = node.transform * at
		node = node.get_parent()

	return at


func _floats(values: PackedFloat32Array, count := -1) -> Dictionary:
	var part := {"offset": _data.size(), "count": values.size() if count < 0 else count}

	_data.append_array(values.to_byte_array())
	return part


func _vectors(points: PackedVector3Array, transform: Transform3D) -> Dictionary:
	var values := PackedFloat32Array()

	for point in points:
		var moved := transform * point
		values.append_array([moved.x, moved.y, moved.z])

	return _floats(values, points.size())


func _body(name: String, at: Transform3D, shape: Dictionary) -> void:
	var turn := at.basis.orthonormalized().get_rotation_quaternion()
	var body := {"name": name, "position": [at.origin.x, at.origin.y, at.origin.z], "rotation": [turn.x, turn.y, turn.z, turn.w], "shape": shape}

	if _moving == null:
		_bodies.append(body)
		return

	# A mesh or a heightmap can't move
	if shape.type == "mesh" or shape.type == "heightfield":
		_skipped.append("%s (a %s can't move, give it a box, sphere, capsule, cylinder or convex shape)" % [name, shape.type])
		return

	body.key = _moving.key
	body.motion = _moving.motion
	body.mass = _moving.mass
	_objects.append(body)


func _add(name: String, node: CollisionShape3D, at: Transform3D) -> void:
	var scale := at.basis.get_scale().abs()
	var shape := node.shape
	var sized := Transform3D(Basis.from_scale(scale), Vector3.ZERO) # What the shape is made of, scaled, before the turn and the place

	if shape is BoxShape3D:
		var half: Vector3 = shape.size * scale / 2
		_body(name, at, {"type": "box", "halfExtents": [half.x, half.y, half.z]})
	elif shape is SphereShape3D:
		_body(name, at, {"type": "sphere", "radius": shape.radius * max(scale.x, scale.y, scale.z)})
	elif shape is CapsuleShape3D:
		# Godot counts the whole height, the server half of the straight part
		var radius: float = shape.radius * max(scale.x, scale.z)
		var half: float = shape.height * scale.y / 2 - radius

		if half < 0.001:
			_body(name, at, {"type": "sphere", "radius": radius})
		else:
			_body(name, at, {"type": "capsule", "radius": radius, "halfHeight": half})
	elif shape is CylinderShape3D:
		_body(name, at, {"type": "cylinder", "radius": shape.radius * max(scale.x, scale.z), "halfHeight": shape.height * scale.y / 2})
	elif shape is ConvexPolygonShape3D:
		if shape.points.size() > MAX_CONVEX_POINTS:
			_skipped.append("%s (a convex of more than %d points)" % [name, MAX_CONVEX_POINTS])
			return
		_body(name, at, {"type": "convex", "points": _vectors(shape.points, sized)})
	elif shape is ConcavePolygonShape3D:
		var faces: PackedVector3Array = shape.get_faces()
		var indices := PackedInt32Array()

		for index in faces.size():
			indices.append(index)

		var vertices := _vectors(faces, sized)
		var part := {"offset": _data.size(), "count": indices.size()}

		_data.append_array(indices.to_byte_array())
		_triangles += indices.size() / 3
		_body(name, at, {"type": "mesh", "vertices": vertices, "indices": part})
	elif shape is HeightMapShape3D:
		_heightmap(name, shape, at)
	elif shape is WorldBoundaryShape3D:
		# A plane without an end, a wide slab under it does the same in a level
		var plane: Plane = at * (shape.plane as Plane)
		_body(name, Transform3D(Basis(Quaternion(Vector3.UP, plane.normal)), plane.normal * (plane.d - 0.5)), {"type": "box", "halfExtents": [5000, 0.5, 5000]})
	else:
		_skipped.append("%s (%s)" % [name, shape.get_class()])


# Godot centers a heightmap on its node, the server puts the body at its corner; one finer than the server takes is halved until it fits
func _heightmap(name: String, shape: HeightMapShape3D, at: Transform3D) -> void:
	if shape.map_width != shape.map_depth:
		_skipped.append("%s (a heightmap that isn't square)" % name)
		return

	var size: int = shape.map_width
	var every := 1

	while (size - 1) / every + 1 > MAX_HEIGHTFIELD:
		every *= 2

	var kept := (size - 1) / every + 1
	var samples := PackedFloat32Array()

	for row in kept:
		for column in kept:
			samples.append(shape.map_data[row * every * size + column * every])

	var scale := at.basis.get_scale().abs()
	var corner := at * Vector3(-(size - 1) / 2.0, 0, -(size - 1) / 2.0)

	_body(name, Transform3D(at.basis, corner), {"type": "heightfield", "size": kept, "scale": [scale.x * every, scale.y, scale.z * every], "samples": _floats(samples)})
