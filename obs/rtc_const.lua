-- ReadyToCue — https://github.com/studiodandance/readytocue
-- Copyright (c) 2026 studio dandance (studiodandance@gmail.com). All rights reserved.
-- License: ReadyToCue License (LICENSE) — 무료 사용만 허락, 수정·재배포·판매 금지. 이 표기를 지우지 말 것.
-- rtc_const.lua — ReadyToCue 의 상수(설정 키·시간표). 다른 모듈은 이 값만 참조한다. 화면 문구는 rtc_i18n
local M = {}

M.SOURCE_ID = "ffmpeg_source"

-- OBS 미디어 소스 설정 키와 OBS 기본값(obs-ffmpeg-source.c get_defaults). 항목 이름은 rtc_i18n 의 label_<키>·short_<키>
M.BOOL_OPTIONS = {
  { key = "looping", default = false },
  { key = "restart_on_activate", default = true },
  { key = "hw_decode", default = false },
  { key = "clear_on_media_end", default = true },
  { key = "close_when_inactive", default = false },
}
M.SPEED_KEY = "speed_percent"
M.SPEED_DEFAULT = 100
M.SPEED_MIN = 1
M.SPEED_MAX = 200
M.KEY_RESTART_ON_ACTIVATE = "restart_on_activate"
M.KEY_IS_LOCAL_FILE = "is_local_file"
M.KEY_LOCAL_FILE = "local_file"
-- 이 값이 바뀌면 OBS 가 재생을 처음부터 다시 연다(ffmpeg_source_update) → 송출 중 소스에 일괄 적용할 때는 건너뛴다
M.RESTARTING_KEYS = { hw_decode = true, [M.SPEED_KEY] = true }

-- 스크립트 설정 키
M.K_DEFAULT_PREFIX = "def_"
M.K_AUTO_NEW = "auto_new"
M.K_FIRST_FRAME = "first_frame"
M.K_REWIND_ON_END = "rewind_on_end"
M.K_STATUS = "status"
M.K_IND_PREFIX = "ind_"                 -- 개별 설정 칸의 값(ind_looping 등)
M.K_IND_SOURCE = "ind_source"           -- 개별 설정 칸에서 고른 소스 uuid
M.LIST_PREFIX = "indlist_"              -- 개별 지정 목록의 ✕ 버튼(indlist_1, indlist_2 …)
M.K_LIST_INFO = "indlist_info"
M.K_LIST_HINT = "indlist_hint"          -- '개별 지정된 소스' 맨 위 안내(목록이 저절로 바뀌지 않는다는 것)
M.K_REFRESH = "refresh_rows"            -- '목록 새로고침' 버튼(이름 그대로: 옛 판과 같게)
M.K_LIST_GROUP = "grp_indlist"          -- '개별 지정된 소스' 묶음('개별 설정' 바로 아래)
-- 개별 지정 표시 = 소스의 비공개 설정(장면 모음에 같이 저장, 이름을 바꿔도 따라감). '모든 미디어 소스에 적용'이 건너뛴다
M.PRIVATE_INDIVIDUAL = "rtc_individual"
M.LIST_SEPARATOR = " · "

-- 단축키 이름(설정 > 단축키, obs-websocket TriggerHotkeyByName)
M.HOTKEY_APPLY_ALL = "readytocue.apply_all"
M.HOTKEY_PRIME_ALL = "readytocue.prime_all"

-- 첫 화면 띄우기 점검 간격(ms). 처음 여는 파일은 재생 스레드가 뜨면서 일시정지를 풀어 버리므로(media.c mp_media_reset)
-- 1프레임(33ms)마다 커서를 보고 움직이면 바로 다시 멈춘다. 미리보기 장면 찾기는 SCAN_EVERY_TICKS 틱마다(약 0.3초)
M.TICK_MS = 33
M.SCAN_EVERY_TICKS = 9
M.PRIME_WATCH_MS = 1000     -- 첫 화면을 띄운 뒤 이 시간 동안 매 점검마다 재생되는지 본다
M.PRIME_OPEN_WAIT_MS = 3000 -- 띄운 뒤 파일이 열려 일시정지 상태가 될 때까지 기다리는 최대 시간('비활성 시 파일 닫기'면 보일 때마다 다시 연다)
M.PRIME_PLAYING_MS = 60     -- 커서가 이보다 크고 늘고 있으면 재생 중(멈춘 뒤 커서는 0~2프레임 사이에서 흔들림)
M.PRIME_SETTLE_CHECKS = 1   -- 다시 멈춘 뒤 커서가 이만큼 연속 작으면 0초 화면이 잡힌 것 → 쌓인 프레임 비우기
M.PRIME_COOLDOWN_MS = 1500
M.PRIME_MAX_FAILS = 3
M.NS_PER_MS = 1000000

M.REASON_PREVIEW = "preview"
M.REASON_REWIND = "rewind"

M.LOG_PREFIX = "[ReadyToCue] "

return M
