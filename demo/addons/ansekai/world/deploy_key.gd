extends RefCounted

# The deploy key of a project on this machine. It is a secret of the developer and not a part of the game, so it stays beside the settings of the
# editor in a folder and a file only its user opens, and nothing of the project holds it. Windows has no such rights, the folder of the user keeps others out

const FILE := "deploy_keys.cfg"
const OWNER_FILE := FileAccess.UNIX_READ_OWNER | FileAccess.UNIX_WRITE_OWNER
const OWNER_FOLDER := OWNER_FILE | FileAccess.UNIX_EXECUTE_OWNER


# The key kept for a project, empty when there is none
static func read(folder: String, project: String) -> String:
	var keys := ConfigFile.new()

	return str(keys.get_value("keys", project, "")) if keys.load(folder.path_join(FILE)) == OK else ""


# Godot makes a new file with every save, so the folder closes first and nobody opens the file before its own rights are set
static func write(folder: String, project: String, key: String) -> Error:
	var keys := ConfigFile.new()
	var path := folder.path_join(FILE)
	var error := DirAccess.make_dir_recursive_absolute(folder)

	if error == OK:
		error = _close(folder, OWNER_FOLDER)

	if error != OK:
		return error

	keys.load(path)
	keys.set_value("keys", project, key)
	error = keys.save(path)
	return _close(path, OWNER_FILE) if error == OK else error


static func _close(path: String, rights: int) -> Error:
	var error := FileAccess.set_unix_permissions(path, rights)

	return OK if error == ERR_UNAVAILABLE else error
