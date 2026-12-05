# Testing

Running the unit tests and the shell script checks.

Back to the [README](../../README.md).

## Running tests

Tests use [gdUnit4](https://github.com/MikeSchulze/gdUnit4) and live in `test/`, mirroring the feature folders.

```sh
export GODOT_BIN=/path/to/Godot_v4.7.2-stable_linux.x86_64
tools/test.sh        # the whole suite, 4 processes at once (tools/test.sh <jobs> for 1 to 8)
```

Most network tests wait on real time, so `tools/test.sh` splits the test files into groups balanced by the times in `tools/test_times.txt` and runs each group as its own headless gdUnit4 process with its own ports, `user://` folder and report folder (`reports/test_sh/group_<n>/`). Tests keep the local XR rig in headless runs (`Player.keep_rig_headless`), so headless runs take the same rig paths as a windowed run. One check has a windowed half no headless run reaches: the voice devices default in `test/net/session_test.gd` (on with a display); `./addons/gdUnit4/runtest.sh` on a machine with a display runs windowed and covers it. It prints one combined summary and the failing tests, and exits non-zero if any group failed, crashed or skipped a case, or if a file ran a different number of cases than `tools/test_times.txt` lists. Ctrl-C stops every process it started. Only one run at a time: a second one stops at once with a message. After adding or changing tests, refresh the times and counts from a passing run with `tools/test.sh --times >tools/test_times.txt`; it refuses the reports of a run with a crashed group or a failed, erroring or skipped case (a run that failed only its case counts is fine).

One folder or file in one process (the `--import` run registers class names on a fresh checkout; `tools/test.sh` does it for you):

```sh
$GODOT_BIN --headless --path . --import
./addons/gdUnit4/runtest.sh -a test/net
```

`test/interaction/grab_ordering_test.gd` checks the grab rules under 30 randomized orderings of requests and replies. Set `GRAB_FUZZ_SEQUENCES` to run more (200 takes about 3.5 minutes), and `GRAB_ORDER_SEED` to change the base seed:

```sh
GRAB_FUZZ_SEQUENCES=200 ./addons/gdUnit4/runtest.sh -a test/interaction/grab_ordering_test.gd
```

The test runner stops a suite at its first failing test; add `-c` to run every test regardless.

Test ports: every port a test uses is a base port from 32100 to 35400 plus `TEST_PORT_OFFSET` (from -30000 to 29000), which defaults to -20000 so the tests stay below Linux's ephemeral port range (32768 to 60999), where another program's socket can take a test's port. To run a second copy of a suite beside another, give it its own offset (`tools/test.sh` does this per group):

```sh
TEST_PORT_OFFSET=-16000 ./addons/gdUnit4/runtest.sh -a test/net
```

`test/tools/quest_sh_test.sh` checks `tools/quest.sh` against a fake Godot and a fake `adb`, and `test/tools/test_sh_test.sh` checks `tools/test.sh` against a fake Godot; run them directly. They exit non-zero and print FAIL lines when a check fails.
