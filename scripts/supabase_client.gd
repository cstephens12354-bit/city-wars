extends Node

signal request_succeeded(operation: String, data: Variant)
signal request_failed(operation: String, message: String)

const CONFIG_PATH := "user://city_wars_network.cfg"

var supabase_url := ""
var anon_key := ""
var access_token := ""
var refresh_token := ""
var user_id := ""

var _http: HTTPRequest
var _busy := false
var _pending_operation := ""
var _current_url := ""
var _current_method := HTTPClient.METHOD_GET
var _current_payload: Dictionary = {}
var _retry_request: Dictionary = {}
var _retrying_after_refresh := false


func _ready() -> void:
	_http = HTTPRequest.new()
	_http.timeout = 25.0
	_http.use_threads = true
	add_child(_http)
	_http.request_completed.connect(_on_request_completed)
	_load_config()
	if not refresh_token.is_empty():
		call_deferred("_restore_session")


func is_configured() -> bool:
	return not supabase_url.is_empty() and not anon_key.is_empty()


func is_authenticated() -> bool:
	return not access_token.is_empty() and not user_id.is_empty()


func is_busy() -> bool:
	return _busy


func configure(project_url: String, public_anon_key: String) -> void:
	supabase_url = project_url.strip_edges().trim_suffix("/")
	anon_key = public_anon_key.strip_edges()
	_save_config()


func sign_up(email: String, password: String, username: String) -> void:
	if not _check_configuration():
		return
	if email.strip_edges().is_empty() or password.length() < 8 or username.strip_edges().is_empty():
		request_failed.emit("auth:signup", "Enter an email, a username and a password of at least 8 characters.")
		return
	var body := {
		"email": email.strip_edges(),
		"password": password,
		"data": {"username": username.strip_edges()}
	}
	_send("auth:signup", supabase_url + "/auth/v1/signup", HTTPClient.METHOD_POST, body, false)


func sign_in(email: String, password: String) -> void:
	if not _check_configuration():
		return
	if email.strip_edges().is_empty() or password.is_empty():
		request_failed.emit("auth:login", "Enter your email and password.")
		return
	var body := {"email": email.strip_edges(), "password": password}
	_send("auth:login", supabase_url + "/auth/v1/token?grant_type=password", HTTPClient.METHOD_POST, body, false)


func _restore_session() -> void:
	if not _check_configuration() or refresh_token.is_empty():
		return
	_send("auth:refresh", supabase_url + "/auth/v1/token?grant_type=refresh_token", HTTPClient.METHOD_POST, {"refresh_token": refresh_token}, false)


func call_rpc(function_name: String, arguments: Dictionary = {}) -> void:
	if not is_authenticated():
		request_failed.emit("rpc:" + function_name, "Sign in to the City Wars online world first.")
		return
	if function_name.is_empty() or function_name.contains("/"):
		request_failed.emit("rpc:" + function_name, "Invalid online action.")
		return
	_send("rpc:" + function_name, supabase_url + "/rest/v1/rpc/" + function_name, HTTPClient.METHOD_POST, arguments, true)


func sign_out() -> void:
	access_token = ""
	refresh_token = ""
	user_id = ""
	_save_config()
	request_succeeded.emit("auth:logout", {})


func _check_configuration() -> bool:
	if not is_configured():
		request_failed.emit("config", "Add your Supabase project URL and public anon key in Online settings.")
		return false
	return true


func _send(operation: String, url: String, method: int, payload: Dictionary, requires_auth: bool) -> void:
	if _busy:
		request_failed.emit(operation, "Another online request is still running. Please try again in a moment.")
		return
	var headers := PackedStringArray([
		"apikey: " + anon_key,
		"Content-Type: application/json",
		"Accept: application/json"
	])
	if requires_auth:
		headers.append("Authorization: Bearer " + access_token)
	_pending_operation = operation
	_current_url = url
	_current_method = method
	_current_payload = payload.duplicate(true)
	_busy = true
	var error := _http.request(url, headers, method, JSON.stringify(payload))
	if error != OK:
		_busy = false
		_pending_operation = ""
		request_failed.emit(operation, "Could not start the network request (error %d)." % error)


func _on_request_completed(result: int, response_code: int, _headers: PackedStringArray, body: PackedByteArray) -> void:
	var operation := _pending_operation
	_busy = false
	_pending_operation = ""

	if result != HTTPRequest.RESULT_SUCCESS:
		request_failed.emit(operation, "Network request failed. Check your connection and Supabase URL.")
		return

	var raw := body.get_string_from_utf8()
	var parsed: Variant = JSON.parse_string(raw) if not raw.is_empty() else {}
	if response_code == 401 and operation.begins_with("rpc:") and not refresh_token.is_empty():
		_retry_request = {
			"operation": operation,
			"url": _current_url,
			"method": _current_method,
			"payload": _current_payload.duplicate(true)
		}
		_retrying_after_refresh = true
		_send("auth:refresh", supabase_url + "/auth/v1/token?grant_type=refresh_token", HTTPClient.METHOD_POST, {"refresh_token": refresh_token}, false)
		return
	if response_code < 200 or response_code >= 300:
		if operation == "auth:refresh":
			access_token = ""
			refresh_token = ""
			user_id = ""
			_save_config()
		request_failed.emit(operation, _read_error_message(parsed, response_code))
		return

	if operation == "auth:login" or operation == "auth:signup" or operation == "auth:refresh":
		if parsed is Dictionary:
			access_token = str(parsed.get("access_token", ""))
			refresh_token = str(parsed.get("refresh_token", ""))
			var user: Variant = parsed.get("user", {})
			if user is Dictionary:
				user_id = str(user.get("id", ""))
			if (operation == "auth:login" or operation == "auth:refresh") and access_token.is_empty():
				access_token = ""
				refresh_token = ""
				user_id = ""
				_save_config()
				request_failed.emit(operation, "Supabase did not return a valid session. Please sign in again.")
				return
			_save_config()

	if operation == "auth:refresh" and _retrying_after_refresh:
		var retry: Dictionary = _retry_request
		_retry_request.clear()
		_retrying_after_refresh = false
		_send(
			str(retry.get("operation", "")),
			str(retry.get("url", "")),
			int(retry.get("method", HTTPClient.METHOD_POST)),
			retry.get("payload", {}),
			true
		)
		return

	request_succeeded.emit(operation, parsed)


func _read_error_message(parsed: Variant, status_code: int) -> String:
	if parsed is Dictionary:
		for key in ["message", "msg", "error_description", "error", "details", "hint"]:
			if parsed.has(key) and not str(parsed[key]).is_empty():
				return "Online service (%d): %s" % [status_code, str(parsed[key])]
	return "Online service returned HTTP %d." % status_code


func _save_config() -> void:
	var config := ConfigFile.new()
	config.set_value("supabase", "url", supabase_url)
	config.set_value("supabase", "anon_key", anon_key)
	config.set_value("session", "refresh_token", refresh_token)
	config.set_value("session", "user_id", user_id)
	config.save(CONFIG_PATH)


func _load_config() -> void:
	var config := ConfigFile.new()
	if config.load(CONFIG_PATH) != OK:
		return
	supabase_url = str(config.get_value("supabase", "url", ""))
	anon_key = str(config.get_value("supabase", "anon_key", ""))
	refresh_token = str(config.get_value("session", "refresh_token", ""))
	user_id = str(config.get_value("session", "user_id", ""))
