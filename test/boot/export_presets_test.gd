extends GdUnitTestSuite

const PRESETS := "res://export_presets.cfg"
const QUEST_PERMISSIONS: Array[String] = [
	"permissions/record_audio",
	"permissions/internet",
	"permissions/access_network_state",
	"permissions/access_wifi_state",
	"permissions/change_wifi_multicast_state",
]
const OTHER_ARCHITECTURES: Array[String] = ["architectures/armeabi-v7a", "architectures/x86", "architectures/x86_64"]

var _file: ConfigFile = null


func before_test() -> void:
	_file = ConfigFile.new()
	assert_int(_file.load(PRESETS)).is_equal(OK)


## The section of the preset called `preset_name`, such as "preset.0", or "" when there is none.
func _section(preset_name: String) -> String:
	for section: String in _file.get_sections():
		if not section.ends_with(".options") and _file.get_value(section, "name", "") == preset_name:
			return section
	return ""


func _option(preset_name: String, key: String) -> Variant:
	return _file.get_value(_section(preset_name) + ".options", key, null)


func test_four_presets() -> void:
	var names: Array[String] = []
	for section: String in _file.get_sections():
		if not section.ends_with(".options"):
			names.append(_file.get_value(section, "name", ""))
	assert_array(names).contains_exactly_in_any_order(["Quest", "Linux server", "Linux", "Windows"])


func test_quest_is_an_arm64_openxr_build_for_meta() -> void:
	var section := _section("Quest")
	assert_str(_file.get_value(section, "platform", "")).is_equal("Android")
	assert_str(_file.get_value(section, "export_path", "")).is_equal("build/quest/template.apk")
	assert_bool(_option("Quest", "architectures/arm64-v8a")).is_true()
	for key: String in OTHER_ARCHITECTURES:
		assert_bool(_option("Quest", key)).override_failure_message(key).is_false()
	assert_int(_option("Quest", "xr_features/xr_mode")).is_equal(1)
	assert_bool(_option("Quest", "xr_features/enable_meta_plugin")).is_true()
	assert_bool(_option("Quest", "gradle_build/use_gradle_build")).is_true()
	assert_str(_option("Quest", "package/unique_name")).is_equal("com.example.vrmultiplayertemplate")


func test_quest_asks_for_voice_and_lan_permissions() -> void:
	for key: String in QUEST_PERMISSIONS:
		assert_bool(_option("Quest", key)).override_failure_message(key).is_true()


func test_server_preset_is_a_dedicated_server_export() -> void:
	var section := _section("Linux server")
	assert_str(_file.get_value(section, "platform", "")).is_equal("Linux")
	assert_bool(_file.get_value(section, "dedicated_server", false)).is_true()
	assert_str(_file.get_value(section, "custom_features", "")).contains("dedicated_server")
	assert_str(_file.get_value(section, "export_path", "")).is_equal("build/server/template_server.x86_64")
	assert_str(_option("Linux server", "binary_format/architecture")).is_equal("x86_64")


func test_linux_preset_is_a_desktop_build() -> void:
	var section := _section("Linux")
	assert_str(_file.get_value(section, "platform", "")).is_equal("Linux")
	assert_bool(_file.get_value(section, "dedicated_server", true)).is_false()
	assert_str(_file.get_value(section, "export_path", "")).is_equal("build/linux/template.x86_64")


func test_windows_preset_is_a_desktop_build() -> void:
	var section := _section("Windows")
	assert_str(_file.get_value(section, "platform", "")).is_equal("Windows Desktop")
	assert_bool(_file.get_value(section, "dedicated_server", true)).is_false()
	assert_str(_file.get_value(section, "export_path", "")).is_equal("build/windows/template.exe")
	assert_str(_option("Windows", "binary_format/architecture")).is_equal("x86_64")


## Desktop GPUs use 4x MSAA without fixed foveation; Android keeps foveation high and MSAA off.
func test_desktop_and_android_rendering_settings() -> void:
	var project := ConfigFile.new()
	assert_int(project.load("res://project.godot")).is_equal(OK)
	assert_int(project.get_value("rendering", "anti_aliasing/quality/msaa_3d", 0)).is_equal(2)
	assert_int(project.get_value("rendering", "anti_aliasing/quality/msaa_3d.android", -1)).is_equal(0)
	assert_str(project.get_value("rendering", "renderer/rendering_method.mobile", "")).is_equal("mobile")
	assert_int(project.get_value("xr", "openxr/foveation_level", 0)).is_equal(0)
	assert_int(project.get_value("xr", "openxr/foveation_level.android", 0)).is_equal(3)


## Release keys and every password live in .godot/export_credentials.cfg, never in the shared file.
func test_no_release_key_or_machine_path() -> void:
	for section: String in _file.get_sections():
		for key: String in _file.get_section_keys(section):
			var value: Variant = _file.get_value(section, key)
			if key.contains("keystore/release"):
				assert_str(str(value)).override_failure_message("%s %s" % [section, key]).is_empty()
			if value is String:
				var text := value as String
				assert_bool(text.begins_with("/") or text.contains(":\\") or text.contains("/home/")) \
						.override_failure_message("%s %s is a machine path" % [section, key]).is_false()
