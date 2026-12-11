extends GdUnitTestSuite

const ACTION_MAP_PATH := "res://openxr_action_map.tres"

## Full-featured controller profiles supported on Quest and PC VR (SteamVR, WMR, Steam Frame).
const FULL_CONTROLLER_PROFILES: Array[String] = [
	"/interaction_profiles/khr/generic_controller",
	"/interaction_profiles/oculus/touch_controller",
	"/interaction_profiles/bytedance/pico4_controller",
	"/interaction_profiles/valve/index_controller",
	"/interaction_profiles/valve/frame_controller_valve",
	"/interaction_profiles/htc/vive_controller",
	"/interaction_profiles/hp/mixed_reality_controller",
	"/interaction_profiles/microsoft/motion_controller",
]

const BOTH_HAND_ACTIONS: Array[String] = [
	"default_pose",
	"aim_pose",
	"grip_pose",
	"palm_pose",
	"primary",
	"grip_click",
	"trigger_click",
	"haptic",
]

const RIGHT_HAND_ACTIONS: Array[String] = [
	"ax_button",
	"by_button",
]

var _action_map: OpenXRActionMap = null


func before_test() -> void:
	_action_map = load(ACTION_MAP_PATH) as OpenXRActionMap
	assert_object(_action_map).is_not_null()


func _binding_paths(profile: OpenXRInteractionProfile, action_name: String) -> Array[String]:
	var result: Array[String] = []
	for binding: OpenXRIPBinding in profile.bindings:
		if binding.action != null and binding.action.resource_name == action_name:
			result.append(binding.binding_path)
	return result


func test_includes_quest_and_pc_vr_controller_profiles() -> void:
	var paths: Array[String] = []
	for profile: OpenXRInteractionProfile in _action_map.interaction_profiles:
		paths.append(profile.interaction_profile_path)
	for expected: String in FULL_CONTROLLER_PROFILES:
		assert_array(paths).override_failure_message("missing profile %s" % expected).contains([expected])
	assert_array(paths).contains([
		"/interaction_profiles/khr/simple_controller",
		"/interaction_profiles/ext/hand_interaction_ext",
	])


func test_every_full_controller_binds_gameplay_actions() -> void:
	for profile_path: String in FULL_CONTROLLER_PROFILES:
		var profile := _action_map.find_interaction_profile(profile_path)
		assert_object(profile).override_failure_message("missing %s" % profile_path).is_not_null()
		if profile == null:
			continue
		for action_name: String in BOTH_HAND_ACTIONS:
			var bound := _binding_paths(profile, action_name)
			var has_left := bound.any(func(p: String) -> bool: return p.begins_with("/user/hand/left/"))
			var has_right := bound.any(func(p: String) -> bool: return p.begins_with("/user/hand/right/"))
			assert_bool(has_left).override_failure_message("%s missing left %s" % [profile_path, action_name]).is_true()
			assert_bool(has_right).override_failure_message("%s missing right %s" % [profile_path, action_name]).is_true()
		for action_name: String in RIGHT_HAND_ACTIONS:
			var bound := _binding_paths(profile, action_name)
			var has_right := bound.any(func(p: String) -> bool: return p.begins_with("/user/hand/right/"))
			assert_bool(has_right).override_failure_message("%s missing right %s" % [profile_path, action_name]).is_true()


func test_simple_controller_fallback_binds_poses_select_and_haptics() -> void:
	var profile := _action_map.find_interaction_profile("/interaction_profiles/khr/simple_controller")
	assert_object(profile).is_not_null()
	if profile == null:
		return
	for action_name: String in ["default_pose", "aim_pose", "grip_pose", "palm_pose", "trigger_click", "select_button", "menu_button", "haptic"]:
		var bound := _binding_paths(profile, action_name)
		var has_left := bound.any(func(p: String) -> bool: return p.begins_with("/user/hand/left/"))
		var has_right := bound.any(func(p: String) -> bool: return p.begins_with("/user/hand/right/"))
		assert_bool(has_left).override_failure_message("simple_controller missing left %s" % action_name).is_true()
		assert_bool(has_right).override_failure_message("simple_controller missing right %s" % action_name).is_true()


func test_no_binding_is_empty_or_uses_deprecated_palm_path() -> void:
	for profile: OpenXRInteractionProfile in _action_map.interaction_profiles:
		for binding: OpenXRIPBinding in profile.bindings:
			assert_object(binding.action).override_failure_message("%s has null action" % profile.interaction_profile_path).is_not_null()
			assert_str(binding.binding_path).override_failure_message("%s has empty path" % profile.interaction_profile_path).is_not_empty()
			assert_bool(binding.binding_path.contains("/palm_ext/")) \
					.override_failure_message("%s uses deprecated palm_ext path %s" % [profile.interaction_profile_path, binding.binding_path]) \
					.is_false()
