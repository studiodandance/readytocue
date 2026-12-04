# ReadyToCue — Install guide (first-frame preview & bulk media settings for OBS)

© 2026 studio dandance · All rights reserved · Free to use — do not modify, redistribute or sell ([license](https://github.com/studiodandance/readytocue/blob/main/LICENSE)) · https://github.com/studiodandance/readytocue

[한국어](https://github.com/studiodandance/readytocue/blob/main/docs/install.ko.md)

Works with OBS 30 or later on macOS and Windows. Automatically tested on macOS OBS 33.0.1 and Windows 10 OBS 32.0.0, 32.1.2, 32.2.2 and 33.0.1.

## Install

1. Unzip the download. You get a `readytocue` folder. Move it somewhere it will stay.
   - macOS: avoid iCloud folders (`~/Library/Mobile Documents/…`, and Desktop/Documents if they sync to iCloud). OBS sometimes cannot open videos or scripts there.
   - Windows: folders with non-English names are fine.
2. In OBS, open **Tools → Scripts**, press **+** and choose `readytocue.lua` at the top of the folder.
   - Do not choose files inside `core`. The top-level file picks the version and loads `core` for you.
3. The settings panel appears on the right. The script uses the OBS UI language (Korean if OBS is in Korean, English otherwise).

## How to use

| Group | What it does |
|------|---------|
| Global settings | Choose Loop, Restart playback when source becomes active, Use hardware decoding when available, Show nothing when playback ends, Close file when inactive and Speed, then press **Apply to all media sources**. Sources with custom settings are skipped. With **Apply these settings to newly added media sources** on, new videos get them right away. |
| Per-source settings | Pick a video under **Source** to see its current values. Change them and press **Apply to this source**. If the result differs from the global settings, the source becomes *custom* (marked `✱ custom` in the list). |
| Sources with custom settings (right below Per-source settings) | One button per custom source: `✕ name — differences`. Press it to return that source to the global settings and remove it from the list. After adding, removing or renaming sources, press **Refresh lists**. |
| Preview | **Show the first frame before going live**: in Studio Mode, every video whose eye is on in the preview scene (including nested scenes and groups) shows its first frame. Videos that appear only in the multiview are not opened, which saves memory. On transition the video plays from the start. **When playback ends, go back to the first frame and wait**: finished videos wait on their first frame instead of going blank. |
| Updates | With automatic updates on, the script checks for a new version one minute after OBS starts (then every 6 hours) and downloads it. The new version is used the next time OBS starts. Nothing is downloaded while streaming or recording. If the new version fails, the following start goes back to the previous one. |

- **Apply to all media sources** does not change hardware decoding or speed on a source that is live, because OBS would restart that video. Per-source settings and ✕ apply immediately.
- If you change Loop, Speed and so on in a video's own Properties window, that video automatically becomes custom and **Apply to all** skips it (it stops being custom if you set it back to match the global settings). The whole video is treated as custom, so press ✕ under **Sources with custom settings** if you want it to follow new global settings.
- Saving resources (measured on a Mac): **Use hardware decoding when available** took 6 simultaneous clips from 74% to 42% CPU. **Close file when inactive** stops OBS from keeping unused video files open: 100 clips went from 7.1 GB to 0.2 GB of memory with practically the same transition delay.
- Custom settings are saved with the scene collection, so they survive restarts and renaming.
- **Show the first frame before going live** only affects videos with **Restart playback when source becomes active** on. Videos with it off keep playing in the background as OBS normally does.
- Hotkeys (**Settings → Hotkeys**): `ReadyToCue: Apply global settings to all media sources` (custom sources are skipped) and `ReadyToCue: Show first frames again`.

## Turning updates off or rolling back

- Turn off **Automatic updates** in the script's **Updates** group.
- **Roll back (on next start)** returns to the previous version (or the bundled one) the next time OBS starts.
- Emergency switch: create an empty file named `disable` in the install folder's `update` folder. OBS will always start the bundled `core` version.

## Uninstall

In **Tools → Scripts**, select `readytocue.lua`, press **−**, then delete the `readytocue` folder. Settings you applied to videos stay in their OBS properties.

## Reporting a problem

Open an [issue](https://github.com/studiodandance/readytocue/issues) with your OBS version, operating system, and the `[ReadyToCue]` / `[rtc-upd]` lines from **Tools → Scripts → Script Log**.

---

ReadyToCue © 2026 studio dandance (studiodandance@gmail.com). All rights reserved. Free to use under the ReadyToCue License; modifying, redistributing or selling it is not allowed.
