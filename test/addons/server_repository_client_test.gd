extends GdUnitTestSuite

var test_port := TestPorts.at(33230)
const INFO := {"name": "Hal's game", "port": 31000, "protocol": 1, "players": 1, "max_players": 8}

var _fake: FakeRepository = null
var _client: ServerRepositoryClient = null
var _registered: Array[String] = []
var _received: Array[Array] = []
var _failures: Array[String] = []


func before_test() -> void:
	_fake = FakeRepository.new()
	assert_int(_fake.listen(test_port)).is_equal(OK)
	add_child(_fake)
	_client = ServerRepositoryClient.new()
	_client.url = _fake.url()
	_client.registered.connect(func(id: String) -> void: _registered.append(id))
	_client.servers_received.connect(func(servers: Array) -> void: _received.append(servers))
	_client.failed.connect(func(message: String) -> void: _failures.append(message))
	add_child(_client)


func after_test() -> void:
	if is_instance_valid(_client):
		_client.free()
	_fake.stop()
	_fake.free()
	_registered.clear()
	_received.clear()
	_failures.clear()


func _wait_for(done: Callable, seconds: float = 3.0) -> bool:
	var deadline := Time.get_ticks_msec() + int(seconds * 1000.0)
	while not done.call() and Time.get_ticks_msec() < deadline:
		await await_idle_frame()
	return done.call()


func _wait(seconds: float) -> void:
	await _wait_for(func() -> bool: return false, seconds)


func test_only_http_and_https_urls_are_enabled() -> void:
	for url: String in ["", "   ", "ftp://x", "http://", "https://", "http:/127.0.0.1", "http://a b",
			"http://h", "http://host:99999", "http://host:0", "http://host:x", "http://repo.example.com/x?y",
			"http://repo.example.com/#x", "file:///etc/passwd", "http://[::1", "http://user@repo.example.com"]:
		_client.url = url
		assert_bool(_client.is_enabled()).override_failure_message("enabled: '%s'" % url).is_false()
	for url: String in ["http://127.0.0.1:1", "https://repo.example.com", "https://repo.example.com:8443/api/",
			"http://[2001:db8::1]:80", "http://localhost"]:
		_client.url = url
		assert_bool(_client.is_enabled()).override_failure_message("not enabled: '%s'" % url).is_true()


func test_an_unusable_url_makes_no_connection() -> void:
	for url: String in ["", "ftp://127.0.0.1:%d" % test_port, "http://127.0.0.1:%d?x" % test_port,
			"http://user@127.0.0.1:%d" % test_port, "http://user:secret@127.0.0.1:%d" % test_port]:
		_client.url = url
		var log := TestErrorLog.start()
		_client.register(INFO)
		_client.update(INFO)
		_client.fetch()
		_client.unregister()
		log.stop()
		assert_array(Array(log.errors())).is_empty()
		assert_array(Array(log.warnings())).is_empty()
	await _wait(0.5)
	assert_int(_fake.connections).is_equal(0)
	assert_array(_registered).is_empty()
	assert_array(_received).is_empty()
	assert_array(_failures).is_empty()


func test_register_update_and_unregister_reach_the_repository() -> void:
	var extra := INFO.duplicate()
	extra["player_name"] = "Ada"
	_client.register(extra)
	assert_bool(await _wait_for(func() -> bool: return _registered.size() == 1)).is_true()
	assert_array(_registered).is_equal(["s1"])
	assert_str(_fake.requests[0].method).is_equal("POST")
	assert_str(_fake.requests[0].path).is_equal("/servers")
	assert_dict(_fake.requests[0].body).is_equal(INFO)
	assert_str(_fake.requests[0].headers.get("user-agent")).is_equal(ServerRepositoryClient.USER_AGENT)

	var fuller := INFO.duplicate()
	fuller.players = 2
	_client.update(fuller)
	assert_bool(await _wait_for(func() -> bool: return _fake.requests.size() == 2)).is_true()
	assert_str(_fake.requests[1].method).is_equal("PUT")
	assert_str(_fake.requests[1].path).is_equal("/servers/s1")
	assert_dict(_fake.requests[1].body).is_equal(fuller)

	_client.unregister()
	assert_bool(await _wait_for(func() -> bool: return _fake.requests.size() == 3)).is_true()
	for request: Dictionary in _fake.requests:
		assert_str(request.headers.get("user-agent")).is_equal(ServerRepositoryClient.USER_AGENT)
	assert_str(_fake.requests[2].method).is_equal("DELETE")
	assert_str(_fake.requests[2].path).is_equal("/servers/s1")
	await _wait(0.3)
	assert_int(_fake.requests.size()).is_equal(3)
	assert_array(_failures).is_empty()


func test_a_url_with_a_path_and_trailing_slash_keeps_the_path() -> void:
	_client.url = _fake.url() + "/api/"
	_client.fetch()
	assert_bool(await _wait_for(func() -> bool: return _fake.requests.size() == 1)).is_true()
	assert_str(_fake.requests[0].path).is_equal("/api/servers")


func test_heartbeat_refreshes_the_listing() -> void:
	_client.heartbeat_seconds = 0.3
	_client.register(INFO)
	assert_bool(await _wait_for(func() -> bool: return _fake.requests_with("PUT").size() >= 2)).is_true()
	for put: Dictionary in _fake.requests_with("PUT"):
		assert_str(put.path).is_equal("/servers/s1")
		assert_dict(put.body).is_equal(INFO)
	assert_int(_fake.requests_with("POST").size()).is_equal(1)
	_client.unregister()
	await _wait(0.8)
	assert_int(_fake.requests_with("PUT").size()).is_less_equal(3)
	assert_int(_fake.requests_with("DELETE").size()).is_equal(1)
	var count := _fake.requests.size()
	await _wait(0.8)
	assert_int(_fake.requests.size()).is_equal(count)


func test_a_404_on_heartbeat_registers_again() -> void:
	_fake.put_status = 404
	_client.heartbeat_seconds = 0.3
	_client.register(INFO)
	assert_bool(await _wait_for(func() -> bool: return _registered.size() >= 2)).is_true()
	assert_array(_registered.slice(0, 2)).is_equal(["s1", "s2"])
	var methods: Array = _fake.requests.slice(0, 3).map(func(r: Dictionary) -> String: return r.method)
	assert_array(methods).is_equal(["POST", "PUT", "POST"])
	assert_array(_failures).is_empty()


func test_an_update_before_registration_is_sent_once_registered() -> void:
	_client.register(INFO)
	var fuller := INFO.duplicate()
	fuller.players = 3
	_client.update(fuller)
	assert_bool(await _wait_for(func() -> bool: return _fake.requests_with("PUT").size() == 1)).is_true()
	assert_dict(_fake.requests_with("PUT")[0].body).is_equal(fuller)


func test_an_unregister_before_the_answer_deletes_what_was_registered() -> void:
	_client.register(INFO)
	_client.unregister()
	assert_bool(await _wait_for(func() -> bool: return _fake.requests_with("DELETE").size() == 1)).is_true()
	assert_str(_fake.requests_with("DELETE")[0].path).is_equal("/servers/s1")
	assert_array(_registered).is_empty()


func test_fetch_emits_the_entries() -> void:
	var far := INFO.duplicate()
	far["ip"] = "203.0.113.5"
	_fake.servers = [far, "junk", 5, {"name": 7}]
	_client.fetch()
	assert_bool(await _wait_for(func() -> bool: return _received.size() == 1)).is_true()
	# As JSON gives them, numbers as floats.
	assert_array(_received[0]).is_equal(JSON.parse_string(JSON.stringify([far, {"name": 7}])))
	assert_str(_fake.requests[0].method).is_equal("GET")
	assert_str(_fake.requests[0].path).is_equal("/servers")
	assert_array(_failures).is_empty()


func test_a_fetch_keeps_at_most_max_servers() -> void:
	var many: Array = []
	for i: int in ServerRepositoryClient.MAX_SERVERS + 5:
		many.append({"port": i})
	_fake.servers = many
	_client.fetch()
	assert_bool(await _wait_for(func() -> bool: return _received.size() == 1)).is_true()
	assert_int(_received[0].size()).is_equal(ServerRepositoryClient.MAX_SERVERS)


## Registers and fetches with the fake in `mode`: each fails once and nothing else happens.
func _assert_fails_quietly(seconds: float = 3.0) -> void:
	var log := TestErrorLog.start()
	_client.register(INFO)
	_client.fetch()
	await _wait_for(func() -> bool: return _failures.size() >= 2, seconds)
	await _wait(0.3)
	log.stop()
	assert_int(_failures.size()).is_equal(2)
	assert_array(_registered).is_empty()
	assert_array(_received).is_empty()
	assert_array(Array(log.errors())).is_empty()


func test_a_500_fails_quietly() -> void:
	_fake.mode = FakeRepository.Mode.ERROR_500
	await _assert_fails_quietly()


func test_garbage_fails_quietly() -> void:
	_fake.mode = FakeRepository.Mode.GARBAGE
	await _assert_fails_quietly()


func test_a_huge_body_fails_quietly() -> void:
	_fake.mode = FakeRepository.Mode.HUGE
	await _assert_fails_quietly()


func test_a_huge_undeclared_body_fails_quietly() -> void:
	_fake.mode = FakeRepository.Mode.HUGE_UNDECLARED
	await _assert_fails_quietly()


func test_no_answer_fails_after_the_timeout() -> void:
	_fake.mode = FakeRepository.Mode.SILENT
	var started := Time.get_ticks_msec()
	await _assert_fails_quietly(ServerRepositoryClient.TIMEOUT_SECONDS + 2.0)
	assert_int(Time.get_ticks_msec() - started).is_greater_equal(int(ServerRepositoryClient.TIMEOUT_SECONDS * 1000.0) - 100)


func test_an_unsafe_id_fails_quietly() -> void:
	_fake.mode = FakeRepository.Mode.BAD_ID
	var log := TestErrorLog.start()
	_client.register(INFO)
	await _wait_for(func() -> bool: return not _failures.is_empty())
	await _wait(0.3)
	log.stop()
	assert_int(_failures.size()).is_equal(1)
	assert_array(_registered).is_empty()
	assert_array(Array(log.errors())).is_empty()
	_client.update(INFO)
	_client.unregister()
	await _wait(0.3)
	assert_int(_fake.requests.size()).is_equal(1)


func test_answers_of_the_wrong_shape_fail_quietly() -> void:
	for body: String in ["[]", "{\"servers\": 5}", "{\"id\": 5}", "{\"id\": \"\"}", "{\"id\": \"%s\"}" % "a".repeat(65),
			"null", " ", "[".repeat(5000)]:
		_fake.body_override = body
		_failures.clear()
		var log := TestErrorLog.start()
		_client.register(INFO)
		_client.fetch()
		await _wait_for(func() -> bool: return _failures.size() >= 2)
		await _wait(0.1)
		log.stop()
		assert_int(_failures.size()).override_failure_message("failures for %s" % body.left(20)).is_equal(2)
		assert_array(Array(log.errors())).is_empty()
	assert_array(_registered).is_empty()
	assert_array(_received).is_empty()


func test_a_closed_repository_fails_quietly() -> void:
	_fake.stop()
	var log := TestErrorLog.start()
	_client.fetch()
	await _wait_for(func() -> bool: return not _failures.is_empty())
	log.stop()
	assert_int(_failures.size()).is_equal(1)
	assert_array(Array(log.errors())).is_empty()


func test_freeing_with_requests_in_flight_logs_nothing() -> void:
	_fake.mode = FakeRepository.Mode.SILENT
	_client.register(INFO)
	_client.fetch()
	assert_bool(await _wait_for(func() -> bool: return _fake.requests.size() == 2)).is_true()
	var log := TestErrorLog.start()
	_client.free()
	await _wait(0.2)
	log.stop()
	assert_array(Array(log.errors())).is_empty()
	assert_array(_failures).is_empty()


func test_a_redirect_is_not_followed() -> void:
	_fake.mode = FakeRepository.Mode.REDIRECT
	var log := TestErrorLog.start()
	_client.fetch()
	await _wait_for(func() -> bool: return not _failures.is_empty())
	await _wait(0.5)
	log.stop()
	assert_int(_failures.size()).is_equal(1)
	assert_int(_fake.connections).is_equal(1)
	assert_int(_fake.requests.size()).is_equal(1)
	assert_array(_received).is_empty()
	assert_array(Array(log.errors())).is_empty()


## A PUT of an earlier listing that finishes late must not stop the current listing's waiting update.
func test_a_stale_put_does_not_hold_back_the_current_listing() -> void:
	_client.register(INFO)
	assert_bool(await _wait_for(func() -> bool: return _registered.size() == 1)).is_true()
	_fake.hold_puts = true
	_client.update(INFO)
	assert_bool(await _wait_for(func() -> bool: return _fake.requests_with("PUT").size() == 1)).is_true()
	_client.unregister()
	_client.register(INFO)
	var fuller := INFO.duplicate()
	fuller.players = 4
	_client.update(fuller)
	assert_bool(await _wait_for(func() -> bool: return _registered.size() == 2)).is_true()
	assert_bool(await _wait_for(func() -> bool: return _fake.requests_with("PUT").size() == 2)).is_true()
	var put: Dictionary = _fake.requests_with("PUT")[1]
	assert_str(put.path).is_equal("/servers/s2")
	assert_dict(put.body).is_equal(fuller)
