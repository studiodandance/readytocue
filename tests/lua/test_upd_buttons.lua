-- ReadyToCue — https://github.com/studiodandance/readytocue
-- Copyright (c) 2026 studio dandance (studiodandance@gmail.com). All rights reserved.
-- License: ReadyToCue License (LICENSE) — 무료 사용만 허락, 수정·재배포·판매 금지. 이 표기를 지우지 말 것.
-- test_upd_buttons.lua — 업데이트 묶음의 '버전 확인'·'업데이트' 버튼(손으로 확인하면 받지 않고 버튼만 켬, 방금 확인한 결과 다시 보기)을 가짜 받기·상태로 확인
-- 실행: luajit tests/lua/test_upd_buttons.lua <저장소 obs 폴더> <tests/lua 폴더>
package.path = arg[1] .. "/?.lua;" .. arg[2] .. "/?.lua;" .. package.path
obslua = require("fake_obs")   -- 모듈들이 불러올 때 obslua 를 읽으므로 먼저
local obs = obslua
local T = require("rtc_i18n")
local upd_ui = require("rtc_upd_ui")

local passed, failed = 0, 0
local function check(name, ok, detail)
  if ok then passed = passed + 1 else failed = failed + 1 end
  print((ok and "PASS  " or "FAIL  ") .. name .. (detail and ("  " .. tostring(detail)) or ""))
end

local RUNNING, NEWER = "1.2.1", "1.2.2"

-- ---------- 가짜 상태 파일(state.txt) ----------
local function fresh_state()
  return { active = "", previous = "", verified = true, pending = "", bad = {}, skip = {}, offered = nil, last_check = 0, last_error = "" }
end
local function copy(t)
  if type(t) ~= "table" then return t end
  local out = {}
  for k, v in pairs(t) do out[k] = copy(v) end
  return out
end
local state = fresh_state()
local fake_store = {
  read_state = function() return copy(state) end,
  write_state = function(_, s) state = copy(s); return true end,
  abort_unpack = function() end,
  prune = function() end,
  version_dir = function(dir, v) return dir .. "/versions/" .. v end,
}

-- ---------- 가짜 받기: start 를 부른 주소를 기록하고, poll 은 바로 끝남 ----------
local started = {}
local fake_net = {
  start = function(url, out) local job = { url = url, out = out }; table.insert(started, job); return job end,
  poll = function() return "done" end,
  read_result = function() return "manifest" end,
  cancel = function() end,
}
local function count_started(kind)
  local n = 0
  for _, job in ipairs(started) do if job.out:find(kind, 1, true) then n = n + 1 end end
  return n
end

-- ---------- 가짜 매니페스트: 게시된 판(published)이 지금 판보다 높으면 통과 ----------
local published = NEWER
local fake_manifest = {
  parse = function() return { version = published, released = "2026-12-09", notes = { "note" }, url = "pack-url", files = {}, pack = { size = 1 } } end,
  check = function(m) if m.version == RUNNING then return nil, "old", "not newer" end return true end,
}

-- ---------- 시계·타이머 ----------
local now_s = 100000   -- 자동 확인은 마지막 확인(0) 뒤 6시간이 지나야 하므로 그보다 큰 값에서 시작
local timers = {}
obs.timer_add = function(fn) timers[fn] = true end
obs.timer_remove = function(fn) timers[fn] = nil end
local function run_timers() for fn in pairs(timers) do fn() end end

-- ---------- 업데이트 묶음을 띄우는 데 필요한 OBS 함수 ----------
obs.obs_frontend_streaming_active = function() return false end
obs.obs_frontend_recording_active = function() return false end
obs.obs_frontend_virtualcam_active = function() return false end
obs.obs_frontend_add_event_callback = function() end
obs.obs_frontend_remove_event_callback = function() end
obs.obs_get_version_string = function() return "32.2.2" end
obs.obs_property_set_enabled = function(prop, on) prop.enabled = on end
obs.obs_data_set_default_bool = function(d, k, v) if d.values[k] == nil then d.values[k] = v end end

local ui = upd_ui.new({ obs = obs, dir = "/upd", now = function() return now_s end, core_version = RUNNING, obs_version = "32.2.2",
  stub_version = 1, code_dir = "/rtc/core", store = fake_store, net = fake_net, manifest = fake_manifest,
  fs = { mkdirs = function() return true end, remove = function() end, read = function() return "" end } })
local cfg = obs.new_data()
ui.defaults(cfg)
obs.obs_data_set_bool(cfg, "upd_auto_check", true)   -- 자동 업데이트 켬(기본값)
ui.load(cfg)

local function open_window()   -- 스크립트 창을 열 때처럼 속성을 새로 만든다
  local props = obs.obs_properties_create()
  ui.build(props, cfg)
  return props
end
local function press_enabled(props) return obs.obs_properties_get(props, "upd_press").enabled end
local function status() return obs.obs_data_get_string(cfg, "upd_status") end

-- 1) 스크립트 창을 열면(자동 업데이트 켬) 뒤에서 미리 확인한다. 열자마자 '확인 중'이 뜨지는 않는다
local props = open_window()
check("버튼 이름: 버전 확인·업데이트", obs.obs_properties_get(props, "upd_check").desc == T.t("upd_check") and T.t("upd_check") == "버전 확인"
  and obs.obs_properties_get(props, "upd_press").desc == "업데이트")
check("처음에는 '업데이트' 꺼짐", press_enabled(props) == false)
check("창을 열면 미리 확인함", count_started("manifest") == 1)
check("열자마자 '확인 중'이 뜨지 않음", status() == T.t("upd_idle"), status())
run_timers()   -- 미리 한 확인이 끝남(실제로는 1초쯤)
check("미리 한 확인은 자동 업데이트가 켜져 있어도 팩을 받지 않음", count_started("pack") == 0)

-- 2) '버전 확인'을 누르면 바로 결과 + 새 판이면 '업데이트' 켜짐
obs.click(props, "upd_check")
check("버전 확인을 누르면 새로 받지 않고 바로 결과", count_started("manifest") == 1)
check("상태 줄에 새 판·업데이트 안내", status():find("v" .. NEWER, 1, true) ~= nil and status():find("'업데이트'", 1, true) ~= nil, status())
-- 버튼이 true 를 돌려주면 OBS 는 속성을 새로 만들지 않고 같은 속성으로 다시 그린다(RefreshProperties). 그래서 같은 props 로 본다
check("새 판이 있으면 '업데이트' 켜짐(창을 다시 열지 않아도)", press_enabled(props) == true)
props = open_window()
check("창을 다시 열어도 켜져 있고 또 확인하지 않음", press_enabled(props) == true and count_started("manifest") == 1)

-- 3) '업데이트' → 팩을 받음, 받는 동안 '업데이트' 꺼짐 + 다시 켜라는 안내
obs.click(props, "upd_press")
check("업데이트를 누르면 팩을 받음", count_started("pack") == 1)
check("받는 동안 '업데이트' 꺼짐", press_enabled(props) == false)
check("받는 동안 다시 켜라는 안내", status() == T.t("upd_downloading") and status():find("다시 켜면", 1, true) ~= nil, status())

-- 4) 받는 중에 '버전 확인'을 누르면 새로 받지 않는다
local job_count = #started
obs.click(props, "upd_check")
check("받는 중에는 버전 확인이 새로 받지 않음", #started == job_count)
ui.unload()

-- 5) 자동 확인(타이머)은 예전처럼 새 판을 바로 받아 둔다
state = fresh_state()
local ui2 = upd_ui.new({ obs = obs, dir = "/upd2", now = function() return now_s end, core_version = RUNNING, obs_version = "32.2.2",
  stub_version = 1, code_dir = "/rtc/core", store = fake_store, net = fake_net, manifest = fake_manifest,
  fs = { mkdirs = function() return true end, remove = function() end, read = function() return "" end } })
local cfg2 = obs.new_data()
ui2.defaults(cfg2)
started = {}
timers = {}
ui2.load(cfg2)
now_s = now_s + 61
run_timers()   -- 확인 시각 점검(CHECK_POLL) → 매니페스트 받기 시작
check("자동 확인은 매니페스트를 받음", count_started("manifest") == 1)
run_timers()   -- 매니페스트 끝 → 자동 업데이트 켬이면 팩 받기
check("자동 확인은 새 판을 바로 받아 둠", count_started("pack") == 1)
ui2.unload()

-- 6) 자동 업데이트를 끄면 창을 열어도 접속하지 않는다. '버전 확인'을 누르면 확인하고, 다음 누름부터 바로 결과(최신이면 '최신 판')
state = fresh_state()
published = RUNNING
started = {}
timers = {}
local ui3 = upd_ui.new({ obs = obs, dir = "/upd3", now = function() return now_s end, core_version = RUNNING, obs_version = "32.2.2",
  stub_version = 1, code_dir = "/rtc/core", store = fake_store, net = fake_net, manifest = fake_manifest,
  fs = { mkdirs = function() return true end, remove = function() end, read = function() return "" end } })
local cfg3 = obs.new_data()
ui3.defaults(cfg3)
obs.obs_data_set_bool(cfg3, "upd_auto_check", false)
ui3.load(cfg3)
cfg = cfg3
local p3 = obs.obs_properties_create()
ui3.build(p3, cfg3)
check("자동 업데이트를 끄면 창을 열어도 확인하지 않음", count_started("manifest") == 0)
obs.click(p3, "upd_check")
check("버전 확인을 누르면 확인 시작('확인 중')", count_started("manifest") == 1 and status() == T.t("upd_checking"), status())
run_timers()
now_s = now_s + 120
obs.click(p3, "upd_check")
check("확인이 끝난 뒤 누르면 결과: 최신 판", count_started("manifest") == 1 and status() == T.t("upd_latest", RUNNING), status())
check("최신이면 '업데이트' 꺼짐", press_enabled(p3) == false)
now_s = now_s + 600
obs.click(p3, "upd_check")
check("10분이 지나면 버전 확인이 다시 확인함", count_started("manifest") == 2, count_started("manifest"))
ui3.unload()

-- 6-2) 확인에 실패하면 다음 누름에서 바로 다시 확인한다
state = fresh_state()
started = {}
timers = {}
local fail_once = true
fake_net.poll = function() if fail_once then fail_once = false; return "failed", "network down" end return "done" end
local ui4 = upd_ui.new({ obs = obs, dir = "/upd4", now = function() return now_s end, core_version = RUNNING, obs_version = "32.2.2",
  stub_version = 1, code_dir = "/rtc/core", store = fake_store, net = fake_net, manifest = fake_manifest,
  fs = { mkdirs = function() return true end, remove = function() end, read = function() return "" end } })
local cfg4 = obs.new_data()
ui4.defaults(cfg4)
obs.obs_data_set_bool(cfg4, "upd_auto_check", false)
ui4.load(cfg4)
cfg = cfg4
local p4 = obs.obs_properties_create()
ui4.build(p4, cfg4)
obs.click(p4, "upd_check")
run_timers()
obs.click(p4, "upd_check")
check("실패 뒤 누르면 다시 확인함", count_started("manifest") == 2, count_started("manifest"))
run_timers()
obs.click(p4, "upd_check")
check("다시 확인에 성공하면 결과를 보여 줌", status() == T.t("upd_latest", RUNNING), status())
ui4.unload()
fake_net.poll = function() return "done" end

-- 6-3. 업데이트 묶음을 건드리면 창의 다른 부분(개별 지정 목록)도 다시 만들게 알린다(env.on_touch)
state = fresh_state()
started = {}
timers = {}
local touched = 0
local ui5 = upd_ui.new({ obs = obs, dir = "/upd5", now = function() return now_s end, core_version = RUNNING, obs_version = "32.2.2",
  stub_version = 1, code_dir = "/rtc/core", store = fake_store, net = fake_net, manifest = fake_manifest, on_touch = function() touched = touched + 1 end,
  fs = { mkdirs = function() return true end, remove = function() end, read = function() return "" end } })
local cfg5 = obs.new_data()
ui5.defaults(cfg5)
ui5.load(cfg5)
cfg = cfg5
local p5 = obs.obs_properties_create()
ui5.build(p5, cfg5)
obs.click(p5, "upd_check")
check("버전 확인을 누르면 목록도 다시 만들게 알림", touched == 1, touched)
local auto5 = obs.obs_properties_get(p5, "upd_auto_check")
check("자동 업데이트 체크박스를 바꾸면 창을 다시 그리고 알림", auto5.modified ~= nil and auto5.modified(p5, auto5, cfg5) == true and touched == 2, touched)
ui5.unload()

-- 7) 받아 둔 판이 있으면 다시 켜라는 안내가 먼저, 순수 함수 확인
check("받아 둔 판(지금과 다름) → 다시 켜기 대상", upd_ui.pending_version("1.2.0", { active = "1.2.1" }) == "1.2.1")
check("받아 둔 판이 지금 판이면 대상 아님", upd_ui.pending_version("1.2.1", { active = "1.2.1" }) == nil)
check("공장 판으로 뜬 채 받아 둔 것 없음", upd_ui.pending_version("1.2.1", { active = "" }) == nil)
check("확인 중에는 업데이트 불가", upd_ui.can_update("manifest", { offered = { version = NEWER } }) == false)
check("안내가 없으면 업데이트 불가", upd_ui.can_update("idle", {}) == false)

-- 8) 영어(OBS 언어가 한국어가 아닐 때)
T.set_locale("en-US")
check("영어 버튼 이름", T.t("upd_check") == "Check version" and T.t("upd_press") == "Update")
check("영어 최신 안내", T.t("upd_latest", RUNNING) == "You have the latest version (v1.2.1)")
T.set_locale("ko-KR")

print(string.format("== %d/%d 통과", passed, passed + failed))
os.exit(failed == 0 and 0 or 1)
