extends Node3D

# Cube Party: every player is a cube in one arena, the room drops gems and the first cube on one gets the point
# The cube of a player is cube.tscn with an AnsekaiSync, so the other players see it with no code and the room knows where it is. The arena and the
# ball are in main.tscn: Export Scene sends them as the world of the room, then the room checks every move against the walls and moves the ball

# Fill these from the SDK page of the panel, then run the scene
@export var url := "http://127.0.0.1:4000"
@export var game_key := "191fff09b93b44169e4ede128a14f965"

const TEMPLATE := "cubes" # The room template in the panel, cubes.luau and cubes.kumi.json
const SPEED := 6.0 # With a jump the cube stays under the 11 m a second the room lets res://cube.tscn go
const JUMP := 7.5
const GRAVITY := 22.0
const PUSH := 0.6 # How hard a cube pushes the ball it walks into
const SETTINGS := "user://cube-party.cfg" # The server, the key and the name typed last, every window of the machine shares them

var ansekai: AnsekaiClient
var room: AnsekaiRoom
var me := ""
var cube: CharacterBody3D
var gems := {} # Index of the gem to its node
var scores := {} # Player id to {name, score, hue}, the cubes of others read theirs here
var landed := true
var view_yaw := 0.0
var view_pitch := -0.45
var clock := 0.0

var camera: Camera3D
var front: CenterContainer
var url_edit: LineEdit
var key_edit: LineEdit
var name_edit: LineEdit
var play_button: Button
var status: Label
var hud: Control
var board: Label
var count_label: Label
var ping_label: Label
var toasts: VBoxContainer
var hint: Label


func _ready() -> void:
	add_to_group("party")
	build_world()
	build_ui()

	ansekai = AnsekaiClient.new()
	add_child(ansekai)

	# What the Main node says wins, then what was typed last time
	var saved := ConfigFile.new()
	saved.load(SETTINGS)
	url_edit.text = saved.get_value("play", "url", url) if url == "http://127.0.0.1:4000" else url
	key_edit.text = game_key if not game_key.is_empty() else saved.get_value("play", "key", "")
	name_edit.text = saved.get_value("play", "name", "")

	# Every window keeps its session in a file of its own, so two windows of one machine are two players: run one with --profile=2
	var profile := profile_name()

	if not profile.is_empty():
		ansekai.storage_path = "user://ansekai-%s.json" % profile


# The name after --profile= on the command line, Godot gives it with the launch arguments of a run instance
func profile_name() -> String:
	for argument in OS.get_cmdline_user_args() + OS.get_cmdline_args():
		if argument.begins_with("--profile="):
			return argument.substr(10).validate_filename()

	return ""


# The arena

func colored(color: Color, emission := 0.0) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.roughness = 0.45

	if emission > 0.0:
		material.emission_enabled = true
		material.emission = color
		material.emission_energy_multiplier = emission

	return material


func build_world() -> void:
	var environment := Environment.new()
	var sky := Sky.new()
	var sky_material := ProceduralSkyMaterial.new()

	sky_material.sky_top_color = Color("6fa8ff")
	sky_material.sky_horizon_color = Color("cfe3ff")
	sky_material.ground_horizon_color = Color("cfe3ff")
	sky_material.ground_bottom_color = Color("8fa3bf")
	sky.sky_material = sky_material
	environment.background_mode = Environment.BG_SKY
	environment.sky = sky
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	environment.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	environment.glow_enabled = true
	environment.glow_intensity = 0.9

	var world := WorldEnvironment.new()
	world.environment = environment
	add_child(world)

	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-55, 35, 0)
	sun.shadow_enabled = true
	sun.light_energy = 1.2
	add_child(sun)

	# A checkered floor from an image made here
	var image := Image.create(2, 2, false, Image.FORMAT_RGB8)
	image.set_pixel(0, 0, Color("e9eef5"))
	image.set_pixel(1, 1, Color("e9eef5"))
	image.set_pixel(1, 0, Color("d3dceb"))
	image.set_pixel(0, 1, Color("d3dceb"))

	var floor_material := StandardMaterial3D.new()
	floor_material.albedo_texture = ImageTexture.create_from_image(image)
	floor_material.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	floor_material.uv1_scale = Vector3(20, 20, 1)
	floor_material.roughness = 0.9

	# The floor and the walls of the arena are the bodies of the scene, each gets a box to look at of the size of its shape
	for body in $Arena.get_children():
		var shape := body.get_node("Shape") as CollisionShape3D
		var box := BoxMesh.new()
		var look := MeshInstance3D.new()

		box.size = (shape.shape as BoxShape3D).size
		look.mesh = box

		if body.name == "Floor":
			floor_material.uv1_scale = Vector3(60, 60, 1)
			look.material_override = floor_material
		else:
			look.material_override = colored(Color("7c8db5"))

		body.add_child(look)

	# The ball of the scene: the room moves it once Export Scene sent it with the world, a cube that walks into it holds it for a while
	var ball := MeshInstance3D.new()
	var sphere := SphereMesh.new()

	sphere.radius = 0.6
	sphere.height = 1.2
	ball.mesh = sphere
	ball.material_override = colored(Color("ff9f43"))
	$Ball.add_child(ball)

	# Towers in the corners, only to look at

	var tower_colors := [Color("ff7a8a"), Color("ffc94a"), Color("5ed49a"), Color("6aa8ff")]
	var corners := [Vector3(-21.5, 0, -21.5), Vector3(21.5, 0, -21.5), Vector3(-21.5, 0, 21.5), Vector3(21.5, 0, 21.5)]

	for index in corners.size():
		var tower := MeshInstance3D.new()
		var box := BoxMesh.new()
		box.size = Vector3(2, 4 + index, 2)
		tower.mesh = box
		tower.material_override = colored(tower_colors[index])
		tower.position = corners[index] + Vector3(0, (4 + index) / 2.0, 0)
		add_child(tower)

	camera = Camera3D.new()
	camera.fov = 65
	camera.position = Vector3(0, 14, 26)
	add_child(camera)


# The cube of this player, made for each arena: its AnsekaiSync tells the room about it once the client joined, and takes it away with the cube
func make_cube() -> void:
	cube = load("res://cube.tscn").instantiate()
	cube.position = Vector3(randf_range(-8, 8), 0, randf_range(-8, 8))
	add_child(cube)
	cube.name_it("You")


func make_gem() -> MeshInstance3D:
	var gem := MeshInstance3D.new()
	var box := BoxMesh.new()

	box.size = Vector3(0.5, 0.5, 0.5)
	gem.mesh = box
	gem.material_override = colored(Color("4fe3ff"), 2.5)
	gem.rotation = Vector3(PI / 4, 0, PI / 4)
	add_child(gem)
	return gem


# The screen

func build_ui() -> void:
	var layer := CanvasLayer.new()
	add_child(layer)

	var panel_style := StyleBoxFlat.new()
	panel_style.bg_color = Color(0.08, 0.1, 0.16, 0.86)
	panel_style.set_corner_radius_all(18)
	panel_style.set_content_margin_all(24)

	front = CenterContainer.new()
	front.set_anchors_preset(Control.PRESET_FULL_RECT)
	front.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(front)

	var card := PanelContainer.new()
	card.add_theme_stylebox_override("panel", panel_style)
	card.custom_minimum_size = Vector2(400, 0)
	front.add_child(card)

	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 12)
	card.add_child(column)

	var title := Label.new()
	title.text = "Cube Party"
	title.add_theme_font_size_override("font_size", 40)
	column.add_child(title)

	var lead := Label.new()
	lead.text = "Grab the glowing gems before the other cubes do. Every gem is a point, the room decides who got it first."
	lead.autowrap_mode = TextServer.AUTOWRAP_WORD
	lead.add_theme_color_override("font_color", Color("b8c2d8"))
	column.add_child(lead)

	url_edit = LineEdit.new()
	url_edit.placeholder_text = "Server, like http://127.0.0.1:4000"
	column.add_child(url_edit)

	key_edit = LineEdit.new()
	key_edit.placeholder_text = "Game key from the SDK page of the panel"
	key_edit.secret = true
	column.add_child(key_edit)

	name_edit = LineEdit.new()
	name_edit.placeholder_text = "Your name"
	name_edit.max_length = 16
	column.add_child(name_edit)

	play_button = Button.new()
	play_button.text = "Play"
	play_button.custom_minimum_size = Vector2(0, 44)
	play_button.pressed.connect(play)
	column.add_child(play_button)

	status = Label.new()
	status.autowrap_mode = TextServer.AUTOWRAP_WORD
	status.add_theme_color_override("font_color", Color("ff9aa6"))
	column.add_child(status)

	var keys := Label.new()
	keys.text = "WASD move · Space jump · click and move the mouse to look · Esc frees the mouse"
	keys.autowrap_mode = TextServer.AUTOWRAP_WORD
	keys.add_theme_font_size_override("font_size", 13)
	keys.add_theme_color_override("font_color", Color("8b96ad"))
	column.add_child(keys)

	hud = Control.new()
	hud.set_anchors_preset(Control.PRESET_FULL_RECT)
	hud.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hud.visible = false
	layer.add_child(hud)

	var board_panel := PanelContainer.new()
	var board_style := panel_style.duplicate() as StyleBoxFlat
	board_style.set_content_margin_all(14)
	board_panel.add_theme_stylebox_override("panel", board_style)
	board_panel.position = Vector2(16, 16)
	hud.add_child(board_panel)

	var board_column := VBoxContainer.new()
	board_panel.add_child(board_column)

	count_label = Label.new()
	count_label.add_theme_color_override("font_color", Color("8b96ad"))
	board_column.add_child(count_label)

	board = Label.new()
	board.add_theme_font_size_override("font_size", 18)
	board_column.add_child(board)

	ping_label = Label.new()
	ping_label.add_theme_font_size_override("font_size", 12)
	ping_label.add_theme_color_override("font_color", Color("8b96ad"))
	board_column.add_child(ping_label)

	toasts = VBoxContainer.new()
	toasts.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	toasts.position = Vector2(-280, 16)
	toasts.custom_minimum_size = Vector2(264, 0)
	toasts.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hud.add_child(toasts)

	hint = Label.new()
	hint.text = "Click to look around"
	hint.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	hint.position = Vector2(-80, -48)
	hint.add_theme_color_override("font_color", Color("3a4560"))
	hud.add_child(hint)


func toast(text: String, color := Color.WHITE) -> void:
	var line := Label.new()
	line.text = text
	line.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	line.add_theme_color_override("font_color", color)
	line.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.6))
	line.add_theme_constant_override("outline_size", 6)
	line.add_theme_font_size_override("font_size", 18)
	toasts.add_child(line)

	var fade := create_tween()
	fade.tween_interval(2.5)
	fade.tween_property(line, "modulate:a", 0.0, 0.6)
	fade.tween_callback(line.queue_free)


# Joining

func play() -> void:
	if key_edit.text.strip_edges().is_empty():
		status.text = "Put the game key of your game, it is on the SDK page of the panel."
		return

	var saved := ConfigFile.new()
	saved.set_value("play", "url", url_edit.text.strip_edges())
	saved.set_value("play", "key", key_edit.text.strip_edges())
	saved.set_value("play", "name", name_edit.text.strip_edges())
	saved.save(SETTINGS)

	# The client is made with the first call, so the fields count until then
	ansekai.url = url_edit.text.strip_edges()
	ansekai.game_key = key_edit.text.strip_edges()
	play_button.disabled = true
	status.text = "Connecting..."

	# A guest keeps its id on this device, the session file is in user://
	var known = (await ansekai.me().done)

	if not known.ok:
		stop("Can't reach the server: %s" % known.error)
		return

	if known.body.player == null:
		var signed = await ansekai.guest().done

		if not signed.ok:
			stop("Guest failed: %s. Turn on Guest in Auth of the game." % signed.error)
			return

	me = ansekai.player().id

	# An arena with room, or a new one when every arena is full
	var listed = await ansekai.request("rooms.list", {"template": TEMPLATE}).done
	var room_id := ""

	if listed.ok:
		for info in listed.body.rooms:
			if info.players < info.maxPlayers:
				room_id = info.id
				break

	if room_id.is_empty():
		var made = await ansekai.request("rooms.create", {"template": TEMPLATE}).done

		if not made.ok:
			stop("No arena: %s. Add the cubes template, README says how." % made.error)
			return

		room_id = made.body.room.id

	make_cube()
	room = ansekai.join(room_id)
	room.state_changed.connect(on_state)
	room.message.connect(on_message)
	room.failed.connect(func(error): stop("Joining failed: %s" % error))
	room.closed.connect(func(reason, result): stop("The arena closed: %s" % reason))
	room.lost.connect(func(): stop("The connection dropped."))
	room.joined.connect(on_joined)


func on_joined(_info, _players) -> void:
	var chosen := name_edit.text.strip_edges()

	room.send({"kind": "hello", "name": chosen if not chosen.is_empty() else "Cube"})
	front.visible = false
	hud.visible = true
	status.text = ""


func stop(why: String) -> void:
	status.text = why
	play_button.disabled = false
	front.visible = true
	hud.visible = false
	room = null
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE

	if cube != null:
		cube.queue_free()
		cube = null

	for index in gems:
		gems[index].queue_free()

	gems.clear()
	scores.clear()


# What the room says

func on_state(change: Dictionary) -> void:
	for key in change.set:
		var value = change.set[key]

		if key.begins_with("gems/"):
			var index: String = key.substr(5)

			if not gems.has(index):
				gems[index] = make_gem()

			gems[index].position = value
			continue

		if not key.begins_with("players/"):
			continue

		var id: String = key.substr(8)
		scores[id] = {"name": value.name, "score": value.score, "hue": value.hue}

		if id == me and cube != null:
			cube.paint(value.hue)

	for key in change.removed:
		if key.begins_with("players/"):
			var id: String = key.substr(8)

			if scores.has(id) and id != me:
				toast("%s left" % scores[id].name, Color("b8c2d8"))

			scores.erase(id)

	update_board()


func on_message(data) -> void:
	if not data is Dictionary or data.get("kind") != "pick":
		return

	var who: String = "You" if data.by == me else scores.get(data.by, {}).get("name", "A cube")
	toast("%s got a gem" % who, Color("4fe3ff") if data.by == me else Color.WHITE)
	burst(Vector3(data.at.x, data.at.y, data.at.z))

	if data.by == me and cube != null:
		var pop := create_tween()
		pop.tween_property(cube.get_node("Body"), "scale", Vector3(1.35, 1.35, 1.35), 0.08)
		pop.tween_property(cube.get_node("Body"), "scale", Vector3.ONE, 0.18)


# Small cubes fly out of a gem that was taken
func burst(at: Vector3) -> void:
	for index in 10:
		var bit := MeshInstance3D.new()
		var box := BoxMesh.new()
		box.size = Vector3(0.15, 0.15, 0.15)
		bit.mesh = box
		bit.material_override = colored(Color("4fe3ff"), 3.0)
		bit.position = at
		add_child(bit)

		var away := Vector3(randf_range(-1, 1), randf_range(0.6, 1.6), randf_range(-1, 1)).normalized() * randf_range(1.2, 2.2)
		var fly := create_tween().set_parallel()
		fly.tween_property(bit, "position", at + away, 0.5).set_ease(Tween.EASE_OUT)
		fly.tween_property(bit, "scale", Vector3.ZERO, 0.5)
		fly.chain().tween_callback(bit.queue_free)


func update_board() -> void:
	var rows := []

	for id in scores:
		rows.append([id, scores[id]])

	rows.sort_custom(func(a, b): return a[1].score > b[1].score)

	var lines := []

	for index in mini(rows.size(), 6):
		var row = rows[index]
		lines.append("%d. %s   %d" % [index + 1, ("%s (you)" % row[1].name) if row[0] == me else row[1].name, row[1].score])

	board.text = "\n".join(lines)
	count_label.text = "%d cube%s in the arena" % [scores.size(), "" if scores.size() == 1 else "s"]


# Every frame

func _unhandled_input(event: InputEvent) -> void:
	if room == null:
		return

	if event is InputEventMouseButton and event.pressed:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED

	if event is InputEventKey and event.pressed and event.physical_keycode == KEY_ESCAPE:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE

	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		view_yaw -= event.relative.x * 0.005
		view_pitch = clampf(view_pitch - event.relative.y * 0.004, -1.2, -0.1)


func _process(delta: float) -> void:
	clock += delta

	if room != null:
		var ping := room.ping()
		ping_label.text = "" if ping < 0 else "%d ms" % roundi(ping * 1000)

	for index in gems:
		var gem: MeshInstance3D = gems[index]
		gem.rotate_y(delta * 2.0)
		gem.position.y = 0.6 + sin(clock * 3.0 + float(index)) * 0.12

	hint.visible = room != null and Input.mouse_mode != Input.MOUSE_MODE_CAPTURED
	follow(delta)


func _physics_process(delta: float) -> void:
	if room != null and cube != null:
		walk(delta)


# The cube walks where the camera looks, it turns towards where it goes; the walls stop it here and in the room alike
func walk(delta: float) -> void:
	var input := Vector2.ZERO

	if Input.is_physical_key_pressed(KEY_W):
		input.y += 1
	if Input.is_physical_key_pressed(KEY_S):
		input.y -= 1
	if Input.is_physical_key_pressed(KEY_D):
		input.x += 1
	if Input.is_physical_key_pressed(KEY_A):
		input.x -= 1

	var forward := Vector3(-sin(view_yaw), 0, -cos(view_yaw))
	var right := Vector3(cos(view_yaw), 0, -sin(view_yaw))
	var direction := (forward * input.y + right * input.x).normalized()

	cube.velocity.x = direction.x * SPEED
	cube.velocity.z = direction.z * SPEED

	if direction != Vector3.ZERO:
		cube.rotation.y = lerp_angle(cube.rotation.y, atan2(-direction.x, -direction.z), minf(1.0, delta * 12.0))

	if Input.is_physical_key_pressed(KEY_SPACE) and cube.is_on_floor():
		cube.velocity.y = JUMP
		landed = false

	cube.velocity.y -= GRAVITY * delta
	cube.move_and_slide()

	# A cube pushes the ball it walks into, the room hands the ball to this player for that
	for index in cube.get_slide_collision_count():
		var hit := cube.get_slide_collision(index)

		if hit.get_collider() is RigidBody3D:
			(hit.get_collider() as RigidBody3D).apply_central_impulse(-hit.get_normal() * PUSH)

	# A landing squashes the cube for a moment
	if cube.is_on_floor() and not landed:
		landed = true
		var squash := create_tween()
		squash.tween_property(cube.get_node("Body"), "scale", Vector3(1.25, 0.75, 1.25), 0.06)
		squash.tween_property(cube.get_node("Body"), "scale", Vector3.ONE, 0.16)


func follow(delta: float) -> void:
	var target := (cube.position if cube != null else Vector3.ZERO) + Vector3(0, 0.6, 0)
	var back := Vector3(sin(view_yaw) * cos(view_pitch), -sin(view_pitch), cos(view_yaw) * cos(view_pitch)) * 8.0
	var wanted := target + back

	if room == null or cube == null:
		# Before playing the camera turns slowly around the arena
		wanted = Vector3(sin(clock * 0.15) * 26.0, 14.0, cos(clock * 0.15) * 26.0)
		target = Vector3.ZERO

	camera.position = camera.position.lerp(wanted, minf(1.0, delta * 8.0))
	camera.look_at(target)
