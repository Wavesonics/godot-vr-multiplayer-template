# PC VR

Building and running the template on a PC VR headset (Windows or Linux, through SteamVR or another desktop OpenXR runtime), including mixed sessions with Quest players.

Back to the [README](../../README.md).

## Running from the editor

1. Make sure your desktop OpenXR runtime (SteamVR, Meta Quest Link, Virtual Desktop, Monado or WiVRn) is installed, active and set as the system OpenXR runtime, and your headset is connected.
2. Open the project in Godot 4.7 and press Play. OpenXR starts automatically and disables vsync on the desktop mirror window so the headset paces frames.
3. If no headset runtime is found, an editor run falls back to the desktop XR simulator (see [Getting started](getting-started.md#desktop-development-without-a-headset)).

## Exporting for Windows and Linux

The project ships two desktop PC VR export presets in `export_presets.cfg`, both x86_64:

- **Windows** (`Windows Desktop`): exports to `build/windows/template.exe`.
- **Linux** (`Linux`): exports to `build/linux/template.x86_64`.

Export from the editor (Project > Export) or from the command line:

```sh
$GODOT_BIN --headless --path . --export-debug "Windows" build/windows/template.exe
$GODOT_BIN --headless --path . --export-release "Windows" build/windows/template.exe
$GODOT_BIN --headless --path . --export-debug "Linux" build/linux/template.x86_64
```

Keep the exported native libraries beside the executable when copying or zipping a build (`libgodotopus.*.dll` and `libgodotopenxrvendors.dll` on Windows; the matching `.so` files on Linux), along with `template.pck`.

Debug builds print `DEVICE_REPORT` lines 5 s and 20 s after start (start `template.console.exe` on Windows, or run from a terminal on Linux, to see them). Pass `-- --frame-report` to print a `FRAME_REPORT` line every 10 s and `FALL_REPORT` lines on host-judged landings.

## Controller bindings

`openxr_action_map.tres` ships bindings for the OpenXR generic controller, Oculus/Meta Touch, Pico 4, Valve Index, Valve Steam Frame, HTC Vive wands, HP Mixed Reality (Reverb G2), Microsoft Motion (WMR), Khronos simple controller and OpenXR hand interaction.

Every full controller profile binds move (`primary` on the left hand), turn (`primary` on the right hand), grab (`grip_click`), use and console pointer click (`trigger_click`), grab haptics (`haptic`), jump (`ax_button` on the right hand) and crouch (`by_button` on the right hand):

| Controller | Move / turn | Grab | Use / click | Jump (right) | Crouch (right) |
| --- | --- | --- | --- | --- | --- |
| Meta Touch, HP Reverb G2, Pico 4 | Thumbsticks | Grip squeeze | Trigger | A | B |
| Valve Index | Thumbsticks | Grip squeeze | Trigger click | A | B |
| Valve Steam Frame | Thumbsticks | Grip click | Trigger click | A | B |
| HTC Vive wands | Trackpads | Squeeze click | Trigger click | Trackpad click | Menu |
| Microsoft WMR | Thumbsticks | Squeeze click | Trigger | Trackpad click | Menu |

## Desktop GPU and XR settings

- **Renderer**: desktop builds use Forward+ (`rendering/renderer/rendering_method` default); Android builds use the mobile renderer.
- **Anti-aliasing and foveation**: desktop builds use 4x MSAA (`anti_aliasing/quality/msaa_3d=2`) with fixed foveation off so edges and 3D boards stay sharp. Android overrides both (`msaa_3d.android=0`, `openxr/foveation_level.android=3`), because foveation combined with MSAA leaves the Quest 3 view flat gray after headset sleep.
- **Refresh and physics rates**: physics follows the refresh rate the OpenXR runtime reports, clamped to 60 to 120 Hz (a 144 Hz headset runs physics at 120 Hz). Runtimes that expose an offered rate list are asked for `preferred_refresh_rate` in `config/game_config.tres` (90 Hz); runtimes that do not (such as SteamVR) keep the rate chosen in the runtime's own settings.

## Mixed sessions with Quest players

PC VR and Quest standalone builds share the same protocol version (`protocol_version` in `config/game_config.tres`) and join the same sessions, whether hosted by a PC player, a Quest player or a dedicated server.

- Mixed refresh rates (for example 60 Hz server, 90 Hz Quest and 120 Hz PC VR) are supported: all gameplay rules measure time rather than physics frames.
- On Windows, allow UDP port 31000 (game traffic, or your configured `default_port`) and UDP port 3111 (LAN discovery) through Windows Defender Firewall when hosting or browsing LAN games.

## Steam Frame (streamed PC VR)

A Steam Frame streaming from a PC uses the Windows or Linux PC VR build through SteamVR. `openxr_action_map.tres` includes the Valve Steam Frame controller profile (`/interaction_profiles/valve/frame_controller_valve`) alongside Oculus Touch and the generic controller profile, so SteamVR can bind either natively or through its fallback mapping.

## Tested on hardware

The Windows and Linux exports build cleanly with Godot 4.7.2, bundling the Opus and OpenXR Vendors libraries, and the action map, export presets and refresh rate logic are covered by unit tests. No real PC VR headset (SteamVR, Quest Link, Valve Index or Steam Frame) has been tested yet.
