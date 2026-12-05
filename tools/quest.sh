#!/usr/bin/env bash
# Builds the Quest APK and puts it on a headset connected over USB (developer mode, USB debugging).
# Usage: GODOT_BIN=/path/to/godot tools/quest.sh <build|install|run|log|all>
#   build    export a debug APK with the "Quest" preset to build/quest/template.apk
#   install  adb install -r the APK
#   run      start the app on the headset
#   log      follow the app's Godot log lines (Ctrl+C to stop)
#   all      the four in order
# With more than one device connected, set ANDROID_SERIAL to the one to use (adb reads it too).
set -u

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
APK="$ROOT/build/quest/template.apk"
PRESET="Quest"
ACTIVITY="com.godot.game.GodotAppLauncher"

# Set while a build runs: see restore_project.
SAVED_PROJECT=""
EXPORTED_PROJECT=""
GODOT_PID=""
# Set just before Godot starts: until then project.godot is untouched and the saved copy may be partial.
EXPORT_STARTED=""

fail() {
	echo "quest.sh: $*" >&2
	exit 1
}

package_name() {
	local name
	name="$(grep -m1 '^package/unique_name=' "$ROOT/export_presets.cfg" | sed 's/^[^=]*="\(.*\)"$/\1/')"
	[ -n "$name" ] || fail "no package/unique_name in export_presets.cfg."
	echo "$name"
}

need_godot() {
	[ -n "${GODOT_BIN:-}" ] || fail "GODOT_BIN is not set. Export it as the path to the Godot 4.7 binary."
	[ -x "$GODOT_BIN" ] || fail "GODOT_BIN ($GODOT_BIN) is not an executable file."
}

need_device() {
	command -v adb >/dev/null || fail "adb is not on the PATH (it is in the Android SDK's platform-tools)."
	# One "<serial><tab><state>" line per device; a state can have spaces ("no permissions (...)").
	local lines
	lines="$(adb devices 2>/dev/null | tail -n +2 | grep -v '^[[:space:]]*$')"
	if [ -n "${ANDROID_SERIAL:-}" ]; then
		lines="$(awk -F'\t' -v s="$ANDROID_SERIAL" '$1 == s' <<<"$lines")"
		[ -n "$lines" ] || fail "ANDROID_SERIAL is $ANDROID_SERIAL, but 'adb devices' does not list it."
	elif [ "$(grep -c . <<<"$lines")" -gt 1 ]; then
		fail "more than one device is connected. Set ANDROID_SERIAL to one of: $(cut -f1 <<<"$lines" | tr '\n' ' ')"
	fi
	local state
	state="$(cut -f2 <<<"$lines")"
	case "$state" in
		device) return ;;
		"")
			fail "no headset listed by 'adb devices'. Connect a Quest by USB with developer mode and USB debugging on." ;;
		unauthorized)
			fail "the headset has not allowed USB debugging. Developer mode must be on (Meta Horizon phone app); put the headset on: the prompt appears inside it while it is worn. Accept it, then try again." ;;
		offline)
			fail "the headset is listed as offline. Unplug and replug it, or wake it and run 'adb kill-server', then try again." ;;
		"no permissions"*)
			fail "adb has no permission to open the USB device. On Linux, add a udev rule for the headset (vendor id 2833) or run 'adb kill-server', then unplug and replug it." ;;
		*)
			fail "the headset is in state '$state', not 'device'." ;;
	esac
}

# The export runs the editor, which rewrites project.godot (dropping its comments and default-valued
# lines); this puts the saved copy back. If the file changed after the export finished, someone else
# changed it: it is left alone and the saved copy kept.
restore_project() {
	if [ -n "$GODOT_PID" ] && kill -0 "$GODOT_PID" 2>/dev/null; then
		kill "$GODOT_PID" 2>/dev/null
		wait "$GODOT_PID" 2>/dev/null
	fi
	GODOT_PID=""
	[ -n "$SAVED_PROJECT" ] || return 0
	local project="$ROOT/project.godot"
	if [ -z "$EXPORT_STARTED" ]; then
		rm -f "$SAVED_PROJECT"
	elif [ -n "$EXPORTED_PROJECT" ] && ! cmp -s "$project" "$EXPORTED_PROJECT" && ! cmp -s "$project" "$SAVED_PROJECT"; then
		echo "quest.sh: project.godot changed after the export; left as it is. The copy from before the build is $SAVED_PROJECT" >&2
	else
		cp "$SAVED_PROJECT" "$project"
		rm -f "$SAVED_PROJECT"
	fi
	rm -f "$EXPORTED_PROJECT"
	SAVED_PROJECT=""
	EXPORTED_PROJECT=""
	EXPORT_STARTED=""
}

build() {
	need_godot
	mkdir -p "$(dirname "$APK")"
	rm -f "$APK"
	local args=(--headless --path "$ROOT")
	if [ ! -d "$ROOT/android/build" ]; then
		args+=(--install-android-build-template)
	fi
	# Godot's Android exporter polls adb, and has aborted on exit when no adb server was running.
	if command -v adb >/dev/null; then
		adb start-server >/dev/null 2>&1
	fi
	trap restore_project EXIT
	trap 'exit 130' INT
	trap 'exit 143' TERM HUP
	SAVED_PROJECT="$(mktemp -t project.godot.XXXXXX)"
	cp "$ROOT/project.godot" "$SAVED_PROJECT" || fail "could not save project.godot before the export."
	EXPORT_STARTED=1
	"$GODOT_BIN" "${args[@]}" --export-debug "$PRESET" "$APK" &
	GODOT_PID=$!
	wait "$GODOT_PID"
	local status=$?
	GODOT_PID=""
	EXPORTED_PROJECT="$(mktemp -t project.godot.exported.XXXXXX)"
	cp "$ROOT/project.godot" "$EXPORTED_PROJECT"
	restore_project
	[ "$status" -eq 0 ] || fail "the export failed (Godot exited with $status). Its output is above."
	[ -s "$APK" ] || fail "the export finished but wrote no APK at $APK."
	echo "Built $APK ($(du -h "$APK" | cut -f1))."
}

install() {
	need_device
	[ -s "$APK" ] || fail "no APK at $APK. Run 'tools/quest.sh build' first."
	adb install -r "$APK" || fail "adb install failed."
}

run() {
	need_device
	local pkg
	pkg="$(package_name)"
	adb shell am start -S -n "$pkg/$ACTIVITY" || fail "could not start $pkg."
}

log() {
	need_device
	local pkg pid=""
	pkg="$(package_name)"
	local deadline=$((SECONDS + 15))
	while [ -z "$pid" ] && [ "$SECONDS" -lt "$deadline" ]; do
		pid="$(adb shell pidof -s "$pkg" | tr -d '\r')"
		[ -n "$pid" ] || sleep 0.5
	done
	[ -n "$pid" ] || fail "$pkg is not running. Start it with 'tools/quest.sh run'."
	echo "Following $pkg (pid $pid). DEVICE_REPORT lines come 5 s and 20 s after start. Ctrl+C to stop."
	adb logcat --pid="$pid" -s godot
}

main() {
	case "${1:-}" in
		build) build ;;
		install) install ;;
		run) run ;;
		log) log ;;
		all)
			need_godot
			need_device
			build
			install
			run
			log
			;;
		*)
			echo "Usage: GODOT_BIN=/path/to/godot tools/quest.sh <build|install|run|log|all>" >&2
			exit 2
			;;
	esac
}

# Sourced by test/tools/quest_sh_test.sh, which calls the functions itself.
if [ "${BASH_SOURCE[0]}" = "$0" ]; then
	main "$@"
fi
