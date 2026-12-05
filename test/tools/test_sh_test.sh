#!/usr/bin/env bash
# Checks tools/test.sh without Godot: its grouping, port offsets and report parsing as functions, then
# whole runs against a fake Godot in a temporary project (exit codes, the combined summary, the case
# count check, the lock, and that INT and TERM leave no process behind).
# Usage: test/tools/test_sh_test.sh   (exits non-zero and prints FAIL lines when a check fails)
set -u

SRC="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd -P)"
WORK="$(mktemp -d -t test_sh_test.XXXXXX)"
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

# shellcheck source=/dev/null
source "$SRC/tools/test.sh"

# Units: every _test.gd file at any depth, sorted; nothing else.
mkdir -p "$WORK/units/test/a/deep" "$WORK/units/test/b" "$WORK/units/test/scripts_only"
touch "$WORK/units/test/a/deep/x_test.gd" "$WORK/units/test/a/plain_test.gd" "$WORK/units/test/b/y_test.gd" \
	"$WORK/units/test/top_test.gd" "$WORK/units/test/harness.gd" "$WORK/units/test/scripts_only/run.sh"
check "units" "$(discover_units "$WORK/units" test | tr '\n' ';')" \
	"test/a/deep/x_test.gd;test/a/plain_test.gd;test/b/y_test.gd;test/top_test.gd;"

# Weights: listed times as given, unlisted files the mean of the listed ones with a note.
printf '%s\n' "# comment" "test/a_test.gd 100 5" "test/b_test.gd 50.5 3" >"$WORK/times.txt"
check "weights" "$(printf '%s\n' test/a_test.gd test/b_test.gd test/c_test.gd | unit_weights "$WORK/times.txt" 2>/dev/null | tr '\n' ';')" \
	"test/a_test.gd 100;test/b_test.gd 50.5;test/c_test.gd 75.25;"
check "an unlisted file is noted" "$(echo test/c_test.gd | unit_weights "$WORK/times.txt" 2>&1 >/dev/null | grep -c test/c_test.gd)" "1"

# Grouping: longest first, each to the lightest group; no empty groups.
weights=$'n 300\ni 150\np 100\nl 120\nb 20\nv 40.5'
check "four groups" "$(plan_groups 4 <<<"$weights" | tr '\n' ';')" "1 300 n;2 150 i;3 140 l b;4 140 p v;"
check "two groups" "$(plan_groups 2 <<<"$weights" | tr '\n' ';')" "1 360 n v b;2 370 i l p;"
check "one group holds everything" "$(plan_groups 1 <<<"$weights" | cut -d' ' -f1-2)" "1 730"
check "more jobs than units leaves no empty group" "$(plan_groups 8 <<<"$weights" | wc -l)" "6"

# Port offsets: the default first, ranges never overlap, listening ports and the ephemeral range are
# avoided, and too many groups fail.
check "offsets on an idle machine" "$(pick_offsets 4 32100 35400 32768)" "-20000 -16600 -13200 -9800"
check "a listening port is skipped past" "$(pick_offsets 3 32100 35400 32768 13000 21119)" "-19000 -15600 -10900"
check "then below the default" "$(pick_offsets 7 32100 35400 32768)" "-20000 -16600 -13200 -9800 -6400 -3000 -23400"
check "a lower ephemeral range leaves fewer above" "$(pick_offsets 3 32100 35400 20000)" "-20000 -16600 -23400"
check "too many ranges fail" "$(pick_offsets 12 32100 35400 32768 >/dev/null; echo $?)" "1"
offsets_ok="$(pick_offsets 8 32100 35400 32768 11434 | awk '{
	for (i = 1; i <= NF; i++) { lo = 32100 + $i; hi = 35400 + $i
		if (lo < 1024 || hi >= 32768 || (11434 >= lo && 11434 <= hi)) bad = 1
		for (j = 1; j < i; j++) if (lo <= 35400 + $j && hi >= 32100 + $j) bad = 1 }
	print NF, bad ? "bad" : "ok" }')"
check "eight ranges, all apart and free" "$offsets_ok" "8 ok"
mkdir -p "$WORK/span"
printf '%s\n' "var a := TestPorts.at(33000)" "var b := TestPorts.at(32500) + rate" >"$WORK/span/s_test.gd"
check "port span" "$(port_span "$WORK/span")" "32500 33200"
check "port span without literals" "$(port_span "$WORK/units")" "32000 36000"
echo "28000	60999" >"$WORK/range"
check "ephemeral start from the file" "$(ephemeral_start "$WORK/range")" "28000"
check "ephemeral start without the file" "$(ephemeral_start "$WORK/missing")" "32768"
echo "junk" >"$WORK/range"
check "ephemeral start from a bad file" "$(ephemeral_start "$WORK/range")" "32768"

# Report parsing.
printf '\033[1;34mOverall Summary:\033[0m 12 test cases | 1 errors | 2 failures | 0 flaky | 3 skipped | 4 orphans |\n' \
	>"$WORK/run.log"
check "summary line" "$(parse_summary "$WORK/run.log")" "12 1 2 0 3 4"
: >"$WORK/empty.log"
check "no summary line" "$(parse_summary "$WORK/empty.log")" ""
cat >"$WORK/results.xml" <<'EOF'
<?xml version="1.0" encoding="UTF-8" ?>
<testsuites id="2026-12-04" name="report_1" tests="5" failures="1" skipped="1" flaky="0" time="0.000">
	<testsuite id="0" name="mixed_rate_test" package="test/net" timestamp="2026-12-04T09:47:55" hostname="localhost" tests="3" failures="1" errors="0" skipped="0" flaky="0" time="8.641">
		<testcase name="test_ok" classname="mixed_rate_test" time="1.000">
		</testcase>
		<testcase name="test_fall:2 (120)" classname="mixed_rate_test" time="4.932">
			<failure message="FAILED: res://test/net/mixed_rate_test.gd:195" type="FAILURE">
<![CDATA[
Expecting: 'true' but is 'false'
]]>
			</failure>
			<failure message="FAILED: res://test/net/mixed_rate_test.gd:199" type="FAILURE">
<![CDATA[
Expecting: 100
]]>
			</failure>
		</testcase>
		<testcase name="test_broken" classname="mixed_rate_test" time="0.100">
			<error message="ERROR: res://test/net/mixed_rate_test.gd:10" type="ERROR">
<![CDATA[
boom
]]>
			</error>
		</testcase>
	</testsuite>
	<testsuite id="1" name="grabbable_test" package="test/interaction/sub" timestamp="2026-12-04T09:47:55" hostname="localhost" tests="1" failures="0" errors="0" skipped="1" flaky="0" time="2.400">
		<testcase name="test_needs_rig" classname="grabbable_test" time="0.000">
			<skipped message="SKIPPED: res://test/interaction/sub/grabbable_test.gd:212">
<![CDATA[
needs the local rig
]]>
			</skipped>
		</testcase>
	</testsuite>
	<testsuite id="2" name="top_test" package="test" timestamp="2026-12-04T09:47:55" hostname="localhost" tests="1" failures="0" errors="0" skipped="0" flaky="0" time="0.649">
		<testcase name="test_top" classname="top_test" time="0.600">
		</testcase>
	</testsuite>
</testsuites>
EOF
check "failing cases, once each" "$(cases_with failure "$WORK/results.xml" | tr '\n' ';')" "test/net/mixed_rate_test > test_fall:2 (120);"
check "erroring cases" "$(cases_with error "$WORK/results.xml" | tr '\n' ';')" "test/net/mixed_rate_test > test_broken;"
check "skipped cases" "$(cases_with skipped "$WORK/results.xml" | tr '\n' ';')" "test/interaction/sub/grabbable_test > test_needs_rig;"
check "suites: file, time, cases run" "$(suites_from_reports "$WORK/results.xml" | tr '\n' ';')" \
	"test/interaction/sub/grabbable_test.gd 2.4 0;test/net/mixed_rate_test.gd 8.6 3;test/top_test.gd 0.6 1;"

# Count check: a listed file that exists must run its listed cases; unlisted and missing files pass.
mkdir -p "$WORK/counts/test"
touch "$WORK/counts/test/a_test.gd" "$WORK/counts/test/b_test.gd" "$WORK/counts/test/new_test.gd"
printf '%s\n' "# c" "test/a_test.gd 1.0 3" "test/b_test.gd 1.0 2" "test/gone_test.gd 1.0 4" >"$WORK/counts/times.txt"
check "every count right" "$(printf '%s\n' "test/a_test.gd 1 3" "test/b_test.gd 1 2" "test/new_test.gd 1 7" |
	count_mismatches "$WORK/counts/times.txt" "$WORK/counts")" ""
check "a short file and a file that never ran" "$(echo "test/a_test.gd 1 2" |
	count_mismatches "$WORK/counts/times.txt" "$WORK/counts" | tr '\n' ';')" \
	"test/a_test.gd: expected 3 cases, ran 2;test/b_test.gd: expected 2 cases, ran 0;"

# Whole runs in a temporary project with a fake Godot. FAKE_FAIL, FAKE_CRASH, FAKE_SKIP and FAKE_SHORT
# name a test file that fails, dies without a summary, skips its case or runs none; FAKE_HANG=all
# makes every group wait for ever; FAKE_IMPORT_FAIL=1 fails the import.
P="$WORK/project"
mkdir -p "$P/tools" "$P/bin"
cp "$SRC/tools/test.sh" "$P/tools/"
for unit in a b c d; do
	mkdir -p "$P/test/$unit"
	echo "var p := TestPorts.at(33000)" >"$P/test/$unit/${unit}_test.gd"
done
printf '%s\n' "# times" "test/a/a_test.gd 40 1" "test/b/b_test.gd 30 1" "test/c/c_test.gd 20 1" "test/d/d_test.gd 10 1" \
	>"$P/tools/test_times.txt"
cat >"$P/bin/godot" <<'EOF'
#!/usr/bin/env bash
rd="" units=()
while [ $# -gt 0 ]; do
	case "$1" in
		--import)
			[ -n "${FAKE_IMPORT_FAIL:-}" ] && { echo "SCRIPT ERROR: Parse Error: broken"; exit 1; }
			exit 0 ;;
		-rd) rd="$2"; shift ;;
		-a) units+=("$2"); shift ;;
	esac
	shift
done
echo "$TEST_PORT_OFFSET ${units[*]}" >>"$FAKE_DIR/calls"
echo $$ >>"$FAKE_DIR/pids"
if [ "${FAKE_HANG:-}" = all ]; then
	sleep 300 &
	echo $! >>"$FAKE_DIR/pids"
	wait
fi
for unit in "${units[@]}"; do
	[ "$unit" = "${FAKE_CRASH:-}" ] && { echo "Segmentation fault"; exit 134; }
done
fail=0 skip=0 count=0 suites=""
for unit in "${units[@]}"; do
	name="$(basename "$unit" .gd)" cases="" tests=1 skipped=0
	if [ "$unit" = "${FAKE_FAIL:-}" ]; then
		fail=$((fail + 1))
		cases="<testcase name=\"test_bad\" classname=\"$name\" time=\"1\">"$'\n'"<failure message=\"FAILED\">x</failure>"$'\n'"</testcase>"
	elif [ "$unit" = "${FAKE_SKIP:-}" ]; then
		skip=$((skip + 1)) skipped=1
		cases="<testcase name=\"test_rig\" classname=\"$name\" time=\"0\">"$'\n'"<skipped message=\"SKIPPED\">x</skipped>"$'\n'"</testcase>"
	elif [ "$unit" = "${FAKE_SHORT:-}" ]; then
		tests=0
	else
		cases="<testcase name=\"test_good\" classname=\"$name\" time=\"1\">"$'\n'"</testcase>"
	fi
	count=$((count + tests))
	suites+="<testsuite id=\"0\" name=\"$name\" package=\"$(dirname "$unit")\" tests=\"$tests\" skipped=\"$skipped\" time=\"1.0\">"$'\n'"$cases"$'\n'"</testsuite>"$'\n'
done
mkdir -p "$rd/report_1"
printf '<testsuites>\n%s</testsuites>\n' "$suites" >"$rd/report_1/results.xml"
printf '\033[1mOverall Summary:\033[0m %d test cases | 0 errors | %d failures | 0 flaky | %d skipped | 0 orphans |\n' \
	"$count" "$fail" "$skip"
[ "$fail" -eq 0 ] || exit 100
EOF
chmod +x "$P/bin/godot"

# run_fake <jobs> [VAR=value...]: runs the project's test.sh with the fake Godot; output in
# $WORK/out, its exit code printed.
run_fake() {
	local jobs="$1"
	shift
	rm -f "$WORK/fake/calls" "$WORK/fake/pids"
	mkdir -p "$WORK/fake"
	(cd "$P" && env GODOT_BIN="$P/bin/godot" FAKE_DIR="$WORK/fake" "$@" bash tools/test.sh "$jobs") >"$WORK/out" 2>&1
	echo $?
}

check "a passing run exits 0" "$(run_fake 3)" "0"
check "its summary adds the groups up" "$(grep "^Overall Summary" "$WORK/out")" \
	"Overall Summary: 4 test cases | 0 errors | 0 failures | 0 flaky | 0 skipped | 0 orphans |"
check "it says every case ran" "$(grep -c "Every case ran and passed" "$WORK/out")" "1"
check "groups balanced over files, one -a each" "$(cut -d' ' -f2- "$WORK/fake/calls" | sort | tr '\n' ';')" \
	"test/a/a_test.gd;test/b/b_test.gd;test/c/c_test.gd test/d/d_test.gd;"
check "each group has its own offset" "$(awk '{ print $1 }' "$WORK/fake/calls" | sort -u | wc -l)" "3"
check "one job: one process with every file" "$(run_fake 1; cut -d' ' -f2- "$WORK/fake/calls")" \
	"0
test/a/a_test.gd test/b/b_test.gd test/c/c_test.gd test/d/d_test.gd"
check "a failing test fails the run" "$(run_fake 2 FAKE_FAIL=test/c/c_test.gd)" "1"
check "and is named" "$(grep -A1 "^Failing tests" "$WORK/out" | tail -1 | xargs)" "test/c/c_test > test_bad"
check "a crashed group fails the run" "$(run_fake 2 FAKE_CRASH=test/d/d_test.gd)" "1"
check "and is called crashed" "$(grep -c "CRASHED" "$WORK/out")" "1"
check "a skipped case fails the run" "$(run_fake 2 FAKE_SKIP=test/b/b_test.gd)" "1"
check "the skip is named" "$(grep -A1 "cases were skipped" "$WORK/out" | tail -1 | xargs)" "test/b/b_test > test_rig"
check "a file short of its count fails the run" "$(run_fake 2 FAKE_SHORT=test/a/a_test.gd)" "1"
check "and says which" "$(grep -A1 "^Case counts differ" "$WORK/out" | tail -1 | xargs)" "test/a/a_test.gd: expected 1 cases, ran 0"
echo "var p := 1" >"$P/test/d/new_test.gd"
check "a file the times file does not list still runs" "$(run_fake 2; grep -c "test/d/new_test.gd" "$WORK/fake/calls")" "0
1"
check "with a note" "$(grep -c "no time for test/d/new_test.gd" "$WORK/out")" "1"
rm "$P/test/d/new_test.gd"
check "a failed import stops the run" "$(run_fake 2 FAKE_IMPORT_FAIL=1)" "1"
check "and shows the error" "$(grep -c "Parse Error: broken" "$WORK/out")" "1"
check "no group starts after it" "$([ -e "$WORK/fake/calls" ] && echo started || echo none)" "none"
check "a bad job count" "$(run_fake 0)" "2"
check "too many jobs" "$(run_fake 9)" "2"
check "no GODOT_BIN" "$(GODOT_BIN="" bash "$P/tools/test.sh" >/dev/null 2>&1; echo $?)" "2"
mkdir -p "$P/reports"
exec 8>>"$P/reports/test_sh.lock"
flock 8
check "a second run stops while the lock is held" "$(run_fake 2)" "3"
check "and says so" "$(grep -c "another test run holds" "$WORK/out")" "1"
check "TEST_SH_LOCK names another lock" "$(run_fake 2 TEST_SH_LOCK="$WORK/other.lock")" "0"
exec 8>&-
# A report of a run where every case passed: the last suite of results.xml alone.
awk '/<\?xml|<testsuites|<\/testsuites>/ { print; next } /<testsuite / { keep = /name="top_test"/ } keep { print }' \
	"$WORK/results.xml" >"$WORK/passing.xml"
check "--times writes times and counts" "$(bash "$P/tools/test.sh" --times "$WORK/passing.xml" | grep -v '^#' | tr '\n' ';')" \
	"test/top_test.gd 0.6 1;"
check "--times refuses a report with failed, erroring or skipped cases" \
	"$(bash "$P/tools/test.sh" --times "$WORK/results.xml" >"$WORK/times_out" 2>&1; echo $?)" "1"
check "and names them" "$(grep -c "mixed_rate_test > test_fall:2 (120)\|mixed_rate_test > test_broken\|grabbable_test > test_needs_rig" "$WORK/times_out")" "3"
run_fake 2 >/dev/null
check "--times reads the last run's reports" "$(bash "$P/tools/test.sh" --times | grep -c '_test.gd')" "4"
for failure in FAKE_FAIL=test/c/c_test.gd FAKE_CRASH=test/d/d_test.gd FAKE_SKIP=test/b/b_test.gd; do
	run_fake 2 "$failure" >/dev/null
	check "--times refuses the reports of a run that did not pass ($failure)" \
		"$(bash "$P/tools/test.sh" --times >"$WORK/times_out" 2>&1; echo $?)" "1"
	check "and says why ($failure)" "$(grep -c "did not pass\|failed, erroring or skipped" "$WORK/times_out")" "1"
done
# --times names on stderr each file whose count it changes, new files and files gone.
printf '%s\n' "# t" "test/a_test.gd 1.0 3" "test/b_test.gd 1.0 2" "test/gone_test.gd 1.0 4" >"$WORK/old_times.txt"
check "count changes" "$(printf '%s\n' "test/a_test.gd 1.0 2" "test/b_test.gd 1.0 2" "test/new_test.gd 1.0 5" |
	count_changes "$WORK/old_times.txt" | tr '\n' ';')" \
	"test/a_test.gd: 3 -> 2 cases;test/gone_test.gd: gone (was 4 cases);test/new_test.gd: new, 5 cases;"
run_fake 2 FAKE_SHORT=test/a/a_test.gd >/dev/null
check "--times lists a changed count on stderr, not in the times" \
	"$(bash "$P/tools/test.sh" --times 2>"$WORK/times_err" | grep -c 'test/a/a_test.gd 1.0 0'; cat "$WORK/times_err")" \
	"1
test/a/a_test.gd: 1 -> 0 cases"
# A count that differs from the times file is what --times refreshes.
run_fake 2 FAKE_SHORT=test/a/a_test.gd >/dev/null
check "--times takes a run whose only fault is a case count" "$(bash "$P/tools/test.sh" --times | grep -c '_test.gd')" "4"

# INT and TERM stop every group and what it started. Job control, so the runner does not start with
# INT ignored as a script's background job otherwise would.
set -m
for signal in INT TERM; do
	rm -f "$WORK/fake/calls" "$WORK/fake/pids"
	(cd "$P" && exec env GODOT_BIN="$P/bin/godot" FAKE_DIR="$WORK/fake" FAKE_HANG=all bash tools/test.sh 3) >"$WORK/out" 2>&1 &
	runner=$!
	for _ in $(seq 50); do
		[ -f "$WORK/fake/pids" ] && [ "$(wc -l <"$WORK/fake/pids")" -ge 6 ] && break
		sleep 0.1
	done
	check "$signal: three groups and their children started" "$(wc -l <"$WORK/fake/pids")" "6"
	kill "-$signal" "$runner"
	wait "$runner"
	status=$?
	check "$signal: the runner exits with 128 + the signal" "$status" "$([ $signal = INT ] && echo 130 || echo 143)"
	alive=0
	while read -r pid; do
		kill -0 "$pid" 2>/dev/null && alive=$((alive + 1))
	done <"$WORK/fake/pids"
	check "$signal: no process left" "$alive" "0"
done
set +m

[ "$FAILED" -eq 0 ] && echo "All checks passed."
exit "$FAILED"
