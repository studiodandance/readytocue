# Changelog — ReadyToCue

© 2026 studio dandance · All rights reserved · [ReadyToCue License](LICENSE)

Add each new version at the top as `## <version> — <YYYY-MM-DD>`. Up to three `- ` lines (80 characters each) are shown in OBS as the update note.
한국어: 각 판의 설명은 GitHub 릴리스 노트에 영어·한국어로 함께 적습니다.

## 1.2.4 — 2026-12-08
- Fix: "Update" now turns on as soon as a new version is found
- Custom list updates when you touch anything in the window
- "Refresh lists" moved to the top of the custom list

## 1.2.3 — 2026-12-08
- "Check version" now shows the result right away (checked when you open it)
- Fix: pressing it again no longer starts over at "Checking…"
- While downloading, the status says to restart OBS afterwards

## 1.2.2 — 2026-12-08
- Updates: "Check version" button; "Update" turns on only if a newer one exists
- "Check version" only checks; automatic checks still download on their own
- Status line now says "You have the latest version" when up to date

## 1.2.1 — 2026-12-08
- Fix: with "Close file when inactive" on, the preview could stay blank
- Fix: such videos could also stop mid-clip instead of on the first frame
- Waits for OBS to reopen the file before pausing on the first frame

## 1.2.0 — 2026-12-08
- Preview no longer plays briefly before stopping on the first frame
- No black frame on cut: the first frame covers OBS's restart blank
- Checks the preview every frame (33 ms) instead of every 100 ms

## 1.1.0 — 2026-12-05
- Renamed to ReadyToCue; English and Korean UI (follows the OBS language)
- Per-source settings; Properties window edits are detected; ✕ to revert
- First frame only for preview-scene videos (multiview-only ones stay closed)

## 1.0.0 — 2026-12-03
- Apply media source settings to all sources at once (as obs-media-manager)
- Show the first frame in the Studio Mode preview; rewind to it on end
- Automatic updates (downloaded now, applied on the next OBS start)
