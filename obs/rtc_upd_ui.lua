-- ReadyToCue — https://github.com/studiodandance/readytocue
-- Copyright (c) 2026 studio dandance (studiodandance@gmail.com). All rights reserved.
-- License: ReadyToCue License (LICENSE) — 무료 사용만 허락, 수정·재배포·판매 금지. 이 표기를 지우지 말 것.
-- rtc_upd_ui.lua — readytocue 스크립트 창의 `업데이트` 묶음 + 업데이터 배선
-- (auto-chroma obs/ac_upd_ui.lua 에서 이식, 2026-12-03. 자동 적용 정책으로 바꿈: 자동 업데이트 켜면 확인 즉시 받아 두고 다음 시작 때 적용)
-- 묶음: 현재 판 · 상태 줄(새 판 번호·게시 날짜·바뀐 점 요약) · `지금 받기` · `지금 확인` · `자동 업데이트` · `이전 판으로 (다음 시작 때)`.
-- 받기·풀기·타이머는 rtc_upd 만 한다(이 모듈에는 타이머·그래픽·파일 직접 접근 0). obs_data 쓰기는 속성 만들기·버튼 콜백(UI 스레드)에서만 한다.
-- 방송 이벤트(UI 스레드)는 깃발만 바꾼다. 확인 시각 검사(on_event)는 이벤트 + CHECK_POLL_MS 타이머로 부른다(조용한 OBS 에서도 확인되게).
-- 사용: ui = require("rtc_upd_ui").new(env)  → ui.defaults(settings) · ui.update(settings) · ui.load(settings) · ui.build(props, settings) · ui.unload()
--   env = rtc_upd.new 의 env({ obs, dir(update 폴더), now, core_version, obs_version, stub_version }) + code_dir(RTC_CODE_DIR, 지금 뜬 판 폴더)
local rtc_upd = require("rtc_upd")
local offer = require("rtc_upd_offer")
local store = require("rtc_upd_store")
local T = require("rtc_i18n")

local M = {}

local KEY = { group = "upd_group", current = "upd_current", status = "upd_status", hint = "upd_hint", press = "upd_press", check = "upd_check",
  rollback = "upd_rollback", auto = "upd_auto_check" }
local LABEL = { group = T.t("upd_group"), current = T.t("upd_current_label"), status = T.t("upd_status_label"), hint = T.t("upd_hint_label"),
  press = T.t("upd_press"), check = T.t("upd_check"), rollback = T.t("upd_rollback"), auto = T.t("upd_auto") }
local TEXT = {
  current = T.t("upd_current"), factory = T.t("upd_factory"), idle = T.t("upd_idle"), first_start = T.t("upd_first_start"),
  rolled = T.t("upd_rolled"), rolled_failed = T.t("upd_rolled_failed"), already_core = T.t("upd_already_core"),
  working = T.t("upd_busy_ui"), core_label = T.t("upd_core_label"), hint = T.t("upd_hint"),
}
local STARTED_EVENTS = { "STREAMING_STARTING", "STREAMING_STARTED", "RECORDING_STARTING", "RECORDING_STARTED", "VIRTUALCAM_STARTED", "REPLAY_BUFFER_STARTED" }
local STOPPED_EVENTS = { "STREAMING_STOPPED", "RECORDING_STOPPED", "VIRTUALCAM_STOPPED", "REPLAY_BUFFER_STOPPED" }
local EVENT_PREFIX, EVENT_LOADED = "OBS_FRONTEND_EVENT_", "FINISHED_LOADING"
local VERSION_DIR_PATTERN, OBS_VERSION_PATTERN, IDLE_PHASE = "/versions/(%d+%.%d+%.%d+)/?$", "^%d+%.%d+%.%d+", "idle"
local CHECK_POLL_MS = 10000   -- 확인 시각(로드 60초 뒤·6시간마다)을 보는 간격. 실제 받기는 rtc_upd 가 한다

function M.new(env)
  local obs = env.obs
  local st = { cfg = nil, upd = nil, note = nil, first_version = nil, event_on = false, poll_on = false }
  local function poll() if st.upd ~= nil then st.upd.on_event() end end
  local ui = {}

  local function event_set(names)   -- 상수 이름 -> 값 집합(없는 상수는 건너뜀)
    local set = {}
    for _, name in ipairs(names) do
      local value = obs[EVENT_PREFIX .. name]
      if value ~= nil then set[value] = true end
    end
    return set
  end
  local started, stopped, loaded_event = event_set(STARTED_EVENTS), event_set(STOPPED_EVENTS), obs[EVENT_PREFIX .. EVENT_LOADED]
  local function is_busy()   -- UI 스레드(이벤트·버튼)에서만 부른다
    return (obs.obs_frontend_streaming_active() or obs.obs_frontend_recording_active() or obs.obs_frontend_virtualcam_active()
      or (obs.obs_frontend_replay_buffer_active ~= nil and obs.obs_frontend_replay_buffer_active())) and true or false
  end

  -- ---------- 글 ----------
  local function running_version()
    local from_dir = tostring(env.code_dir or ""):gsub("\\", "/"):match(VERSION_DIR_PATTERN)
    return from_dir or env.core_version, from_dir == nil
  end
  local function status_text()
    local live = st.upd.status().text
    if st.note then return st.note end
    if live ~= "" then return live end
    if st.first_version then return TEXT.first_start:format(st.first_version) end
    local offered = store.read_state(env.dir).offered
    return offered and offer.offer_text(offered) or TEXT.idle
  end
  local function refresh()   -- 속성 만들기·버튼 콜백(UI 스레드)에서만: 글자를 설정에 쓴다
    if st.cfg == nil or st.upd == nil then return end
    local version, is_factory = running_version()
    obs.obs_data_set_string(st.cfg, KEY.current, TEXT.current:format(version, is_factory and TEXT.factory or ""))
    obs.obs_data_set_string(st.cfg, KEY.status, status_text())
    obs.obs_data_set_string(st.cfg, KEY.hint, TEXT.hint)
  end

  -- ---------- 버튼 (UI 스레드, 짧게: 시작만 하고 무거운 일은 rtc_upd 의 타이머 틱) ----------
  local function on_press() st.note = nil; st.upd.press_update(); refresh(); return true end
  local function on_check() st.note = nil; st.upd.check_now(); refresh(); return true end
  local function on_rollback()   -- 다음 시작 때만 바뀐다: active ← previous(없으면 공장 판), 지금 판은 skip, 확인된 판으로
    local s = store.read_state(env.dir)
    if s.active == "" then st.note = TEXT.already_core
    elseif st.upd.status().phase ~= IDLE_PHASE then st.note = TEXT.working
    else
      local label = s.previous ~= "" and ("v" .. s.previous) or TEXT.core_label
      s.skip[s.active] = true
      s.active, s.previous, s.verified, s.pending = s.previous, "", true, ""
      st.note = store.write_state(env.dir, s) and TEXT.rolled:format(label) or TEXT.rolled_failed
    end
    refresh()
    return true
  end

  -- ---------- 이벤트 (UI 스레드, 깃발만) ----------
  local function on_event(event)
    if st.upd == nil then return end
    if started[event] then st.upd.set_busy(true) elseif stopped[event] then st.upd.set_busy(is_busy()) end
    if event == loaded_event then st.upd.on_loaded() end
    st.upd.on_event()
  end

  -- ---------- 외부 진입점 ----------
  function ui.defaults(settings) obs.obs_data_set_default_bool(settings, KEY.auto, true) end
  function ui.update(settings)
    st.cfg = settings
    if st.upd == nil then return end
    st.upd.apply_settings(settings)
    st.upd.set_auto_check(obs.obs_data_get_bool(settings, KEY.auto))
  end
  function ui.load(settings)
    local upd_env = {}
    for k, v in pairs(env) do upd_env[k] = v end
    upd_env.is_busy = is_busy
    upd_env.obs_version = tostring(obs.obs_get_version_string()):match(OBS_VERSION_PATTERN) or env.obs_version
    st.upd = rtc_upd.new(upd_env)
    ui.update(settings)
    st.upd.set_busy(is_busy())
    st.upd.on_loaded()
    obs.obs_frontend_add_event_callback(on_event)
    st.event_on = true
    obs.timer_add(poll, CHECK_POLL_MS)
    st.poll_on = true
    if st.upd.start_verify(function() return st.upd.count_started_stubs() end) then st.first_version = store.read_state(env.dir).active end
  end
  function ui.build(props, settings)
    st.cfg = settings or st.cfg
    local group = obs.obs_properties_create()
    obs.obs_properties_add_text(group, KEY.current, LABEL.current, obs.OBS_TEXT_INFO)
    obs.obs_properties_add_text(group, KEY.status, LABEL.status, obs.OBS_TEXT_INFO)
    obs.obs_properties_add_text(group, KEY.hint, LABEL.hint, obs.OBS_TEXT_INFO)
    obs.obs_properties_add_button(group, KEY.press, LABEL.press, on_press)
    obs.obs_properties_add_button(group, KEY.check, LABEL.check, on_check)
    obs.obs_properties_add_bool(group, KEY.auto, LABEL.auto)
    obs.obs_properties_add_button(group, KEY.rollback, LABEL.rollback, on_rollback)
    obs.obs_properties_add_group(props, KEY.group, LABEL.group, obs.OBS_GROUP_NORMAL, group)
    refresh()
  end
  function ui.unload()
    if st.event_on then obs.obs_frontend_remove_event_callback(on_event) end
    if st.poll_on then obs.timer_remove(poll) end
    st.poll_on = false
    st.event_on = false
    if st.upd ~= nil then st.upd.unload() end
  end
  return ui
end

return M
