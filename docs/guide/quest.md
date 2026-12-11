# Quest

Building and running the template on a Meta Quest, and what has been tried on real hardware.

Back to the [README](../../README.md).

## Build for Quest

1. Put the headset in developer mode (Meta Horizon phone app, Devices, Developer Mode), connect it by USB, put it on and allow USB debugging. `adb devices` should list it as `device`.
2. Change the package name before you ship anything: Project > Export > Quest > Package > Unique Name is `com.example.vrmultiplayertemplate`. Also set the app's display name there.
3. Build and run, from the project folder:

```sh
export GODOT_BIN=/path/to/Godot_v4.7.2-stable_linux.x86_64
tools/quest.sh all
```

`tools/quest.sh` takes `build` (a debug APK with the "Quest" export preset, to `build/quest/template.apk`), `install`, `run`, `log` (the app's Godot log lines) or `all` (the four in order). The preset uses Godot's Gradle build, so it needs the Android build template in `android/`: `build` installs it when it is missing, and the editor offers Project > Install Android Build Template when you export from there. With two headsets connected, set `ANDROID_SERIAL` to the one to use. It is a bash script; without bash, export from the editor (Project > Export, preset "Quest") and install with `adb install -r`.

The preset is arm64 only, enables the Meta plugin of the Godot OpenXR Vendors addon, and signs with the debug keystore; add your own release keystore for a release export. It asks for these Android permissions:

- `RECORD_AUDIO`: voice chat. The game asks for it at start. If it is denied, the menu room's sign says "Microphone is off: others cannot hear you" and everything else works.
- `INTERNET`: all networking (ENet, LAN discovery, the public list).
- `ACCESS_NETWORK_STATE`, `ACCESS_WIFI_STATE` and `CHANGE_WIFI_MULTICAST_STATE`: unused today. Some Android devices only deliver LAN broadcasts to an app that holds a Wi-Fi multicast lock, which needs an Android plugin and these permissions; they are kept so such a plugin can be added if LAN discovery from a Quest needs one. Untick them if you do not want them; nothing else changes.

All but `RECORD_AUDIO` are granted at install without a prompt.

Settings that matter on Quest:

- Physics runs at the headset's refresh rate (72, 90 or 120 Hz), and the game asks for 90 Hz (`preferred_refresh_rate` in `config/game_config.tres`). A run without a headset and a dedicated server stay at 60. Nothing in the rules depends on the tick rate.
- Foveated rendering is on at level high on Android (`xr/openxr/foveation_level.android=3`), not dynamic, and off on desktop. MSAA is off on Android (`anti_aliasing/quality/msaa_3d.android=0`) and 4x on desktop. On a Quest 3, foveation and MSAA together leave the view flat gray after the headset is taken off and put back on, so pick one: to use MSAA on Quest, turn foveation off.
- In debug builds the log shows a `DEVICE_REPORT` line 5 s and again 20 s after start (platform, renderer, refresh and physics rates, the preferred rate, the refresh rates the headset offered, the one the game asked for and when, a log of each refresh rate step, whether Opus loaded, the microphone permission, LAN state). A debug build on the Quest also prints a `FRAME_REPORT` line every 10 s (frame and physics times, player count); any other run prints it only when started with `--frame-report`. Runs that print it also print a `FALL_REPORT` line for each landing the host judges (drop, timing, landing speed, health after). `tools/quest.sh log` shows them.

## Tested on hardware

On a Quest 3, a person has run debug builds of the template: the app starts and the menu room renders, tracking works, the microphone permission prompt appears and can be granted, and the view survives taking the headset off and putting it back on. Hosting alone as a player host works: the Host button, the level select station and its lever, grabbing with the outline and the grab pulse, the gun (including on its holder), falls and jumps with their damage, and the health number on the wrist panel. It runs at 90 Hz: the game asks for it as the session begins, becomes visible and gains focus, and again after a change away from 90, and the `DEVICE_REPORT` line logs each step.

Not yet tried on a headset: the rest of a single-headset session (typing at the console, the wrist panel's Mute and Leave, readability of every sign, comfort), microphone capture, staying in a session across taking the headset off and putting it back on, anything with two headsets, voice between headsets, finding games on the LAN from a Quest, and hosting from a Quest under load. The Quest 2, Quest Pro and Quest 3S are listed in the app's manifest but untested. No PC VR headset has been tried. The desktop XR simulator has been tried for moving and turning only. Everything else is checked only by headless unit tests.
