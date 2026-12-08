-- ReadyToCue — https://github.com/studiodandance/readytocue
-- Copyright (c) 2026 studio dandance (studiodandance@gmail.com). All rights reserved.
-- License: ReadyToCue License (LICENSE) — 무료 사용만 허락, 수정·재배포·판매 금지. 이 표기를 지우지 말 것.
-- rtc_i18n.lua — 화면 문구(영어 기본, OBS 언어가 한국어면 한국어). 문구는 이 파일에만 둔다(SSOT)
-- 로그·업데이트 기술 오류 사유는 영어 한 가지(지원·검색용). 이 표는 속성 창·결과 칸·단축키·업데이트 묶음에 보이는 글만.
-- 사용: local T = require("rtc_i18n"); T.t("key", ...) — 인자가 있으면 string.format. 두 언어의 %자리 수·순서는 tests/lua/test_individual.lua 가 확인
local M = {}

local STRINGS = {
  en = {
    -- 전체 설정
    grp_defaults = "Global settings",
    auto_new = "Apply these settings to newly added media sources",
    auto_new_desc = "Existing sources are not changed. Use the button below for them.",
    apply_all = "Apply to all media sources (custom sources are kept)",
    apply_all_desc = "Sources set under 'Per-source settings' are skipped. To return one to the global settings, press ✕ under 'Sources with custom settings'.",
    apply_result = "Checked %d media sources and changed %d.",
    apply_kept = " Kept %d source(s) with custom settings.",
    apply_skipped = " Skipped %d hardware decoding/speed change(s) on live sources because they would restart playback.",
    -- 미디어 소스 항목(OBS obs-ffmpeg en-US.ini 와 같은 이름) · 목록에 쓰는 짧은 이름
    label_looping = "Loop",
    label_restart_on_activate = "Restart playback when source becomes active",
    label_hw_decode = "Use hardware decoding when available",
    label_clear_on_media_end = "Show nothing when playback ends",
    label_close_when_inactive = "Close file when inactive",
    short_looping = "Loop",
    short_restart_on_activate = "Restart on activate",
    short_hw_decode = "Hardware decoding",
    short_clear_on_media_end = "Clear on end",
    short_close_when_inactive = "Close when inactive",
    speed_label = "Speed (%)",
    speed_short = "Speed",
    on = "on",
    off = "off",
    -- 개별 설정 · 개별 지정된 소스
    grp_individual = "Per-source settings",
    source_label = "Source",
    apply_this = "Apply to this source",
    ind_mark = "  ✱ custom",
    grp_list = "Sources with custom settings",
    list_label = "List",
    list_hint = "Sources you change in their Properties window are added here too. OBS doesn't redraw this window by itself: it updates when you change anything here, or press 'Refresh lists'.",
    list_none = "None",
    list_count = "%d — press ✕ to return a source to the global settings.",
    same_as_global = "same as global",
    no_source = "No media source selected. Try 'Refresh lists'.",
    not_found = "Could not find that source. Try 'Refresh lists'.",
    applied = "Applied per-source settings to '%s' (%s).",
    unmark_same = "'%s' matches the global settings, so it is no longer custom.",
    still_differs = "'%s' still differs from the global settings (%s).",
    reverted = "Returned '%s' to the global settings.",
    skipped_note = " Skipped %d hardware decoding/speed change(s) because the source is live (they would restart playback). Press again after it leaves Program.",
    props_marked = "'%s' was changed in its Properties window and is now a custom source (%s).",
    props_unmarked = "'%s' now matches the global settings after a Properties change, so it is no longer custom.",
    -- 미리보기
    grp_preview = "Preview",
    first_frame = "Show the first frame before going live (Studio Mode preview scene)",
    first_frame_desc = "Only for sources with 'Restart playback when source becomes active' on. When the scene goes live, the video plays from the start as usual.",
    rewind = "When playback ends, go back to the first frame and wait",
    rewind_desc = "Live sources also stop on their first frame when they end, ready to play again. Looping sources never end, so this does not apply to them.",
    prime_all_btn = "Show first frames again now",
    prime_all = "Showing the first frame again for %d media source(s) in the preview scene.",
    -- 맨 아래 · 단축키 · 설명
    status_label = "Result",
    status_idle = "Idle",
    refresh = "Refresh lists (per-source list and custom sources)",
    hotkey_apply_all = "ReadyToCue: Apply global settings to all media sources",
    hotkey_prime_all = "ReadyToCue: Show first frames again",
    description = [[<b>ReadyToCue</b><br>
Shows the first frame of video (media) sources in the Studio Mode preview before they go live, and changes their settings
(loop, restart, hardware decoding, clear on end, close when inactive, speed) for all sources at once (Global settings) or per source (Per-source settings).<br>
Sources set per source, or changed in their own Properties window, are skipped by 'Apply to all media sources'.
Press ✕ under 'Sources with custom settings' to return one to the global settings.<br>
After adding, removing or renaming sources, press 'Refresh lists'.<br><small>© 2026 studio dandance · All rights reserved · Free to use; do not modify, redistribute or sell · <a href="https://github.com/studiodandance/readytocue">github.com/studiodandance/readytocue</a></small>]],
    -- 업데이트 묶음
    upd_group = "Updates",
    upd_current_label = "Current version",
    upd_status_label = "Status",
    upd_hint_label = "Note",
    upd_press = "Update",
    upd_check = "Check version",
    upd_rollback = "Roll back (on next start)",
    upd_auto = "Automatic updates (download new versions and switch on the next OBS start)",
    upd_current = "Current version: v%s%s",
    upd_factory = " (bundled)",
    upd_core_label = "bundled version",
    upd_idle = "Not checked yet — press 'Check version'",
    upd_first_start = "Switched to v%s — if something is wrong, use 'Roll back'",
    upd_rolled = "Will return to %s on the next start",
    upd_rolled_failed = "Could not roll back",
    upd_already_core = "Already on the bundled version — nothing to roll back to",
    upd_busy_ui = "Can't change this while downloading. Try again when it finishes",
    upd_hint = "'Update' turns on when a newer version is found. Nothing is downloaded while streaming or recording. A downloaded version takes effect after OBS restarts, and if it fails it rolls back automatically. This window does not refresh by itself — press 'Check version' to see the latest result.",
    upd_checking = "Checking for a new version… press 'Check version' again in a moment to see the result",
    upd_downloading = "Downloading the new version… when it's done, restart OBS to switch to it",
    upd_unpacking = "Unpacking and verifying the new version…",
    upd_internal = "internal error",
    upd_no_offer = "No new version — ",
    upd_failed = "Update failed — ",
    upd_working = "Already in progress",
    upd_applied = "Restart OBS to switch to v%s",
    upd_unloaded = "The script was unloaded",
    upd_refuse = "Can't update while streaming or recording. Try again when it ends",
    upd_stopped = "Stopped downloading because streaming or recording started. Try again when it ends",
    upd_none_yet = "Nothing to download — press 'Check version' first",
    upd_offer = "New version v%s (%s) available — press 'Update'. Changes: %s",
    upd_latest = "You have the latest version (v%s)",
    upd_notice = "New version v%s ready — it takes effect the next time OBS starts",
    upd_why_bad = "this version failed before",
    upd_why_skip = "this version was skipped",
    upd_why_min_obs = "needs OBS %s or later",
    upd_why_min_stub = "needs a newer installer (stub %s) — please reinstall",
  },
  ko = {
    grp_defaults = "전체 설정",
    auto_new = "새로 추가하는 미디어 소스에 이 설정을 자동으로 적용",
    auto_new_desc = "이미 있는 소스는 바꾸지 않습니다. 이미 있는 소스는 아래 버튼으로 적용하세요.",
    apply_all = "모든 미디어 소스에 적용 (개별 지정 소스는 그대로)",
    apply_all_desc = "아래 '개별 설정'으로 따로 정한 소스는 건너뜁니다. 되돌리려면 '개별 지정된 소스'에서 ✕ 를 누르세요.",
    apply_result = "전체 미디어 %d개 중 %d개를 바꿨습니다.",
    apply_kept = " 개별 지정 %d개는 그대로 두었습니다.",
    apply_skipped = " 송출 중인 소스의 하드웨어 디코딩·속도 %d건은 재생이 처음부터 다시 시작돼서 건너뛰었습니다.",
    label_looping = "루프 반복",
    label_restart_on_activate = "소스가 활성화되면 재생을 다시 시작",
    label_hw_decode = "가능한 경우 하드웨어 디코딩 사용",
    label_clear_on_media_end = "재생이 끝나면 아무 것도 표시하지 않기",
    label_close_when_inactive = "비활성화 상태일 때 파일 닫기",
    short_looping = "루프",
    short_restart_on_activate = "활성화 시 재시작",
    short_hw_decode = "하드웨어 디코딩",
    short_clear_on_media_end = "끝나면 비우기",
    short_close_when_inactive = "비활성 시 파일 닫기",
    speed_label = "속도 (%)",
    speed_short = "속도",
    on = "켬",
    off = "끔",
    grp_individual = "개별 설정",
    source_label = "소스",
    apply_this = "이 소스에 적용",
    ind_mark = "  ✱ 개별",
    grp_list = "개별 지정된 소스",
    list_label = "목록",
    list_hint = "소스 속성 창에서 바꾼 소스도 여기에 들어옵니다. OBS 가 이 창을 저절로 다시 그리지 않으니, 이 창에서 아무 칸이나 바꾸거나 '목록 새로고침'을 누르면 보입니다.",
    list_none = "없음",
    list_count = "%d개 — ✕ 를 누르면 전체 설정으로 돌아갑니다.",
    same_as_global = "전체 설정과 같음",
    no_source = "고른 미디어 소스가 없습니다. '목록 새로고침'을 눌러 보세요.",
    not_found = "그 소스를 찾지 못했습니다. '목록 새로고침'을 눌러 보세요.",
    applied = "'%s'에 개별 설정을 적용했습니다(%s).",
    unmark_same = "'%s'은(는) 전체 설정과 같아 개별 지정을 풀었습니다.",
    still_differs = "'%s'은(는) 아직 전체 설정과 다릅니다(%s).",
    reverted = "'%s'을(를) 전체 설정으로 되돌렸습니다.",
    skipped_note = " 송출 중이라 하드웨어 디코딩·속도 %d건은 건너뛰었습니다(바꾸면 처음부터 다시 재생). 송출에서 내린 뒤 다시 누르세요.",
    props_marked = "'%s'을(를) 속성 창에서 바꿔 개별 지정했습니다(%s).",
    props_unmarked = "'%s'이(가) 속성 창에서 전체 설정과 같아져 개별 지정을 풀었습니다.",
    grp_preview = "미리보기",
    first_frame = "송출 전에도 첫 화면 보이기 (스튜디오 모드 미리보기 장면)",
    first_frame_desc = "'소스가 활성화되면 재생을 다시 시작'이 켜진 소스만 해당합니다. 송출로 넘어가면 원래대로 처음부터 재생됩니다.",
    rewind = "재생이 끝나면 첫 화면으로 돌아가 멈추기",
    rewind_desc = "송출 중인 소스도 끝나면 첫 화면에서 멈춰 다음 재생을 기다립니다. 루프 반복 소스는 끝나지 않으므로 해당 없음.",
    prime_all_btn = "첫 화면 지금 다시 띄우기",
    prime_all = "미리보기 장면의 미디어 %d개에 첫 화면을 다시 띄웁니다.",
    status_label = "결과",
    status_idle = "대기 중",
    refresh = "목록 새로고침 (개별 설정 소스 목록·개별 지정된 소스)",
    hotkey_apply_all = "ReadyToCue: 모든 미디어 소스에 전체 설정 적용",
    hotkey_prime_all = "ReadyToCue: 첫 화면 다시 띄우기",
    description = [[<b>ReadyToCue</b><br>
스튜디오 모드 미리보기에서 송출 전에도 영상(미디어) 소스의 첫 화면을 보여 주고,
루프 반복·재시작·하드웨어 디코딩·끝나면 비우기·파일 닫기·속도를 한꺼번에(전체 설정) 또는 소스마다(개별 설정) 바꿉니다.<br>
개별로 정한 소스와 속성 창에서 직접 바꾼 소스는 '모든 미디어 소스에 적용'이 건너뛰고, '개별 지정된 소스'의 ✕ 로 전체 설정에 되돌립니다.<br>
소스를 추가·삭제·이름 변경했으면 '목록 새로고침'을 누르세요.<br><small>© 2026 studio dandance · 모든 권리 보유 · 무료 사용, 수정·재배포·판매 금지 · <a href="https://github.com/studiodandance/readytocue">github.com/studiodandance/readytocue</a></small>]],
    upd_group = "업데이트",
    upd_current_label = "현재 판",
    upd_status_label = "상태",
    upd_hint_label = "안내",
    upd_press = "업데이트",
    upd_check = "버전 확인",
    upd_rollback = "이전 판으로 (다음 시작 때)",
    upd_auto = "자동 업데이트 (새 판을 받아 두고 다음에 OBS 를 켤 때 바꿈)",
    upd_current = "현재 판: v%s%s",
    upd_factory = " (공장 판)",
    upd_core_label = "공장 판",
    upd_idle = "아직 새 판을 확인하지 않았습니다 — '버전 확인'을 눌러 보세요",
    upd_first_start = "새 판 v%s 로 바뀌었습니다 — 문제가 있으면 '이전 판으로'",
    upd_rolled = "다음 시작 때 %s 로 돌아갑니다",
    upd_rolled_failed = "이전 판으로 돌리지 못했습니다",
    upd_already_core = "이미 공장 판입니다 — 돌아갈 판이 없습니다",
    upd_busy_ui = "받는 중에는 바꿀 수 없습니다. 끝난 뒤 다시 눌러 주세요",
    upd_hint = "새 판이 있으면 '업데이트'가 켜집니다. 방송·녹화 중에는 받지 않습니다. 받은 새 판은 OBS 를 다시 켜야 바뀌고, 새 판이 오류를 내면 이전 판으로 돌아갑니다. 이 창은 저절로 바뀌지 않으니 최신 결과는 '버전 확인'을 누르면 보입니다.",
    upd_checking = "새 판을 확인하는 중… 잠시 뒤 '버전 확인'을 다시 누르면 결과가 보입니다",
    upd_downloading = "새 판을 받는 중… 다 받은 뒤 OBS 를 다시 켜면 새 판으로 바뀝니다",
    upd_unpacking = "새 판을 풀어 검사하는 중…",
    upd_internal = "내부 오류",
    upd_no_offer = "새 판 없음 — ",
    upd_failed = "업데이트 실패 — ",
    upd_working = "이미 진행 중입니다",
    upd_applied = "OBS 를 다시 켜면 v%s 로 바뀝니다",
    upd_unloaded = "스크립트가 내려갔습니다",
    upd_refuse = "방송·녹화 중에는 업데이트할 수 없습니다. 끝난 뒤 눌러 주세요",
    upd_stopped = "방송이 시작되어 받기를 멈췄습니다. 끝난 뒤 다시 눌러 주세요",
    upd_none_yet = "받을 새 판이 없습니다 — '버전 확인'을 먼저 누르세요",
    upd_offer = "새 판 v%s (%s) 있습니다 — '업데이트'를 누르세요. 바뀐 점: %s",
    upd_latest = "최신 판입니다 (v%s)",
    upd_notice = "새 판 v%s 있음 — 다음에 OBS 를 켜면 바뀝니다",
    upd_why_bad = "문제가 있었던 판입니다",
    upd_why_skip = "건너뛰기로 한 판입니다",
    upd_why_min_obs = "OBS %s 이상이 필요합니다",
    upd_why_min_stub = "새 설치 파일(스텁 %s 판 이상)이 필요합니다 — 다시 설치해 주세요",
  },
}
M.STRINGS = STRINGS   -- 시험이 두 언어의 키·%자리를 맞춰 본다

local lang = "en"

-- OBS 언어(예: ko-KR)로 고른다. 한국어 말고는 영어
function M.set_locale(locale)
  lang = (type(locale) == "string" and locale:sub(1, 2) == "ko") and "ko" or "en"
end

function M.lang() return lang end

-- 키가 없으면 영어, 영어에도 없으면 키 그대로(빠진 문구가 화면에서 바로 보이게)
function M.t(key, ...)
  local text = STRINGS[lang][key] or STRINGS.en[key] or key
  if select("#", ...) > 0 then return string.format(text, ...) end
  return text
end

local obs = rawget(_G, "obslua")
if obs ~= nil and obs.obs_get_locale ~= nil then M.set_locale(obs.obs_get_locale()) end

return M
