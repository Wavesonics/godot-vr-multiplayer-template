extends SessionHarness

## A modified client can send a hand pose with any basis. The server and other clients keep only its
## rotation, so nothing that copies the hand, a held item say, is scaled, sheared or mirrored.

var _ada: Node = null
var _bob: Node = null
var _bob_id: int = 0


func _begin(port: int) -> void:
	var clients := await _start(port, ["Ada", "Bob"] as Array[String])
	_ada = clients[0]
	_bob = clients[1]
	_bob_id = _id(_bob)


func _assert_rotation(basis: Basis) -> void:
	assert_float(basis.determinant()).is_equal_approx(1.0, 0.01)
	assert_vector(basis.get_scale()).is_equal_approx(Vector3.ONE, Vector3.ONE * 0.01)
	assert_bool(basis.is_equal_approx(basis.orthonormalized())).is_true()


func test_a_bad_hand_basis_is_cleaned_where_it_is_received() -> void:
	await _begin(TestPorts.at(32860))
	var server := _server()
	await _put_hand_at(_bob, 1, _item(server).global_position + Vector3(0, 0.3, 0))
	_item(_bob).request_grab(1)
	await _poll(func() -> bool: return server.grabs.holder_of(_item(server).item_id()) == _bob_id)
	assert_int(server.grabs.holder_of(_item(server).item_id())).is_equal(_bob_id)
	var own: Player = _own_body(_bob)
	var at: Vector3 = own.right_pose.origin
	# Bob stands for a modified client: his body stops driving its rig and its own avatar, whose hand
	# his copy of the held item follows, and sends each crafted pose as it is. A flat basis on his own
	# nodes would log engine errors of its own, which are not the receivers' doing.
	own.set_physics_process(false)
	var bases: Array[Basis] = [
		Basis.IDENTITY.scaled(Vector3.ONE * 50.0),
		Basis(Vector3(1, 0, 0), Vector3(0.8, 1, 0), Vector3(0, 0, 1)),
		Basis(Vector3.ZERO, Vector3.ZERO, Vector3.ZERO),
		Basis(Vector3(-1, 0, 0), Vector3.UP, Vector3.BACK),
		Basis(Vector3(700, 0, 0), Vector3(0, 700, 0), Vector3(1, 1, 0.0105)),
		Basis(Vector3(2e19, 0, 0), Vector3.UP, Vector3.BACK),
	]
	var log := TestErrorLog.start()
	for basis: Basis in bases:
		own.right_pose = Transform3D(basis, at)
		for session: Node in [server, _ada]:
			var body: Player = session.get_body(_bob_id)
			await _poll(func() -> bool: return body.hand(1).global_position.distance_to(at) < 0.01)
			await _settle()
			assert_vector(body.right_pose.origin).is_equal_approx(at, Vector3.ONE * 0.001)
			assert_float(body.hand(1).global_position.distance_to(at)).is_less(0.01)
			_assert_rotation(body.right_pose.basis)
			_assert_rotation(body.hand(1).global_transform.basis)
		_assert_rotation(_item(server).global_transform.basis)
	assert_int(server.grabs.holder_of(_item(server).item_id())).is_equal(_bob_id)
	log.stop()
	assert_array(log.errors()).is_empty()
