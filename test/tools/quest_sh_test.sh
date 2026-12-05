#!/usr/bin/env bash
# Checks tools/quest.sh without Godot, adb or a headset: a fake Godot that rewrites project.godot, and a
# fake adb on the PATH. Works on a copy of the project files in a temporary folder, never the real tree.
# Usage: test/tools/quest_sh_test.sh   (exits non-zero and prints FAIL lines when a check fails)
set -u

SRC="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
WORK="$(mktemp -d -t quest_sh_test.XXXXXX)"
trap 'rm -rf "$WORK"' EXIT
FAILED=0

check() {
	if [ "$2" = "$3" ]; then
		echo "PASS  $1"
	else
		echo "FAIL  $1: expected '$3', got '$2'"
		FAILED=1
	fi
}

# A project copy with what quest.sh reads, and fakes in bin/.
mkdir -p "$WORK/project/tools" "$WORK/bin" "$WORK/tmp"
cp "$SRC/tools/quest.sh" "$WORK/project/tools/"
cp "$SRC/export_presets.cfg" "$SRC/project.godot" "$WORK/project/"
cp "$SRC/project.godot" "$WORK/original.godot"

# Fake Godot: rewrites project.godot as the editor does, writes the APK on success, then waits
# FAKE_SLEEP seconds and exits FAKE_EXIT.
cat >"$WORK/bin/godot" <<'EOF'
#!/usr/bin/env bash
project=""
while [ $# -gt 0 ]; do
	case "$1" in
		--path) project="$2"; shift ;;
		--export-debug) apk="$3" ;;
	esac
	shift
done
grep -v '^;' "$project/project.godot" >"$project/project.godot.tmp"
mv "$project/project.godot.tmp" "$project/project.godot"
echo "$$" >"$project/godot.pid"
sleep "${FAKE_SLEEP:-0}"
if [ "${FAKE_EXIT:-0}" -eq 0 ]; then
	mkdir -p "$(dirname "$apk")"
	echo apk >"$apk"
fi
exit "${FAKE_EXIT:-0}"
EOF
# Fake adb: `adb devices` prints FAKE_DEVICES after the header; everything else succeeds silently.
cat >"$WORK/bin/adb" <<'EOF'
#!/usr/bin/env bash
if [ "${1:-}" = "devices" ]; then
	echo "List of devices attached"
	printf '%b' "${FAKE_DEVICES:-}"
fi
exit 0
EOF
chmod +x "$WORK/bin/godot" "$WORK/bin/adb"
export PATH="$WORK/bin:$PATH"
export GODOT_BIN="$WORK/bin/godot"
export TMPDIR="$WORK/tmp"
QUEST="$WORK/project/tools/quest.sh"
PROJECT="$WORK/project/project.godot"

same_project() {
	cmp -s "$PROJECT" "$WORK/original.godot" && echo same || echo changed
}

leftovers() {
	find "$WORK/tmp" -type f | wc -l | tr -d ' '
}

# Normal exit.
FAKE_EXIT=0 "$QUEST" build >/dev/null 2>&1
check "build succeeds" "$?" "0"
check "project.godot restored after a build" "$(same_project)" "same"
check "no temporary copy left after a build" "$(leftovers)" "0"

# Godot fails.
FAKE_EXIT=3 "$QUEST" build >/dev/null 2>"$WORK/err"
check "a failed export fails the build" "$?" "1"
check "the failure names Godot's exit code" "$(grep -c 'Godot exited with 3' "$WORK/err")" "1"
check "project.godot restored after a failed export" "$(same_project)" "same"
check "no temporary copy left after a failed export" "$(leftovers)" "0"

# Saving project.godot fails (a full disk, say): Godot never runs and project.godot is left alone.
cat >"$WORK/bin/cp" <<'EOF'
#!/usr/bin/env bash
case "${2:-}" in
	*/project.godot.??????) [ -n "${FAKE_CP_FAIL:-}" ] && exit 1 ;;
esac
exec /bin/cp "$@"
EOF
chmod +x "$WORK/bin/cp"
rm -f "$WORK/project/godot.pid"
FAKE_CP_FAIL=1 "$QUEST" build >/dev/null 2>"$WORK/err"
check "a failed save fails the build" "$?" "1"
check "the failure says project.godot could not be saved" "$(grep -c 'could not save project.godot' "$WORK/err")" "1"
check "Godot does not run when the save fails" "$([ -e "$WORK/project/godot.pid" ] && echo ran || echo not)" "not"
check "project.godot untouched when the save fails" "$(same_project)" "same"
check "no temporary copy left when the save fails" "$(leftovers)" "0"

# Interrupted while Godot runs. Job control, or a background job would start with SIGINT ignored.
set -m
for sig in INT TERM; do
	rm -f "$WORK/project/godot.pid"
	FAKE_SLEEP=30 "$QUEST" build >/dev/null 2>&1 &
	pid=$!
	for _ in $(seq 50); do
		[ -s "$WORK/project/godot.pid" ] && break
		sleep 0.1
	done
	check "the fake Godot rewrote project.godot before $sig" "$(same_project)" "changed"
	kill -"$sig" "$pid"
	wait "$pid"
	check "$sig stops the build" "$?" "$([ "$sig" = INT ] && echo 130 || echo 143)"
	check "project.godot restored after $sig" "$(same_project)" "same"
	check "no temporary copy left after $sig" "$(leftovers)" "0"
	godot_pid="$(cat "$WORK/project/godot.pid")"
	kill -0 "$godot_pid" 2>/dev/null
	check "Godot stopped after $sig" "$?" "1"
done
set +m

# Someone else changes project.godot after the export: it is kept, and so is the saved copy. Each
# subshell exits with its FAILED, which the parent cannot see.
(
	# shellcheck source=/dev/null
	source "$QUEST"
	SAVED_PROJECT="$(mktemp)"
	cp "$WORK/original.godot" "$SAVED_PROJECT"
	EXPORTED_PROJECT="$(mktemp)"
	echo "as the export left it" >"$EXPORTED_PROJECT"
	echo "edited by someone else" >"$PROJECT"
	saved="$SAVED_PROJECT"
	EXPORT_STARTED=1
	restore_project 2>"$WORK/err"
	check "a later edit is kept" "$(cat "$PROJECT")" "edited by someone else"
	check "the warning names the saved copy" "$(grep -c "$saved" "$WORK/err")" "1"
	check "the saved copy is kept" "$(cmp -s "$saved" "$WORK/original.godot" && echo kept)" "kept"
	exit "$FAILED"
) || FAILED=1
cp "$WORK/original.godot" "$PROJECT"
rm -f "$WORK/tmp/"*

# Interrupted before Godot started, with the saved copy empty or cut short by the signal:
# project.godot is left alone and the copy removed.
for partial in "" "[application]"; do
	(
		# shellcheck source=/dev/null
		source "$QUEST"
		SAVED_PROJECT="$(mktemp)"
		printf '%s' "$partial" >"$SAVED_PROJECT"
		restore_project
		check "a saved copy of ${#partial} bytes made before the export is not restored" "$(same_project)" "same"
		check "a saved copy of ${#partial} bytes made before the export is removed" "$(leftovers)" "0"
		exit "$FAILED"
	) || FAILED=1
done
cp "$WORK/original.godot" "$PROJECT"
rm -f "$WORK/tmp/"*

# Device states.
device_says() {
	FAKE_DEVICES="$1" ANDROID_SERIAL="${2:-}" bash -c "source '$QUEST'; [ -z \"\$ANDROID_SERIAL\" ] && unset ANDROID_SERIAL; need_device" 2>&1
	echo "exit=$?"
}
check "one device passes" "$(device_says 'ABC\tdevice\n')" "exit=0"
check "no device" "$(device_says '' | grep -c 'no headset listed')" "1"
check "unauthorized" "$(device_says 'ABC\tunauthorized\n' | grep -c 'prompt appears inside it')" "1"
check "offline" "$(device_says 'ABC\toffline\n' | grep -c 'offline')" "1"
check "no permissions" "$(device_says 'ABC\tno permissions (user in plugdev group; are your udev rules wrong?)\n' | grep -c 'udev rule')" "1"
check "two devices ask for ANDROID_SERIAL" "$(device_says 'ABC\tdevice\nDEF\tdevice\n' | grep -c 'ANDROID_SERIAL to one of: ABC DEF')" "1"
check "ANDROID_SERIAL picks one" "$(device_says 'ABC\tunauthorized\nDEF\tdevice\n' DEF)" "exit=0"
check "ANDROID_SERIAL not listed" "$(device_says 'ABC\tdevice\n' XYZ | grep -c 'does not list it')" "1"
check "a failing state exits 1" "$(device_says 'ABC\toffline\n' | tail -1)" "exit=1"

[ "$FAILED" -eq 0 ] && echo "All checks passed."
exit "$FAILED"
