@tool
extends EditorPlugin

# Project > Tools > Ansekai: Export Scene sends the still collision of the edited scene to Worlds of the game as a locked world, a new export is its next
# version. The autoload AnsekaiSyncRooms makes the copies of the synced bodies of other players, also in a client that has none of its own
# Project Settings > Ansekai > Sync > Scenes is the list of scenes it makes them from
# The deploy key is a secret: it stays beside the settings of the editor, in a file only its user reads, and never in a file of the project

const DeployKey := preload("res://addons/ansekai/world/deploy_key.gd")
const SyncRooms := preload("res://addons/ansekai/sync/sync_rooms.gd")
const MENU := "Ansekai: Export Scene..."

var _dialog: ConfirmationDialog
var _fields := {}
var _status: Label


func _enter_tree() -> void:
	add_autoload_singleton("AnsekaiSyncRooms", "res://addons/ansekai/sync/sync_rooms.gd")
	add_tool_menu_item(MENU, _open)
	_add_setting()


func _exit_tree() -> void:
	remove_tool_menu_item(MENU)
	remove_autoload_singleton("AnsekaiSyncRooms")

	if _dialog != null:
		_dialog.queue_free()


# The list of synced scenes shows up in the settings of the project, an empty one isn't written to project.godot
func _add_setting() -> void:
	if not ProjectSettings.has_setting(SyncRooms.SCENES):
		ProjectSettings.set_setting(SyncRooms.SCENES, PackedStringArray())

	ProjectSettings.set_initial_value(SyncRooms.SCENES, PackedStringArray())
	ProjectSettings.set_as_basic(SyncRooms.SCENES, true)
	ProjectSettings.add_property_info({"name": SyncRooms.SCENES, "type": TYPE_PACKED_STRING_ARRAY, "hint": PROPERTY_HINT_TYPE_STRING,
		"hint_string": "%d/%d:*.tscn,*.scn" % [TYPE_STRING, PROPERTY_HINT_FILE]})


func _setting(name: String, fallback := "") -> String:
	return str(EditorInterface.get_editor_settings().get_project_metadata("ansekai", name, fallback))


func _key_folder() -> String:
	return EditorInterface.get_editor_paths().get_config_dir().path_join("ansekai")


func _read_key() -> String:
	return DeployKey.read(_key_folder(), ProjectSettings.globalize_path("res://"))


func _write_key(key: String) -> void:
	var error := DeployKey.write(_key_folder(), ProjectSettings.globalize_path("res://"), key)

	if error != OK:
		push_warning("Ansekai: the deploy key couldn't be kept in %s: %s" % [_key_folder(), error_string(error)])


# Version 1.4 kept the key in the metadata of the project, it moves out of there once
func _move_key() -> void:
	var before := _setting("deploy_key")

	if before == "":
		return

	if _read_key() == "":
		_write_key(before)

	# A key that couldn't be written stays where it was
	if _read_key() != "":
		EditorInterface.get_editor_settings().set_project_metadata("ansekai", "deploy_key", null)


func _open() -> void:
	var scene := EditorInterface.get_edited_scene_root()

	if _dialog == null:
		_make_dialog()

	_move_key()
	_fields.url.text = _setting("url")
	_fields.game.text = _setting("game")
	_fields.key.text = _read_key()
	_fields.world.text = _setting("world." + (scene.scene_file_path if scene else ""), scene.name if scene else "")
	_status.text = "" if scene else "Open the scene to export first."
	_dialog.popup_centered(Vector2i(520, 0))


func _make_dialog() -> void:
	_dialog = ConfirmationDialog.new()
	_dialog.title = "Export to Ansekai"
	_dialog.ok_button_text = "Export"
	_dialog.confirmed.connect(_export)

	var box := VBoxContainer.new()
	var about := Label.new()

	about.text = "The still collision of this scene goes to Worlds of the game. A world with this name gets the export as its next version, a template opens its rooms with it after its next publish."
	about.autowrap_mode = TextServer.AUTOWRAP_WORD
	box.add_child(about)

	for field in [["url", "Server", "https://ansekai.dev"], ["game", "Game id", "From the address of the game in the panel"], ["key", "Deploy key", "One that writes, from Settings > Deploy keys"], ["world", "World", "Arena"]]:
		var row := HBoxContainer.new()
		var label := Label.new()
		var edit := LineEdit.new()

		label.text = field[1]
		label.custom_minimum_size.x = 110
		edit.placeholder_text = field[2]
		edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		edit.secret = field[0] == "key"
		row.add_child(label)
		row.add_child(edit)
		box.add_child(row)
		_fields[field[0]] = edit

	_status = Label.new()
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD
	box.add_child(_status)
	_dialog.add_child(box)
	EditorInterface.get_base_control().add_child(_dialog)


func _export() -> void:
	var scene := EditorInterface.get_edited_scene_root()
	var settings := EditorInterface.get_editor_settings()
	var url: String = _fields.url.text.strip_edges()
	var game: String = _fields.game.text.strip_edges()
	var key: String = _fields.key.text.strip_edges()
	var world: String = _fields.world.text.strip_edges()

	if scene == null or url == "" or game == "" or key == "" or world == "":
		_say("Fill in every field, with the scene to export open.")
		return

	settings.set_project_metadata("ansekai", "url", url)
	settings.set_project_metadata("ansekai", "game", game)
	settings.set_project_metadata("ansekai", "world." + scene.scene_file_path, world)

	if key != _read_key():
		_write_key(key)

	var made := AnsekaiWorldExport.export_scene(scene)

	if made.bodies == 0 and made.objects == 0:
		_say("This scene has no CollisionShape3D under a StaticBody3D.")
		return

	# New keys live in the scene, it keeps them once it is saved
	if made.keys_given > 0:
		EditorInterface.mark_scene_as_unsaved()

	print("Ansekai: sending %d bodies of %s as %s" % [made.bodies, scene.name, world])

	var answer := await AnsekaiWorldUpload.send(EditorInterface.get_base_control(), url, game, key, world, made.bytes)

	if not answer.ok:
		_say("The deploy key isn't one of this game that writes." if answer.status == 401 else "It couldn't be sent: %s %s" % [answer.error, answer.get("message", "")])
		return

	var kept: Dictionary = answer.body.world
	var text := "%s v%d: %d bodies, %d that move, %d triangles." % [kept.name, answer.body.version, kept.bodies, made.objects, kept.triangles]

	if made.keys_given > 0:
		text += " %d bodies of the server got a key, save the scene." % made.keys_given

	if not made.skipped.is_empty():
		text += " Left out: " + ", ".join(made.skipped)

	_say(text, true)


func _say(text: String, sent := false) -> void:
	print("Ansekai: " + text)
	EditorInterface.get_editor_toaster().push_toast(text, EditorToaster.SEVERITY_INFO if sent else EditorToaster.SEVERITY_WARNING)
