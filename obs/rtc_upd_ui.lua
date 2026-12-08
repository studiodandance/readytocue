-- ReadyToCue — https://github.com/studiodandance/readytocue
-- Copyright (c) 2026 studio dandance (studiodandance@gmail.com). All rights reserved.
-- License: ReadyToCue License (LICENSE) — 무료 사용만 허락, 수정·재배포·판매 금지. 이 표기를 지우지 말 것.
-- rtc_upd_ui.lua — readytocue 스크립트 창의 `업데이트` 묶음 + 업데이터 배선
-- (auto-chroma obs/ac_upd_ui.lua 에서 이식, 2026-12-03. 자동 적용 정책으로 바꿈: 자동 업데이트 켜면 확인 즉시 받아 두고 다음 시작 때 적용)
-- 묶음: 현재 판 · 상태 줄(새 판 번호·게시 날짜·바뀐 점 요약) · `업데이트` · `버전 확인` · `자동 업데이트` · `이전 판으로 (다음 시작 때)`.
-- `업데이트` 는 `버전 확인`(또는 자동 확인)이 더 높은 판을 찾았을 때만 켜진다(M.can_update).
-- OBS 스크립트 속성 창은 버튼을 누르거나 창을 다시 열 때만 새로 그려진다(버튼 뒤에는 속성을 새로 만들지 않고 RefreshProperties, 창을 열 때만 build). 그래서 창을 처음 만들 때(OBS 를 켠 뒤 처음 열 때·스크립트 다시 불러올 때) 미리 확인해 두고(rtc_upd prefetch)
--   '버전 확인'은 그 결과를 바로 보여 준다. 버튼 안에서 결과를 기다리면 Lua 타이머가 그래픽 스레드에서 같은 스크립트 잠금을 기다려 화면 그리기가 멈추므로 기다리지 않는다.
-- 받기·풀기·타이머는 rtc_upd 만 한다(이 모듈에는 타이머·그래픽·파일 직접 접근 0). obs_data 쓰기는 속성 만들기·버튼 콜백(UI 스레드)에서만 한다.
-- 방송 이벤트(UI 스레드)는 깃발만 바꾼다. 확인 시각 검사(on_event)는 이벤트 + CHECK_POLL_MS 타이머로 부른다(조용한 OBS 에서도 확인되게).
-- 사용: ui = require("rtc_upd_ui").new(env)  → ui.defaults(settings) · ui.update(settings) · ui.load(settings) · ui.build(props, settings) · ui.unload()
--   env = rtc_upd.new 의 env({ obs, dir(update 폴더), now, core_version, obs_version, stub_version }) + code_dir(RTC_CODE_DIR, 지금 뜬 판 폴더)
local rtc_upd = require("rtc_upd")
local offer = require("rtc_upd_offer")
local default_store = require("rtc_upd_store")
local T = require("rtc_i18n")

local M = {}

local KEY = { group = "upd_group", current = "upd_current", status = "upd_status", hint = "upd_hint", press = "upd_press", check = "upd_check",
  rollback = "upd_rollback", auto = "upd_auto_check" }
local LABEL = { group = T.t("upd_group"), current = T.t("upd_current_label"), status = T.t("upd_status_label"), hint = T.t("upd_hint_label"),
  press = T.t("upd_press"), check = T.t("upd_check"), rollback = T.t("upd_rollback"), auto = T.t("upd_auto") }
local TEXT = {
  current = T.t("upd_current"), factory = T.t("upd_factory"), idle = T.t("upd_idle"), first_start = T.t("upd_first_start"),
  rolled = T.t("upd_rolled"), rolled_failed = T.t("upd_rolled_failed"), already_core = T.t("upd_already_core"),
  working = T.t("upd_busy_ui"), core_label = T.t("upd_core_label"), hint = T.t("upd_hint"), restart = T.t("upd_applied"),
}
local STARTED_EVENTS = { "STREAMING_STARTING", "STREAMING_STARTED", "RECORDING_STARTING", "RECORDING_STARTED", "VIRTUALCAM_STARTED", "REPLAY_BUFFER_STARTED" }
local STOPPED_EVENTS = { "STREAMING_STOPPED", "RECORDING_STOPPED", "VIRTUALCAM_STOPPED", "REPLAY_BUFFER_STOPPED" }
local EVENT_PREFIX, EVENT_LOADED = "OBS_FRONTEND_EVENT_", "FINISHED_LOADING"
local VERSION_DIR_PATTERN, OBS_VERSION_PATTERN, IDLE_PHASE = "/versions/(%d+%.%d+%.%d+)/?$", "^%d+%.%d+%.%d+", "idle"
local CHECK_POLL_MS = 10000   -- 확인 시각(로드 60초 뒤·6시간마다)을 보는 간격. 실제 받기는 rtc_upd 가 한다

-- 받아 두어 다음 시작 때 바뀔 판(지금 뜬 판과 다를 때). 없으면 nil
function M.pending_version(running, state)
  if state.active ~= "" and state.active ~= running then return state.active end
  return nil
end

-- '업데이트' 버튼을 켤지: 받기·확인 중이 아니고, 아직 받지 않은 더 높은 판 안내(offered)가 있을 때
function M.can_update(phase, state)
  return phase == IDLE_PHASE and state.offered ~= nil
end

function M.new(env)
  local obs = env.obs
  local store = env.store or default_store   -- 시험은 가짜 상태 파일을 넘긴다(rtc_upd 와 같은 env.store)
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
  local function status_text(state, version)
    if st.note then return st.note end
    local live = st.upd.status()
    local pending = M.pending_version(version, state)
    if live.phase == IDLE_PHASE and pending then return TEXT.restart:format(pending) end   -- 받아 둔 판이 있으면 다시 켜라는 안내가 먼저
    if live.text ~= "" then return live.text end
    if st.first_version then return TEXT.first_start:format(st.first_version) end
    return state.offered and offer.offer_text(state.offered) or TEXT.idle
  end
  local function refresh()   -- 속성 만들기·버튼 콜백(UI 스레드)에서만: 글자를 설정에 쓴다. 돌려줌: '업데이트' 버튼을 켤지
    if st.cfg == nil or st.upd == nil then return false end
    local version, is_factory = running_version()
    local state = store.read_state(env.dir)
    obs.obs_data_set_string(st.cfg, KEY.current, TEXT.current:format(version, is_factory and TEXT.factory or ""))
    obs.obs_data_set_string(st.cfg, KEY.status, status_text(state, version))
    obs.obs_data_set_string(st.cfg, KEY.hint, TEXT.hint)
    return M.can_update(st.upd.status().phase, state)
  end

  -- ---------- 버튼 (UI 스레드, 짧게: 시작만 하고 무거운 일은 rtc_upd 의 타이머 틱) ----------
  -- 버튼이 true 를 돌려주면 OBS 는 속성을 새로 만들지 않고 받은 props 그대로 다시 그린다(properties-view RefreshProperties).
  -- 그래서 '업데이트' 켜짐은 build 가 아니라 여기서 그 props 에 바로 바꿔야 창을 다시 열지 않아도 보인다
  local function refresh_with(props)
    local on = refresh()
    local press = props ~= nil and obs.obs_properties_get(props, KEY.press) or nil
    if press ~= nil then obs.obs_property_set_enabled(press, on) end
    if env.on_touch ~= nil then env.on_touch(props) end   -- 창의 다른 부분(개별 지정 목록)도 같이 최신으로
    return true
  end
  local function on_auto_changed(props) return refresh_with(props) end
  local function on_press(props) st.note = nil; st.upd.press_update(); return refresh_with(props) end
  local function on_check(props) st.note = nil; st.upd.check_now(); return refresh_with(props) end
  local function on_rollback(props)   -- 다음 시작 때만 바뀐다: active ← previous(없으면 공장 판), 지금 판은 skip, 확인된 판으로
    local s = store.read_state(env.dir)
    if s.active == "" then st.note = TEXT.already_core
    elseif st.upd.status().phase ~= IDLE_PHASE then st.note = TEXT.working
    else
      local label = s.previous ~= "" and ("v" .. s.previous) or TEXT.core_label
      s.skip[s.active] = true
      s.active, s.previous, s.verified, s.pending = s.previous, "", true, ""
      st.note = store.write_state(env.dir, s) and TEXT.rolled:format(label) or TEXT.rolled_failed
    end
    return refresh_with(props)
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
    obs.obs_properties_add_button(group, KEY.check, LABEL.check, on_check)
    local press = obs.obs_properties_add_button(group, KEY.press, LABEL.press, on_press)
    obs.obs_property_set_modified_callback(obs.obs_properties_add_bool(group, KEY.auto, LABEL.auto), on_auto_changed)
    obs.obs_properties_add_button(group, KEY.rollback, LABEL.rollback, on_rollback)
    obs.obs_properties_add_group(props, KEY.group, LABEL.group, obs.OBS_GROUP_NORMAL, group)
    obs.obs_property_set_enabled(press, refresh())   -- 창을 열 때. 버튼을 누른 뒤에는 refresh_with 가 같은 props 에서 바꾼다
    -- 창을 그린 뒤 미리 확인해 둔다(글은 그리기 전 것 그대로 — 열자마자 '확인 중'이 뜨지 않게). 결과는 '버전 확인'을 누르면 바로 보인다
    if st.upd ~= nil then st.upd.prefetch() end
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
