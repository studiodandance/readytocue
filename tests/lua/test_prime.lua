-- ReadyToCue — https://github.com/studiodandance/readytocue
-- Copyright (c) 2026 studio dandance (studiodandance@gmail.com). All rights reserved.
-- License: ReadyToCue License (LICENSE) — 무료 사용만 허락, 수정·재배포·판매 금지. 이 표기를 지우지 말 것.
-- test_prime.lua — 첫 화면 띄우기(잠깐 재생되면 바로 다시 멈춤·쌓인 프레임 비우기)와 컷 검은 프레임 덮기를 가짜 OBS 로 확인
-- 실행: luajit tests/lua/test_prime.lua <저장소 obs 폴더> <tests/lua 폴더>
package.path = arg[1] .. "/?.lua;" .. arg[2] .. "/?.lua;" .. package.path
obslua = require("fake_obs")   -- 모듈들이 불러올 때 obslua 를 읽으므로 먼저
local obs = obslua
local C = require("rtc_const")
local P = require("rtc_prime")

local passed, failed = 0, 0
local function check(name, ok, detail)
  if ok then passed = passed + 1 else failed = failed + 1 end
  print((ok and "PASS  " or "FAIL  ") .. name .. (detail and ("  " .. tostring(detail)) or ""))
end

-- ---------- 시간 ----------
local now_ms = 0
obs.os_gettime_ns = function() return now_ms * C.NS_PER_MS end

-- ---------- 미디어 재생 흉내: 상태·커서·화면 폭·부른 함수 기록 ----------
obs.OBS_MEDIA_STATE_NONE, obs.OBS_MEDIA_STATE_PLAYING, obs.OBS_MEDIA_STATE_PAUSED = 0, 1, 4
obs.OBS_MEDIA_STATE_STOPPED, obs.OBS_MEDIA_STATE_ENDED = 5, 6

local function media(name, uuid)
  local s = obs.add_source(name, uuid)
  obs.obs_data_set_bool(s.settings, C.KEY_IS_LOCAL_FILE, true)
  obs.obs_data_set_string(s.settings, C.KEY_LOCAL_FILE, "C:/clip/" .. name .. ".mp4")
  obs.obs_data_set_bool(s.settings, C.KEY_RESTART_ON_ACTIVATE, true)
  s.state, s.time, s.width, s.showing = obs.OBS_MEDIA_STATE_NONE, 0, 1920, true
  s.calls, s.handlers = {}, {}
  return s
end
local function count(s, what)
  local n = 0
  for _, c in ipairs(s.calls) do if c == what then n = n + 1 end end
  return n
end
local function record(s, what) table.insert(s.calls, what) end

obs.obs_source_showing = function(s) return s.showing end
obs.obs_source_media_get_state = function(s) return s.state end
obs.obs_source_media_get_time = function(s) return s.time end
obs.obs_source_media_restart = function(s) record(s, "restart"); s.state, s.time = obs.OBS_MEDIA_STATE_PLAYING, 0 end
obs.obs_source_media_play_pause = function(s, pause)
  record(s, "pause")
  s.state = pause and obs.OBS_MEDIA_STATE_PAUSED or obs.OBS_MEDIA_STATE_PLAYING
end
obs.obs_source_media_set_time = function(s, t) record(s, "seek"); s.time = t end
obs.obs_source_output_video = function(s, frame) record(s, frame == nil and "flush" or "frame"); s.width = 0 end
obs.obs_source_show_preloaded_video = function(s) record(s, "show_preloaded"); s.width = 1920 end
obs.obs_source_get_width = function(s) return s.width end

-- 소스별 신호: 연결 횟수를 세고, emit 으로 부른다
obs.obs_source_get_signal_handler = function(s) return s end
obs.signal_handler_connect = function(s, signal, fn)
  s.handlers[signal] = s.handlers[signal] or {}
  table.insert(s.handlers[signal], fn)
end
obs.calldata_source = function(cd) return cd.source end
local function emit(s, signal)
  for _, fn in ipairs(s.handlers[signal] or {}) do fn({ source = s }) end
end

-- ---------- 미리보기 장면(장면 하나에 항목 목록) ----------
local preview = { name = "SB", uuid = "uuid-scene", items = {} }
obs.obs_frontend_get_current_preview_scene = function() return preview end
obs.obs_scene_from_source = function(s) return s.items and s or nil end
obs.obs_group_from_source = function() return nil end
obs.obs_scene_enum_items = function(scene) return scene.items end
obs.obs_sceneitem_visible = function() return true end
obs.obs_sceneitem_get_source = function(item) return item end
obs.sceneitem_list_release = function() end

local cfg = obs.new_data()
obs.obs_data_set_bool(cfg, C.K_FIRST_FRAME, true)
obs.obs_data_set_bool(cfg, C.K_REWIND_ON_END, true)

-- 틱을 한 번 돌린다(시간도 TICK_MS 만큼 간다)
local function tick(before)
  now_ms = now_ms + C.TICK_MS
  if before then before() end
  P.tick(cfg)
end
local function has_log(text)
  for _, line in ipairs(obs.logs) do if line:find(text, 1, true) then return true end end
  return false
end

-- 1) 보통 경우: 띄운 뒤 그대로 멈춰 있으면 쌓인 프레임을 비우지 않고 PRIME_WATCH_MS 뒤 끝난다
local A = media("A", "uuid-a")
preview.items = { A }
P.scan_now(cfg)
check("미리보기에 올리면 처음부터 멈춤", count(A, "restart") == 1 and A.state == obs.OBS_MEDIA_STATE_PAUSED and A.time == 0)
local ticks = math.ceil(C.PRIME_WATCH_MS / C.TICK_MS) + 1
for _ = 1, ticks do tick() end
check("멈춰 있으면 비우지 않음", count(A, "flush") == 0 and count(A, "show_preloaded") == 0, table.concat(A.calls, ","))
check("지켜보기가 끝나면 '첫 화면' 로그", has_log("first frame shown: A"))
local seeks = count(A, "seek")
tick(); tick()
check("끝난 뒤에는 더 건드리지 않음", count(A, "seek") == seeks)

-- 2) 처음 여는 파일: 띄운 직후 재생 스레드가 일시정지를 풀어 커서가 움직인다 → 바로 다시 멈추고, 쌓인 프레임을 비운다
P.reset()
obs.logs = {}
local B = media("B", "uuid-b")
preview.items = { B }
P.scan_now(cfg)
tick(function() B.time = 41 end)               -- 첫 점검: 앞 커서가 없어 판단하지 않음
check("첫 점검에서는 다시 멈추지 않음", count(B, "seek") == 1)
tick(function() B.time = 83 end)               -- 커서가 늘었고 60ms 를 넘음 → 재생 중
check("커서가 움직이면 바로 다시 멈춤", count(B, "seek") == 2 and B.time == 0)
check("다시 멈춘 바로 그 점검에서는 아직 비우지 않음", count(B, "flush") == 0)
tick()                                          -- 커서 0 → 0초 화면이 잡힘 → 비우고 다시 보임
check("0초 화면이 잡히면 쌓인 프레임을 비우고 다시 보임", count(B, "flush") == 1 and count(B, "show_preloaded") == 1)
check("비운 로그", has_log("flushed queued frames: B"))
tick(); tick()
check("한 번만 비움", count(B, "flush") == 1)

-- 3) 비울 때 보일 화면이 아직 없었으면(폭 0) 0초로 다시 옮기고 다시 보인다
P.reset()
obs.logs = {}
local D = media("D", "uuid-d")
preview.items = { D }
obs.obs_source_show_preloaded_video = function(s) record(s, "show_preloaded") end   -- 저장된 화면이 없어 폭이 0 으로 남는 경우
P.scan_now(cfg)
tick(function() D.time = 41 end)
tick(function() D.time = 83 end)
tick()
check("비운 뒤 화면이 비었음", count(D, "flush") == 1 and D.width == 0)
local seeks_d = count(D, "seek")
tick()
check("빈 화면이면 0초로 다시 옮기고 다시 보임", count(D, "seek") == seeks_d + 1 and count(D, "show_preloaded") == 2)
check("빈 화면 로그", has_log("blank after flush, showing again: D"))
for _ = 1, math.ceil(C.PRIME_WATCH_MS * 2 / C.TICK_MS) + 2 do tick() end
check("계속 비어도 지켜보기 두 배 시간 뒤에는 끝남", has_log("first frame shown: D"))
local seeks_end = count(D, "seek")
tick()
check("끝난 뒤에는 다시 옮기지 않음", count(D, "seek") == seeks_end)
obs.obs_source_show_preloaded_video = function(s) record(s, "show_preloaded"); s.width = 1920 end

-- 4) 사용자가 재생을 누르면(PLAYING) 손대지 않는다
P.reset()
local E = media("E", "uuid-e")
preview.items = { E }
P.scan_now(cfg)
tick(function() E.state, E.time = obs.OBS_MEDIA_STATE_PLAYING, 500 end)
tick(function() E.time = 533 end)
check("재생을 누르면 다시 멈추지 않음", count(E, "seek") == 1 and E.state == obs.OBS_MEDIA_STATE_PLAYING)

-- 5) 지켜보는 중 송출로 나가면 OBS 재생에 맡긴다
P.reset()
local F = media("F", "uuid-f")
preview.items = { F }
P.scan_now(cfg)
tick(function() F.active = true; F.time = 41 end)
tick(function() F.time = 83 end)
check("송출로 나가면 다시 멈추지 않음", count(F, "seek") == 1)
F.active = false

-- 6) 컷 검은 프레임 덮기: 0초에 멈춰 있던 소스만, 송출로 나가며 다시 시작할 때 한 번 덮는다
P.reset()
local G = media("G", "uuid-g")
G.state, G.time = obs.OBS_MEDIA_STATE_PAUSED, 0
P.arm_cover(cfg, G)
check("덮기 준비 때 media_restart 신호를 연결함", #(G.handlers.media_restart or {}) == 1)
G.active = true
emit(G, "media_restart")
check("다시 시작하면 0초 화면을 다시 보임", count(G, "show_preloaded") == 1)
emit(G, "media_restart")
check("한 번만 덮음(같은 송출 중 다시 시작은 그대로)", count(G, "show_preloaded") == 1)
G.active = false
P.arm_cover(cfg, G)
check("다시 준비해도 신호는 한 번만 연결", #G.handlers.media_restart == 1)
emit(G, "media_restart")
check("송출 중이 아니면 덮지 않음", count(G, "show_preloaded") == 1)

local H = media("H", "uuid-h")
H.state, H.time, H.active = obs.OBS_MEDIA_STATE_PAUSED, 5000, true
P.arm_cover(cfg, H)
check("0초가 아닌 곳에 멈춘 소스는 덮지 않음", H.handlers.media_restart == nil)

local I = media("I", "uuid-i")
I.state, I.active = obs.OBS_MEDIA_STATE_PLAYING, true
P.arm_cover(cfg, I)
check("멈춰 있지 않던 소스는 덮지 않음", I.handlers.media_restart == nil)

local J = media("J", "uuid-j")
J.state, J.active = obs.OBS_MEDIA_STATE_PAUSED, true
obs.obs_data_set_bool(J.settings, C.KEY_RESTART_ON_ACTIVATE, false)
P.arm_cover(cfg, J)
check("'활성화되면 다시 시작'이 꺼진 소스는 덮지 않음", J.handlers.media_restart == nil)

obs.obs_data_set_bool(cfg, C.K_FIRST_FRAME, false)
local K = media("K", "uuid-k")
K.state, K.active = obs.OBS_MEDIA_STATE_PAUSED, true
P.arm_cover(cfg, K)
check("'첫 화면 띄우기'가 꺼져 있으면 덮지 않음", K.handlers.media_restart == nil)
obs.obs_data_set_bool(cfg, C.K_FIRST_FRAME, true)

G.active = false
P.arm_cover(cfg, G)
P.reset()
G.active = true
emit(G, "media_restart")
check("reset 뒤에는 준비해 둔 덮기도 지워짐", count(G, "show_preloaded") == 1)

print(string.format("== %d/%d 통과", passed, passed + failed))
os.exit(failed == 0 and 0 or 1)
