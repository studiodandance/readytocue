# ReadyToCue — First-Frame Preview & Bulk Media Source Settings for OBS Studio

**See the first frame of your videos in the OBS Studio Mode preview before they go live — and set loop, restart, hardware decoding and more for all media sources at once.**

ReadyToCue is a free Lua script for OBS Studio, made for shows that cue many video clips: live commerce, church services, esports breaks, talk shows, event playback.

![OBS Studio Mode without and with ReadyToCue, side by side: when the next scene is picked, the preview stays black without it and shows the clip's first frame with it](docs/images/demo.gif)

© 2026 **studio dandance** · All rights reserved · Free to use — [license](LICENSE) · [Instagram @studiodandance](https://www.instagram.com/studiodandance/)

[한국어 README](README.ko.md) · [Download the latest version](https://github.com/studiodandance/readytocue/releases/latest) · [Install guide](docs/install.md) · [Changelog](CHANGELOG.md) · [Report a problem](https://github.com/studiodandance/readytocue/issues)

---

## Contents

- [The problem it solves](#the-problem-it-solves)
- [What it does](#what-it-does)
- [Quick start](#quick-start)
- [Settings reference](#settings-reference)
- [Recommended setup for shows with many clips](#recommended-setup-for-shows-with-many-clips)
- [Saving CPU, GPU and memory — measurements](#saving-cpu-gpu-and-memory--measurements)
- [How the first frame works](#how-the-first-frame-works)
- [Automatic updates — what it does](#automatic-updates--what-it-does)
- [Known limitations](#known-limitations)
- [FAQ and troubleshooting](#faq-and-troubleshooting)
- [Compatibility](#compatibility)
- [Upgrading from obs-media-manager 1.0.0](#upgrading-from-obs-media-manager-100)
- [For developers](#for-developers)
- [Copyright and license](#copyright-and-license)

---

## The problem it solves

An OBS media source has a setting called **"Restart playback when source becomes active"**, and it is **on by default**. With it on, OBS does not decode the file until the source actually goes live (Program). The result in Studio Mode:

| Where | What you see without ReadyToCue | With ReadyToCue |
|---|---|---|
| Preview (left side in Studio Mode) | An empty box where the video should be | The first frame of the video |
| Program after Transition | The video plays from the start | The video plays from the start (unchanged) |
| Multiview | Empty boxes | Unchanged — not opened, to save memory |

So before you press Transition you cannot see whether the right clip is cued, how it is framed, or whether the file even loads. Turning "Restart playback" off is not a fix either: the video then plays in the background and has already moved on by the time you cut to it.

ReadyToCue keeps "Restart playback" **on**, and only puts the first frame on screen while the scene waits in the preview.

## What it does

| Feature | Details |
|---|---|
| **First frame in the preview** | Every video whose eye (visibility) is on in the Studio Mode **preview scene** shows its first frame — including videos inside nested scenes and groups. It updates as soon as you change the preview scene or toggle an eye. |
| **Only what you're looking at** | Videos that appear only in the multiview, or in other scenes, are not opened. Every first frame costs memory, so ReadyToCue opens only what is in the preview. |
| **Rewind on end** (optional) | When a clip ends, it goes back to its first frame and waits, instead of showing nothing. Works for live sources too, so the next play starts clean. |
| **Global settings** | Choose Loop, Restart playback, Hardware decoding, Show nothing when playback ends, Close file when inactive and Speed once, then apply them to every media source with one button. New media sources can get them automatically. |
| **Per-source settings** | Pick one video, see its current values, change them and apply. That video becomes *custom* and "Apply to all" will not touch it. |
| **Properties window edits are detected** | If you change a video in its own OBS Properties window, ReadyToCue notices and marks it custom automatically, so a later "Apply to all" does not overwrite your manual change. |
| **One-click revert** | The *Sources with custom settings* list shows every custom video and how it differs. Press ✕ to return it to the global settings. |
| **Live-safe** | "Apply to all" does not change Hardware decoding or Speed on a video that is on Program, because OBS would restart that video mid-show. |
| **English and Korean** | The script follows the OBS UI language: Korean if OBS is in Korean, English otherwise. |
| **Automatic updates** (optional) | New versions are downloaded in the background and used the next time OBS starts. Never while streaming or recording. [Details](#automatic-updates--what-it-does). |

## Quick start

1. Download **`readytocue-v<version>.zip`** from [Releases](https://github.com/studiodandance/readytocue/releases/latest). (The `.pack` and `manifest.txt` files are for the updater; you don't need them.)
2. Unzip it and move the `readytocue` folder somewhere it will stay.
   On macOS avoid iCloud folders (Desktop/Documents if they sync to iCloud) — OBS sometimes cannot open files there.
3. In OBS: **Tools → Scripts → +**, choose the top-level **`readytocue/readytocue.lua`**. Do not choose anything inside `core/`.
4. Turn on **Studio Mode** and put a scene with videos in the preview — their first frames appear.

![OBS Studio Mode with ReadyToCue: the cued clip's first frame in the preview while another clip is on Program](docs/images/studio-mode-with-readytocue.png)

The default settings match OBS's own defaults, so nothing about your existing videos changes until you press a button.

More detail: [docs/install.md](docs/install.md)

## Settings reference

The script panel (Tools → Scripts → readytocue.lua) has these groups, top to bottom.

### Global settings

| Setting | Default | What it does |
|---|---|---|
| Loop | off | Same as the OBS media source option. |
| Restart playback when source becomes active | on | Same as OBS. Keep it on so clips start from the beginning when they go live. The first-frame preview only works on videos with this on. |
| Use hardware decoding when available | off | Same as OBS. Decodes on the GPU — lower CPU use. See [measurements](#saving-cpu-gpu-and-memory--measurements). |
| Show nothing when playback ends | on | Same as OBS. |
| Close file when inactive | off | Same as OBS. Releases the file while the video is not in use — much lower memory with many clips. |
| Speed (%) | 100 | Same as OBS (1–200). |
| Apply these settings to newly added media sources | on | New media sources you add get the values above. Existing sources are not changed. |
| **Apply to all media sources** (button) | — | Writes the values above to every media source in the scene collection, **except custom sources**. Live sources keep their Hardware decoding and Speed (changing those restarts the video). The Result line says how many were checked, changed, kept and skipped. |

The defaults are OBS's own defaults, so pressing "Apply to all" right after installing changes nothing you have not changed yourself.

### Per-source settings

| Control | What it does |
|---|---|
| Source | Pick a media source. Custom sources are marked `✱ custom`. The six values below then show that video's current settings. |
| Six values | The same options as in Global settings, for this one video. |
| **Apply to this source** (button) | Writes the values to that video. If they differ from the global settings it becomes custom; if they match, it stops being custom. |

### Sources with custom settings

One button per custom video: `✕ name — differences` (for example `✕ Intro — Loop on · Speed 120%`). Press it to return that video to the global settings and remove it from the list.

### Preview

| Setting | Default | What it does |
|---|---|---|
| Show the first frame before going live (Studio Mode preview scene) | on | The main feature. Only for videos with "Restart playback when source becomes active" on. |
| When playback ends, go back to the first frame and wait | off | Finished clips wait on their first frame. Does not apply to looping clips (they never end). |
| **Show first frames again now** (button) | — | Re-shows the first frame for every video in the preview scene — useful after replacing a file. |

### Updates

Current version, status, **Check version**, **Update**, **Automatic updates** (default on), **Roll back (on next start)**. **Check version** looks for a newer release; if there is one, **Update** turns on and downloads it (it takes effect the next time OBS starts). With automatic updates on, ReadyToCue checks in the background the first time you open the script's settings after starting OBS, so **Check version** then shows the result right away. (OBS doesn't refresh a script's settings window by itself; with automatic updates off, press **Check version** once more after a moment to see the result.) See [Automatic updates](#automatic-updates--what-it-does).

### Bottom of the panel

- **Result** — what the last action did.
- **Refresh lists** (at the top of the custom list) — OBS doesn't redraw a script's window by itself, so changes made elsewhere (a video's Properties window, adding, removing or renaming sources) show up when you change anything in this window — any checkbox, the Source dropdown or any button — or press **Refresh lists**.

### Hotkeys

In **Settings → Hotkeys**:

- `ReadyToCue: Apply global settings to all media sources` (custom sources are skipped)
- `ReadyToCue: Show first frames again`

## Recommended setup for shows with many clips

A starting point for a show with dozens of clips on one computer:

1. Global settings: **Restart playback on**, **Use hardware decoding on**, **Close file when inactive on**, Loop as your show needs.
2. Press **Apply to all media sources**.
3. Keep **Show the first frame before going live** on, and work in Studio Mode.
4. Leave background loops (for example a looping backdrop video) as custom sources with Loop on and Close file when inactive off, so they never stutter.

Check on your own computer before a live show: open **Docks → Stats** in OBS and compare CPU and memory before and after.

## Saving CPU, GPU and memory — measurements

Measured on a Mac with OBS 33 and 1080p H.264 clips. Memory was read with `footprint` (RSS varies too much between runs to be useful).

| Setting | Result |
|---|---|
| Use hardware decoding when available | 6 clips playing at once: CPU **74% → 42%**, memory **580 MB → 338 MB** |
| Close file when inactive | OBS keeps every media file in the collection open by default — about **70 MB per 1080p clip**, with or without ReadyToCue. With 100 clips: **7.1 GB → 0.2 GB**. Time to cut to a clip was the same (median **65 ms**) |
| First frame in the preview | About **10–20 MB** per video shown in the preview. Stopping the video does not give this back, which is why ReadyToCue opens only preview-scene videos |
| ReadyToCue's own checks | About **+1.4 percentage points** of CPU with 100 videos in the collection |

These come from one computer. Windows results will be added when measured.

## How the first frame works

For each visible video in the preview scene that is idle (not playing, not live, a local file, "Restart playback" on), ReadyToCue:

1. starts playback,
2. pauses it,
3. seeks to 0 — so the first frame is decoded and drawn, and nothing moves on.

When you transition, OBS sees the source become active and restarts it from the beginning as it always does. If a file cannot be opened, ReadyToCue stops after three quick attempts and tries again only after the source has been live or has left the preview, so a broken file never makes it loop.

Network streams (sources with "Local File" off) are not touched.

## Automatic updates — what it does

Automatic updates are **on by default**. Turn them off with **Automatic updates** in the script's **Updates** group.

- **When:** one minute after OBS starts, then every 6 hours. Never while streaming or recording.
- **Where:** it downloads `https://github.com/studiodandance/readytocue/releases/latest/download/manifest.txt` with the system `curl`. It only talks to `github.com` and the GitHub download servers it redirects to.
- **What is sent:** a plain HTTP request. No settings, file names, scene names or usage data.
- **What it checks:** the manifest lists every file with its size and SHA-256. The download is unpacked into the install folder's `update/` folder only if every check passes.
- **When it switches:** the new version is used the **next time OBS starts**. Nothing changes in the middle of a session.
- **If it fails:** if the new version fails to start or throws an error, the next start goes back to the previous version automatically, and that version is not offered again.
- **Checking by hand:** **Check version** only checks; it doesn't download even when automatic updates are on. Press **Update** to download. With automatic updates on, the first time you open the script's settings after starting OBS it also checks once in the background; with them off, nothing is checked until you press **Check version**.
- **By hand:** **Roll back (on next start)** returns to the previous version. An empty file named `disable` in `update/` always starts the bundled `core/` version.
- **Honest limit:** SHA-256 protects against broken downloads, not against someone taking over this GitHub repository. If that matters to you, turn automatic updates off and update by hand from Releases.

Install folder layout:

```
readytocue/
├── readytocue.lua   ← the file you add in OBS (a small loader)
├── core/            ← the version that came in the zip
├── update/          ← created by the updater: downloaded versions and state
└── README.md, README.ko.md, LICENSE
```

## Known limitations

- **Studio Mode only.** Outside Studio Mode there is no preview scene, so no first frames are shown. Global and per-source settings work in both modes.
- **Custom is per video, not per option.** If you change one option of a video in its Properties window, the whole video becomes custom and stops following the global settings. Press ✕ to make it follow them again.
- **The window doesn't redraw by itself.** After changing videos elsewhere, touch anything in the ReadyToCue window or press **Refresh lists** to see the up-to-date lists. Closing and reopening the Scripts window does not redraw it (OBS only hides it). The custom mark is stored with the source itself, so renaming never loses it.
- **Memory used by first frames is not returned** until the video file is closed (for example by "Close file when inactive" after the video has been live).
- **Linux is not tested yet.**

## FAQ and troubleshooting

**The preview is still empty.**
Check that Studio Mode is on, the video's eye is on, the source uses a local file, and "Restart playback when source becomes active" is on for that video. Then press **Show first frames again now**. If it is still empty, look at **Tools → Scripts → Script Log** for `[ReadyToCue]` lines.

**The video starts in the middle when I go live.**
That video has "Restart playback when source becomes active" off. Turn it on (globally or for that video).

**"Apply to all" did not change one video.**
It is a custom source (`✱ custom` in the Source list, and listed under *Sources with custom settings*), or it was live and the change was Hardware decoding or Speed. The Result line tells you which.

**I changed a video in its Properties window and now it is in the custom list.**
That is on purpose, so your manual change is not overwritten. Press ✕ to return it to the global settings.

**Can I use it without automatic updates?**
Yes. Turn **Automatic updates** off. Everything else works the same.

**How do I uninstall?**
Tools → Scripts → select `readytocue.lua` → **−**, then delete the folder. Values already written to your videos stay in their OBS properties.

## Compatibility

- OBS **30 or later**, 64-bit.
- Automatically tested on macOS (OBS 33.0.1) and Windows 10 (OBS 32.0.0, 32.1.2, 32.2.2, 33.0.1).
- Linux: not tested yet. Reports welcome.
- Automatic updates need `curl` (included in macOS and Windows 10/11).

## Upgrading from obs-media-manager 1.0.0

This project was called *obs-media-manager* in its first release. Version 1.0.0 cannot update itself to ReadyToCue because the file names changed. Remove the old script in **Tools → Scripts**, delete its folder, and install ReadyToCue as above.

## For developers

| Path | What it is |
|---|---|
| `obs/` | The script (becomes `core/` in the zip). Entry point: `readytocue.lua`. All UI text is in `rtc_i18n.lua` |
| `obs/rtc_prime.lua` | First frame and rewind-on-end |
| `obs/rtc_sources.lua`, `obs/rtc_rows.lua` | Global and per-source settings, the custom list |
| `obs/rtc_upd*.lua`, `obs/rtc_fs.lua` | Updater (manifest, download, SHA-256, unpack, roll back) |
| `obs/stub/readytocue.lua` | The loader at the top of the install folder. Picks `core/` or a downloaded version and falls back if it fails |
| `tools/release.py` | Builds the install zip, the update pack and `manifest.txt` (format: `tools/pack_manifest.py`) |
| `tests/` | Unit tests (LuaJIT with a fake `obslua`) and end-to-end tests that drive a real OBS over obs-websocket |

```sh
luajit tests/lua/test_individual.lua obs tests/lua   # unit tests (also run by pytest)
python3 -m pytest -q tests
python3 tests/e2e_obs.py script                       # real OBS, needs obs-websocket
python3 tests/e2e_update.py
python3 tools/release.py                              # dist/v<version>/
```

To release: bump `obs/rtc_version.lua` and the top entry of `CHANGELOG.md` together, run `tools/release.py`, and upload the three files in `dist/v<version>/` to a GitHub release `v<version>` marked as latest.

Bug reports and suggestions are welcome as [issues](https://github.com/studiodandance/readytocue/issues). They are most useful with the OBS version, OS, and the `[ReadyToCue]` / `[rtc-upd]` lines from the script log. The source is public so you can see what the script does; the license does not allow modified copies (see below). For another language or a custom version, contact studiodandance@gmail.com.

## Copyright and license

**ReadyToCue © 2026 studio dandance** (studiodandance@gmail.com). **All rights reserved.** Every source file carries this notice.

ReadyToCue is **free to use, but it is not open source.** Under the [ReadyToCue License](LICENSE) ([한국어 번역](LICENSE.ko.md)):

| You may | You may not (without written permission) |
|---|---|
| Download it from this repository and use it, unmodified, on any number of your computers | Modify it or make derivative works |
| Use it for personal, non-profit and **commercial** shows — broadcasts, live commerce, streams, recordings | Copy it to others, re-upload, mirror or bundle it (scene collections, installers, script packs) |
| Keep backup copies for yourself | Sell it, charge for it, or include it in a paid product or service |
| Share a link to this repository | Remove or change the copyright notice, or use the ReadyToCue / studio dandance names and logo |

For anything beyond this, contact studiodandance@gmail.com.
