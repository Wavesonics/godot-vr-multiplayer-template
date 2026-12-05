class_name TestButtons
extends RefCounted

## Presses a local test player's controller buttons the way the XR simulator does: through a
## controller tracker registered with the XRServer. Trackers are global, so every rig in the process
## whose controller follows the same hand sees the press. Suites that press call clear() in after_test().

static var _trackers: Dictionary[StringName, XRControllerTracker] = {}


## Holds `action` (an OpenXR action name, "ax_button" say) down on hand `index` of `body`'s rig.
static func press(body: Player, index: int, action: String) -> void:
	_tracker_for(body, index).set_input(action, true)


static func release(body: Player, index: int, action: String) -> void:
	_tracker_for(body, index).set_input(action, false)


## Holds the thumbstick of hand `index` at `value` (+Y forward); Vector2.ZERO lets it go.
static func stick(body: Player, index: int, value: Vector2) -> void:
	_tracker_for(body, index).set_input("primary", value)


## press(), two physics frames (so the press reaches one full physics step), release().
static func tap(body: Player, index: int, action: String) -> void:
	press(body, index, action)
	await body.get_tree().physics_frame
	await body.get_tree().physics_frame
	release(body, index, action)


## Removes every tracker these helpers registered.
static func clear() -> void:
	for tracker: XRControllerTracker in _trackers.values():
		XRServer.remove_tracker(tracker)
	_trackers.clear()


## The hand's tracker, registered on first use with a pose where the controller already is, so the
## controller turns active without moving.
static func _tracker_for(body: Player, index: int) -> XRControllerTracker:
	var hand_name: StringName = &"left_hand" if index == 0 else &"right_hand"
	if _trackers.has(hand_name):
		return _trackers[hand_name]
	var tracker := XRControllerTracker.new()
	tracker.type = XRServer.TRACKER_CONTROLLER
	tracker.hand = XRPositionalTracker.TRACKER_HAND_LEFT if index == 0 else XRPositionalTracker.TRACKER_HAND_RIGHT
	tracker.name = hand_name
	XRServer.add_tracker(tracker)
	var controller := body.get_node("XROrigin3D/%sController" % ("Left" if index == 0 else "Right")) as XRController3D
	tracker.set_pose(&"default", controller.transform, Vector3.ZERO, Vector3.ZERO, XRPose.XR_TRACKING_CONFIDENCE_HIGH)
	_trackers[hand_name] = tracker
	return tracker
