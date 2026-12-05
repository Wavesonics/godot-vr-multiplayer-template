class_name TestHands
extends RefCounted

## Moves a local test player's head and hands and finds its hand grabbers. Test runs keep the local
## rig (Player.keep_rig_headless), whose camera and controllers drive the poses; the fallbacks serve a
## body without one.

const HAND_GRABBER_SCENE := preload("res://interaction/hand_grabber.tscn")
const HAND_TOUCHER_SCENE := preload("res://interaction/hand_toucher.tscn")
## Where the head goes relative to a hand placed with place(), well within arm's reach.
const HEAD_ABOVE_HAND := Vector3(0, 0.4, 0)
## Seconds to wait after place() before a grab: the head may have jumped, and the server's view of
## the avatar needs time to catch up.
const LEAD := PoseRules.JUMP_PENALTY + 0.3


## Puts hand `index` at `at` and, unless `move_head` is false, the head HEAD_ABOVE_HAND above it.
static func place(body: Player, index: int, at: Vector3, move_head: bool = true) -> void:
	var controller := body.get_node_or_null("XROrigin3D/%sController" % ("Left" if index == 0 else "Right")) as Node3D
	if controller != null:
		controller.global_position = at
	elif index == 0:
		body.left_pose = Transform3D(Basis.IDENTITY, at)
	else:
		body.right_pose = Transform3D(Basis.IDENTITY, at)
	if move_head:
		place_head(body, at + HEAD_ABOVE_HAND)


static func place_head(body: Player, at: Vector3) -> void:
	var camera := body.get_node_or_null("XROrigin3D/XRCamera3D") as Node3D
	if camera != null:
		camera.global_position = at
	else:
		body.head_pose = Transform3D(Basis.IDENTITY, at)


## The rig's grabber for hand `index`, or for a body without a rig one added to the avatar hand, which
## follows the hand pose on the local body.
static func grabber(body: Player, index: int) -> HandGrabber:
	var side := "Left" if index == 0 else "Right"
	var on_rig := body.get_node_or_null("XROrigin3D/%sController/HandGrabber" % side) as HandGrabber
	if on_rig != null:
		return on_rig
	var existing := body.hand(index).get_node_or_null("TestController/HandGrabber") as HandGrabber
	if existing != null:
		return existing
	var added: HandGrabber = HAND_GRABBER_SCENE.instantiate()
	added.hand_index = index
	_test_controller(body, index).add_child(added)
	return added


## The rig's toucher for hand `index`, or for a body without a rig one added to the avatar hand.
static func toucher(body: Player, index: int) -> HandToucher:
	var side := "Left" if index == 0 else "Right"
	var on_rig := body.get_node_or_null("XROrigin3D/%sController/HandToucher" % side) as HandToucher
	if on_rig != null:
		return on_rig
	var existing := body.hand(index).get_node_or_null("TestController/HandToucher") as HandToucher
	if existing != null:
		return existing
	var added: HandToucher = HAND_TOUCHER_SCENE.instantiate()
	added.hand_index = index
	_test_controller(body, index).add_child(added)
	return added


static func _test_controller(body: Player, index: int) -> XRController3D:
	var hand := body.hand(index)
	var controller := hand.get_node_or_null("TestController") as XRController3D
	if controller == null:
		controller = XRController3D.new()
		controller.name = "TestController"
		hand.add_child(controller)
	return controller


## Puts hand `index` at `at`, its forward (-Z) axis pointing at `target`.
static func aim(body: Player, index: int, at: Vector3, target: Vector3) -> void:
	var pose := Transform3D(Basis.looking_at(target - at), at)
	var controller := body.get_node_or_null("XROrigin3D/%sController" % ("Left" if index == 0 else "Right")) as Node3D
	if controller != null:
		controller.global_transform = pose
	elif index == 0:
		body.left_pose = pose
	else:
		body.right_pose = pose
