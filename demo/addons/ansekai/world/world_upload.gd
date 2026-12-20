class_name AnsekaiWorldUpload
extends RefCounted

# Sends the file of a world like an exporter of Ansekai: a ticket from the main with a deploy key that writes, then the file to the home of the game
# A world with that name gets the file as its next version, a new locked world is made when there is none
#   var answer := await AnsekaiWorldUpload.send(self, url, game_id, deploy_key, "Arena", world.bytes)
#   answer.ok, answer.error, answer.body: {"version", "world": {"id", "name", "bodies", "triangles", ...}}


static func send(owner: Node, url: String, game_id: String, deploy_key: String, name: String, file: PackedByteArray) -> Dictionary:
	url = url.trim_suffix("/")

	var ticket := await _call(owner, url + "/api/worlds/ticket", ["Authorization: Bearer " + deploy_key, "Content-Type: application/json"],
		JSON.stringify({"gameId": game_id}).to_utf8_buffer())

	if not ticket.ok:
		return ticket

	var home: String = ticket.body.get("url", "")
	var target := (home.trim_suffix("/") if home != "" else url) + "/api/worlds/upload?name=" + name.uri_encode() + "&engine=godot"

	return await _call(owner, target, ["X-Ansekai-Ticket: " + str(ticket.body.get("ticket", "")), "Content-Type: application/octet-stream"], file)


static func _call(owner: Node, url: String, headers: PackedStringArray, body: PackedByteArray) -> Dictionary:
	var http := HTTPRequest.new()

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
