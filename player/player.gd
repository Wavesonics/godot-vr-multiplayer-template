class_name Player
extends Node3D

const HEAD_HEIGHT := 1.6
const HAND_OFFSET := Vector3(0.2, 1.1, -0.3)
const TORSO_DROP := 0.45
## Half the Torso mesh's height. The torso never hangs lower than this above the floor under the head.
const TORSO_HALF_HEIGHT := 0.3
## Collision layer of the world and free items.
const WORLD_LAYER := 1
## Most free items stacked under the head that the floor ray looks through.
const FLOOR_RAY_ITEMS := 4
const NAME_TAG_RISE := 0.3
## Seconds after expect_jump() during which one head jump to the expected place is forgiven.
const EXPECTED_JUMP_WINDOW := 1.0
const DEATH_FADE_TIME := 0.3
const SPEAKING_TINT := Color(0.4, 1.0, 0.4)
## Nodes carrying a 2D panel for the right hand's pointer. The local rig's pointer is on only while
## one is in this body's session and the right hand is empty, so the trigger never both uses a held
## item and clicks a panel. See steer_pointer() for what it shows and where it may click.
const POINTER_PANELS := &"pointer_panels"
const FALL_REPORT := "FALL_REPORT "

## A headless run (a dedicated server, a load bot, a smoke instance) gives its own body no rig, so
## nothing but the session moves it. Tests set this so headless test runs keep the local rig and
## exercise the same paths a windowed run does.
static var keep_rig_headless: bool = false
## Prints FALL_REPORT and FallTracker.take_report() as JSON, with the peer and its health after, for
## each slow reading the server's fall trackers judge. Boot turns it on with the FrameReport.
static var fall_report: bool = false

var peer_id: int = 0
## Global transforms, written by the owning peer and replicated to everyone else. They match the
## level's own space only because the session, LevelRoot and Bodies all sit at the world origin. A received pose that is
## not finite is ignored, keeping the last finite one, and so is a head pose dropped by _accept_head().
## A received pose is kept as PoseRules.clean_pose() makes it, so no scale or shear sent by a peer
## reaches anything that copies a hand. On the server, every head pose it keeps also feeds the body's
## fall tracker.
var head_pose: Transform3D = Transform3D.IDENTITY:
	set(value):
		var from := head_pose.origin
		if _owns_poses():
			head_pose = value
		elif value.is_finite() and _accept_head(value.origin):
			head_pose = PoseRules.clean_pose(value)
		else:
			if _judges_falls():
				_fall.reset()
			return
		_track_fall(from, head_pose.origin)
var left_pose: Transform3D = Transform3D.IDENTITY:
	set(value):
		if _owns_poses():
			left_pose = value
		elif value.is_finite():
			left_pose = PoseRules.clean_pose(value)
var right_pose: Transform3D = Transform3D.IDENTITY:
	set(value):
		if _owns_poses():
			right_pose = value
		elif value.is_finite():
			right_pose = PoseRules.clean_pose(value)
## The session that spawned this body, used to look up its PlayerInfo. Null outside a session.
var session: GameSession = null

var _local: bool = false
var _camera: XRCamera3D = null
var _left_controller: XRController3D = null
var _right_controller: XRController3D = null
var _player_body: XRToolsPlayerBody = null
## Ticks in seconds of the last head jump held against reach, and until when one is forgiven.
var _jumped_at: float = -INF
var _jump_expected_until: float = -INF
var _expected_feet: Vector3 = Vector3.INF
## Server only. Reset whenever the head is moved rather than carried down, so a jump, a spawn or a
## respawn never reads as a fall.
var _fall: FallTracker = FallTracker.new(ProjectSettings.get_setting("physics/3d/default_gravity", 9.8))
var _shown_alive: bool = true
## Only on the local rig, which headless runs and remote bodies do not have.
var _death_fade: MeshInstance3D = null
var _fade_tween: Tween = null
var _pointer: XRToolsFunctionPointer = null
## The local rig's jump and crouch providers; null without a rig or when the config turns them off.
var _jump: PlayerJump = null
var _crouch: PlayerCrouch = null

@onready var _head: Node3D = $Avatar/Head
@onready var _left_hand: Node3D = $Avatar/LeftHand
@onready var _right_hand: Node3D = $Avatar/RightHand
@onready var _torso: Node3D = $Avatar/Torso
@onready var _name_tag: Label3D = $Avatar/NameTag
@onready var _avatar: Node3D = $Avatar
@onready var _hurtboxes: Array[Hurtbox] = [$Avatar/Head/Hurtbox, $Avatar/Torso/Hurtbox]


func _enter_tree() -> void:
	_local = is_local()
	# Freed before its children enter the tree, so a remote rig never registers a camera, trackers or
	# movement providers, and the desktop simulator never latches onto a camera that is about to go.
	var origin := get_node_or_null("XROrigin3D")
	if origin != null and (not _local or (DisplayServer.get_name() == "headless" and not keep_rig_headless)):
		remove_child(origin)
		origin.free()
	elif origin != null:
		_configure_movement(origin)


func _ready() -> void:
	var origin := get_node_or_null("XROrigin3D")
	if origin != null:
		_camera = origin.get_node("XRCamera3D")
		_left_controller = origin.get_node("LeftController")
		_right_controller = origin.get_node("RightController")
		_player_body = origin.get_node("PlayerBody")
		_death_fade = _camera.get_node("DeathFade")
		_pointer = _right_controller.get_node("FunctionPointer")
		_jump = _right_controller.get_node_or_null("MovementJump") as PlayerJump
		_crouch = _right_controller.get_node_or_null("MovementCrouch") as PlayerCrouch
		if _jump != null and session != null:
			var ground := XRToolsGroundPhysicsSettings.new()
			ground.jump_velocity = session.config.jump_velocity
			_player_body.physics = ground
		apply_turn_mode()
	_reset_poses()
	# Setting the reset head counts as a jump from the default pose; only received poses should.
	_jumped_at = -INF
	expect_jump(global_position)
	_head.visible = not _local
	_name_tag.visible = not _local
	_place_avatar(0.0)


func _physics_process(delta: float) -> void:
	if _camera != null:
		head_pose = _camera.global_transform
		left_pose = _left_controller.global_transform
		right_pose = _right_controller.global_transform
		steer_pointer(_pointer, wants_pointer())
	_place_avatar(delta)
	var alive := is_alive()
	if alive != _shown_alive:
		_show_alive(alive)
	var speaking := session != null and session.voice.is_speaking(peer_id)
	_name_tag.modulate = SPEAKING_TINT if speaking else Color.WHITE
	if _name_tag.text.is_empty():
		var player_info := info()
		if player_info != null:
			_name_tag.text = player_info.player_name


func is_local() -> bool:
	return is_inside_tree() and peer_id == multiplayer.get_unique_id()


func info() -> PlayerInfo:
	if session == null:
		return null
	return session.get_player(peer_id)


## Its PlayerInfo's alive, or true when it has none.
func is_alive() -> bool:
	var player_info := info()
	return player_info == null or player_info.alive


## 0 is the left hand, 1 the right.
func hand(index: int) -> Node3D:
	return _left_hand if index == 0 else _right_hand


func head() -> Node3D:
	return _head


func torso() -> Node3D:
	return _torso


## False on the server for PoseRules.JUMP_PENALTY seconds after the replicated head jumped; always
## true on the owning peer and on other clients.
func reach_trusted() -> bool:
	return _owns_poses() or Clock.now() - _jumped_at >= PoseRules.JUMP_PENALTY


## The next head jump within EXPECTED_JUMP_WINDOW seconds that lands near `to`, where the server
## expects the feet after a spawn or respawn, is not counted. Other jumps within the window are
## dropped; after it they are counted.
func expect_jump(to: Vector3) -> void:
	_jump_expected_until = Clock.now() + EXPECTED_JUMP_WINDOW
	_expected_feet = to
	_fall.reset()


## Sets the local rig's turning to snap or smooth, as the session's settings say.
func apply_turn_mode() -> void:
	var turn := get_node_or_null("XROrigin3D/RightController/MovementTurn") as XRToolsMovementTurn
	if turn == null or session == null:
		return
	turn.turn_mode = XRToolsMovementTurn.TurnMode.SNAP if session.settings.snap_turn \
			else XRToolsMovementTurn.TurnMode.SMOOTH


## Moves the player's feet to `to`, standing them up from a button crouch; a held jump button jumps
## again only after it is let go. Only the owning peer can move its body.
func teleport(to: Transform3D) -> void:
	if not is_multiplayer_authority():
		return
	if _player_body != null:
		_player_body.teleport(to)
		# XR Tools keeps the body's speed through a teleport; a player returned from a fall would land
		# still falling.
		_player_body.velocity = Vector3.ZERO
		if _crouch != null:
			_crouch.stand_up(_player_body)
		if _jump != null:
			_jump.wait_for_release()
	else:
		global_transform = to
		_reset_poses()


## Sent by the server to the owning peer when the player respawns.
@rpc("any_peer", "call_remote", "reliable")
func respawn_at(to: Transform3D) -> void:
	if multiplayer.get_remote_sender_id() == 1 and not multiplayer.is_server():
		teleport(to)


## Whether the local rig's pointer is on; false without a rig.
func pointer_enabled() -> bool:
	return _pointer != null and _pointer.enabled


## Whether this body's pointer may be on: a member of POINTER_PANELS is in its session and the local
## player holds nothing in the right hand. Needs no rig.
func wants_pointer() -> bool:
	if session == null or not is_inside_tree():
		return false
	for node: Node in get_tree().get_nodes_in_group(POINTER_PANELS):
		if GameSession.of(node) == session:
			return not _holds_in_right_hand()
	return false


## Run every physics frame. The pointer's ray stops at world geometry (layer 1) as well as at panels
## (layer 21), so it never clicks through a wall. It is on when `allowed`, except while its ray meets
## the back of a panel, which the addon would map onto the front mirrored. Its laser shows only while
## the ray meets the front of a panel.
static func steer_pointer(pointer: XRToolsFunctionPointer, allowed: bool) -> void:
	var ray := pointer.get_node("RayCast") as RayCast3D
	var panel: XRToolsViewport2DIn3D = null
	if ray.is_colliding():
		var collider := ray.get_collider() as Node
		if collider != null:
			panel = collider.get_parent() as XRToolsViewport2DIn3D
	var front := panel != null and (ray.global_position - panel.global_position).dot(panel.global_basis.z) > 0.0
	var enabled := allowed and (panel == null or front)
	if pointer.enabled != enabled:
		pointer.enabled = enabled
	var laser := XRToolsFunctionPointer.LaserShow.COLLIDE if enabled and front else XRToolsFunctionPointer.LaserShow.HIDE
	if pointer.show_laser != laser:
		pointer.show_laser = laser


func _holds_in_right_hand() -> bool:
	var level := session.get_level()
	if level == null:
		return false
	for item: Grabbable in Grabbable.all_in(level):
		if item.is_held_by_local() and item.holder_hand == 1:
			return true
	return false


func _owns_poses() -> bool:
	return is_inside_tree() and is_multiplayer_authority()


## On the server, records a head jump against reach, unless it is the expected one. While a jump is
## expected, any other jump is dropped instead: a level change respawns bodies under the same names,
## so poses the owner sent from its old body can still arrive for the new one. Clients judge no reach
## and accept every jump, so a late joiner sees a player where they stand, not at their first spawn.
func _accept_head(to: Vector3) -> bool:
	if is_inside_tree() and not multiplayer.is_server():
		return true
	if not PoseRules.is_jump(head_pose.origin, to):
		return true
	if Clock.now() <= _jump_expected_until:
		if not PoseRules.lands_near(to, _expected_feet):
			return false
		_jump_expected_until = -INF
		return true
	_jumped_at = Clock.now()
	return true


## Frees the jump and crouch providers the session's config turns off, before the rig's PlayerBody
## collects its movement providers, so no button reaches them and they cost nothing. A body outside a
## session keeps both.
func _configure_movement(origin: Node) -> void:
	if session == null:
		return
	var config := session.config
	var jump := origin.get_node_or_null("RightController/MovementJump")
	if jump != null and not config.jump_enabled:
		jump.get_parent().remove_child(jump)
		jump.free()
	var crouch := origin.get_node_or_null("RightController/MovementCrouch") as PlayerCrouch
	if crouch != null and not config.crouch_enabled:
		crouch.get_parent().remove_child(crouch)
		crouch.free()
	elif crouch != null:
		crouch.crouch_height = config.crouch_height


func _judges_falls() -> bool:
	return session != null and is_inside_tree() and multiplayer.is_server()


## On the server, hurts the player when the head lands from a fall. Runs for every pose the server
## keeps: about 20 a second from a remote owner, every physics frame for a player host's own body.
func _track_fall(from: Vector3, to: Vector3) -> void:
	if not _judges_falls():
		return
	if PoseRules.is_jump(from, to):
		_fall.reset()
	var landing := _fall.push(to.y, Clock.now())
	if landing > 0.0:
		session.lives.fall(peer_id, landing)
	if fall_report:
		var report := _fall.take_report()
		if not report.is_empty():
			var player_info := info()
			report["peer"] = peer_id
			report["health"] = player_info.health if player_info != null else -1
			print(FALL_REPORT + JSON.stringify(report))


func _show_alive(alive: bool) -> void:
	_shown_alive = alive
	_avatar.visible = alive
	for hurtbox: Hurtbox in _hurtboxes:
		hurtbox.set_active(alive)
	for provider: XRToolsMovementProvider in [_jump, _crouch]:
		if provider != null:
			provider.enabled = alive
	if _jump != null:
		_jump.wait_for_release()
	if _death_fade == null:
		return
	if _fade_tween != null:
		_fade_tween.kill()
	_death_fade.visible = true
	_fade_tween = create_tween()
	_fade_tween.tween_property(_death_fade, ^"transparency", 1.0 if alive else 0.0, DEATH_FADE_TIME)
	if alive:
		_fade_tween.tween_callback(_death_fade.hide)


func _reset_poses() -> void:
	var feet := global_transform
	head_pose = feet * Transform3D(Basis.IDENTITY, Vector3(0, HEAD_HEIGHT, 0))
	left_pose = feet * Transform3D(Basis.IDENTITY, HAND_OFFSET * Vector3(-1, 1, 1))
	right_pose = feet * Transform3D(Basis.IDENTITY, HAND_OFFSET)


## A delta of 0 places every part exactly; remote bodies otherwise ease toward the replicated poses.
## Remote hands stay within arm's reach of the head, since the server checks reach against them.
func _place_avatar(delta: float) -> void:
	var smooth := not _local and delta > 0.0
	_follow(_head, head_pose, delta, smooth)
	_follow(_left_hand, left_pose, delta, smooth)
	_follow(_right_hand, right_pose, delta, smooth)
	if not _local:
		for hand_node: Node3D in [_left_hand, _right_hand]:
			hand_node.global_position = PoseRules.clamp_hand(_head.global_position, hand_node.global_position)
	var head_transform := _head.global_transform
	var forward := -head_transform.basis.z
	if Vector2(forward.x, forward.z).length_squared() < 0.0001:
		# Looking straight up or down; the top of the head points forward or back instead.
		forward = head_transform.basis.y * signf(head_transform.basis.z.y)
	var yaw := atan2(-forward.x, -forward.z)
	var torso_at := head_transform.origin + Vector3.DOWN * TORSO_DROP
	torso_at.y = maxf(torso_at.y, _floor_below(head_transform.origin) + TORSO_HALF_HEIGHT)
	_torso.global_transform = Transform3D(Basis(Vector3.UP, yaw), torso_at)
	_name_tag.global_position = head_transform.origin + Vector3.UP * NAME_TAG_RISE


## The height of the world's floor under `head` if it is close enough to push the torso up, else -INF.
## Free items share the world's layer, so the ray passes through them (up to FLOOR_RAY_ITEMS of them).
## The ray runs outside the physics step too, which is safe only while physics/3d/run_on_separate_thread
## stays off.
func _floor_below(head: Vector3) -> float:
	if not is_inside_tree() or not head.is_finite():
		return -INF
	var reach := Vector3.DOWN * (TORSO_DROP + TORSO_HALF_HEIGHT)
	var query := PhysicsRayQueryParameters3D.create(head, head + reach, WORLD_LAYER)
	var items: Array[RID] = []
	for i: int in FLOOR_RAY_ITEMS + 1:
		query.exclude = items
		var hit := get_world_3d().direct_space_state.intersect_ray(query)
		if hit.is_empty():
			return -INF
		if not hit.collider is Grabbable:
			return (hit.position as Vector3).y
		items.append(hit.rid)
	return -INF


func _follow(node: Node3D, pose: Transform3D, delta: float, smooth: bool) -> void:
	node.global_transform = PoseInterpolator.step(node.global_transform, pose, delta) if smooth else pose
