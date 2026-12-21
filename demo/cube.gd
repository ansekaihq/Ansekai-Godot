extends CharacterBody3D

# A cube of Cube Party: the one of this player walks with the keys in main.gd, a copy of another player is made by AnsekaiSyncRooms from this
# scene and drawn where its player was a moment ago; its color and name come from the state of the room, through the scores of the party

var hue := -1
var label_text := ""
var _last := Vector3.ZERO
var _clock := 0.0

@onready var sync: AnsekaiSync = $AnsekaiSync


func _ready() -> void:
	var body := MeshInstance3D.new()
	var box := BoxMesh.new()
	var material := StandardMaterial3D.new()

	material.albedo_color = Color.WHITE
	material.roughness = 0.45
	box.size = Vector3(1, 1, 1)
	body.name = "Body"
	body.mesh = box
	body.position.y = 0.5
	body.material_override = material
	add_child(body)

	# Two eyes on its front, the front of a node is -Z
	for side in [-0.2, 0.2]:
		var eye := MeshInstance3D.new()
		var eye_box := BoxMesh.new()
		var dark := StandardMaterial3D.new()

		dark.albedo_color = Color("1c2233")
		eye_box.size = Vector3(0.14, 0.2, 0.05)
		eye.mesh = eye_box
		eye.material_override = dark
		eye.position = Vector3(side, 0.15, -0.51)
		body.add_child(eye)

	var label := Label3D.new()
	label.name = "Label"
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.position.y = 1.55
	label.font_size = 40
	label.outline_size = 10
	label.no_depth_test = true
	add_child(label)
	_last = position


func paint(to: int) -> void:
	if to != hue:
		hue = to
		($Body.material_override as StandardMaterial3D).albedo_color = Color.from_hsv(to / 360.0, 0.62, 0.97)


func name_it(text: String) -> void:
	if text != label_text:
		label_text = text
		($Label as Label3D).text = text


func _process(delta: float) -> void:
	if sync.is_mine():
		return

	_clock += delta

	var party := get_tree().get_first_node_in_group("party")
	var info: Dictionary = party.scores.get(sync.owner_id, {}) if party != null else {}

	if not info.is_empty():
		paint(info.hue)
		name_it(info.name)

	# A hop of the body while it walks on the floor
	var moving := _last.distance_to(position) > 0.01

	$Body.position.y = 0.5 + (absf(sin(_clock * 14.0)) * 0.12 if moving and position.y < 0.05 else 0.0)
	_last = position
