class_name AnsekaiWorldUpload
extends RefCounted

# Sends the file of a world like an exporter of Ansekai: a ticket from the main with a deploy key that writes, then the file to the home of the game
# A world with that name gets the file as its next version, a new locked world is made when there is none
# With a url over https the home has to be one too, "invalid_url" is the error of any other: neither the ticket nor the file goes there
#   var answer := await AnsekaiWorldUpload.send(self, url, game_id, deploy_key, "Arena", world.bytes)
#   answer.ok, answer.error, answer.body: {"version", "world": {"id", "name", "bodies", "triangles", ...}}


static func send(owner: Node, url: String, game_id: String, deploy_key: String, name: String, file: PackedByteArray) -> Dictionary:
	url = url.trim_suffix("/")

	var ticket := await _call(owner, url + "/api/worlds/ticket", ["Authorization: Bearer " + deploy_key, "Content-Type: application/json"],
		JSON.stringify({"gameId": game_id}).to_utf8_buffer())

	if not ticket.ok:
		return ticket

	var home := str(ticket.body.get("url", ""))

	if home != "" and not _goes_to(url, home):
		return {"ok": false, "status": 0, "error": "invalid_url", "message": "the home of the game isn't an https address", "body": {}}

	var target := (home.trim_suffix("/") if home != "" else url) + "/api/worlds/upload?name=" + name.uri_encode() + "&engine=godot"

	return await _call(owner, target, ["X-Ansekai-Ticket: " + str(ticket.body.get("ticket", "")), "Content-Type: application/octet-stream"], file)


# May a file for a server go to the home it named: over https whenever the server is, and an address without a space or a line end in it
static func _goes_to(url: String, home: String) -> bool:
	if home.contains(" ") or home.c_escape() != home:
		return false

	return home.begins_with("https://") or (home.begins_with("http://") and not url.to_lower().begins_with("https://"))


static func _call(owner: Node, url: String, headers: PackedStringArray, body: PackedByteArray) -> Dictionary:
	var http := HTTPRequest.new()

	# A redirect would take the key and the file to an address nobody checked
	http.max_redirects = 0
	http.timeout = 300
	owner.add_child(http)

	if http.request_raw(url, headers, HTTPClient.METHOD_POST, body) != OK:
		http.queue_free()
		return {"ok": false, "status": 0, "error": "network_error", "body": {}}

	var done: Array = await http.request_completed
	var status: int = done[1]
	var parsed = JSON.parse_string(done[3].get_string_from_utf8())
	var answer: Dictionary = parsed if parsed is Dictionary else {}

	http.queue_free()

	if done[0] != HTTPRequest.RESULT_SUCCESS:
		return {"ok": false, "status": 0, "error": "network_error", "body": answer}

	if status < 200 or status >= 300:
		return {"ok": false, "status": status, "error": answer.get("error", "http_%d" % status), "message": answer.get("message", ""), "body": answer}

	return {"ok": true, "status": status, "error": "", "body": answer}
