# Vendored addons

Third-party addons, copied in unmodified except where the table says so. Do not edit files here; update by replacing the whole folder from the source below.

| Folder | Source | Version | License |
| ------ | ------ | ------- | ------- |
| `gdUnit4` | github.com/MikeSchulze/gdUnit4 | 6.2.1 | MIT |
| `opus` | github.com/Godot-Opus/libopus-gdnative, release `v1.0.0`, asset `godot-opus-v1.0.0.zip` | 1.0.0 | MIT; the libopus it is built with is under libopus's BSD license |
| `LANServerBroadcast` | github.com/Darkrock-Studios/LANServerBroadcast, `master` at commit `5afcc1e5dbf6409a08c1d9689170ea47ce4e7bb6`, plus changes to `ServerListener` proposed upstream in a pull request that is not merged yet: `update_server`, `unique_by_port`, a `key` on every server, `max_servers` and `max_servers_per_ip`, at most 32 packets read per frame, and packets that are not a Dictionary or are over 4096 bytes ignored. Replace with the upstream release once it is merged. | 1.7 (plugin.cfg) | MIT |
| `godot-xr-tools` | github.com/GodotVR/godot-xr-tools, release `4.5.2`, asset `godot-xr-tools.zip` | 4.5.2 | MIT |
| `godotopenxrvendors` | github.com/GodotVR/godot_openxr_vendors, release `5.2.0-stable` (for Godot 4.6 and later), asset `godotopenxrvendorsaddon.zip`, folder `asset/addons/godotopenxrvendors` | 5.2.0 | MIT; vendor folders have their own (see below) |
| `xr-simulator` | github.com/zoyter/godot-xr-simulator (fork of github.com/Cafezinhu/godot-vr-simulator), commit `5f12705e584286b8670804ea8695bffe5c27325a` | v0.0.1 | MIT |

The `opus`, `LANServerBroadcast` and `xr-simulator` folders, and the top of `godotopenxrvendors`, hold no license file; the licenses above are the ones their repositories publish.

## Server repository

`server_repository` is not vendored: it is this project's own client for the optional public server list, kept as an addon so it stands alone and can be reused. Edit it here. Its README holds the HTTP contract a repository service follows.

## XR simulator

The simulator is not an editor plugin and has no `plugin.cfg`. Its README says to enable it by adding `res://addons/xr-simulator/XRSimulator.tscn` as an autoload. It only runs when the `editor` feature is present (running from the editor or an editor build), so it does nothing in exported builds.

Controls, from its README:

- Mouse moves the camera (head). Scroll raises or lowers it. `Esc` releases the captured cursor; clicking captures it again.
- `WASD` drives the left joystick, arrow keys the right joystick.
- Hold `Q` to select the left controller, `E` the right. While selected: mouse moves it, scroll moves it nearer or farther, `Shift` plus mouse rotates it, `Shift` plus scroll rolls it.
- With a controller selected: left click is trigger (`trigger`, `trigger_click`), right click is grip (`grip`, `grip_click`).
- With a controller selected, keys press action map inputs: `1` by_button, `2` ax_button, `3` by_touch, `4` ax_touch, `5` trigger_touch, `6` grip_touch, `7` secondary_click, `8` secondary_touch, `-` primary_click, `=` primary_touch, `Enter` menu_button.

The node's `controller_selection_mode` export switches `Q` and `E` from hold to toggle.

## OpenXR vendors plugin

A GDExtension that adds the vendor options (Meta among them) to the Android export preset and the vendor OpenXR extensions at run time; the "Quest" preset enables its Meta plugin. It needs the Gradle build, so the Android build template is installed into `android/` (not committed; `tools/quest.sh build` installs it when it is missing). The plugin is MIT licensed. Its Meta build (`.bin/android/debug/godotopenxr-meta-debug.aar` and the release one, packed into the Quest APK) is under the Oculus SDK License Agreement (`meta/LICENSE-SDK`), which anyone shipping a Quest app accepts; the OpenXR loader in the APK (`libopenxr_loader.so`, the Khronos loader) is under Apache 2.0 (`meta/LICENSE-LOADER`). The `meta` folder holds only those two license files. `androidxr`, `khronos`, `magicleap` and `pico` each have a `LICENSE`.

## Import files

The project imports textures for ETC2/ASTC as well (`rendering/textures/vram_compression/import_etc2_astc`, needed for Android), which regenerated the `.import` files of 21 PNGs under `godot-xr-tools` to list the extra format. That is the only change under `godot-xr-tools`.
