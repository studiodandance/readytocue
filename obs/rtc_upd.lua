-- ReadyToCue — https://github.com/studiodandance/readytocue
-- Copyright (c) 2026 studio dandance (studiodandance@gmail.com). All rights reserved.
-- License: ReadyToCue License (LICENSE) — 무료 사용만 허락, 수정·재배포·판매 금지. 이 표기를 지우지 말 것.
-- rtc_upd.lua — 업데이트 상태 기계 (PLAN [60], 설계 §6.5·§6.6, SPEC D1·D3). readytocue 의 Lua 상태에서 쓴다(그래픽 진입이 없어 auto-chroma 의 잠금 교착 F25·F26 조건 해당 없음).
-- (auto-chroma obs/ac_upd.lua 에서 이식, 2026-12-03. 로직 동일 + finish_manifest 의 자동 받기 조건 1곳 — 이름·배포 주소·머리글은 mm)
-- readytocue 정책(사용자 결정 2026-12-03 '완전 자동'): 자동 업데이트가 켜져 있으면 확인(로드 60초 뒤·6시간마다) 즉시 팩까지 받아 두고,
--   다음 OBS 시작 때 스텁이 새 판을 쓴다. 방송·녹화 중에는 받지 않고 받던 것도 멈춘다. 끄면 확인도 받기도 하지 않는다(버튼으로만). 타이머는 받는 동안(+ 확인 30초 1회)만 있고
--   쉴 때 0개. 틱 안에서 obs_frontend_*·obs_data 쓰기 없음(방송 여부는 set_busy 이벤트 깃발). 사용: require("rtc_upd").new(env)
--   env = { obs, dir(update 폴더), now, core_version, obs_version, stub_version, is_busy(UI 스레드만), 시험용 net·store·manifest·fs·compile }
local fs = require("rtc_fs")
local manifest = require("rtc_upd_manifest")
local net = require("rtc_upd_net")
local store = require("rtc_upd_store")
local offer = require("rtc_upd_offer")
local T = require("rtc_i18n")

local M = {}

M.STABLE_MANIFEST_URL = "https://github.com/studiodandance/readytocue/releases/latest/download/manifest.txt"   -- 공개 주소 SSOT(이 파일 1곳)

local DEFAULTS = { net = net, store = store, manifest = manifest, fs = fs, compile = loadstring }
local FIRST_DELAY_S, CHECK_INTERVAL_S = 60, 6 * 3600
local TICK_MS, VERIFY_DELAY_MS = 200, 30000
-- 이 시간 안에 이번 세션에서 확인한 결과가 있으면 '버전 확인'은 새로 확인하지 않고 바로 그 결과를 보여 준다.
-- 스크립트 창을 열 때(자동 업데이트 켬) 미리 확인해 두므로 보통은 누르자마자 결과가 보인다(창은 버튼·다시 열기 때만 다시 그려짐)
local FRESH_CHECK_S = 600
local WHY_NOT_NEWER = "old"   -- rtc_upd_manifest.check 의 '지금 판보다 높지 않음' 코드
local DL_DIR, MANIFEST_PART, PACK_PART, SESSION_FILE = "dl", "manifest.part", "pack.part", "session.txt"
local PHASE_IDLE, PHASE_MANIFEST, PHASE_PACK, PHASE_UNPACK = "idle", "manifest", "pack", "unpack"
local NOTE_SEPARATOR, STUB_START, STUB_OK = " / ", "start", "ok"   -- 뒤 둘 = 스텁이 session.txt 에 남기는 상태(rtc_stub.lua STATUS_START·STATUS_OK 와 같은 글자)
local SETTING_URL, SETTING_TEST_PRESS, SETTING_FIRST_DELAY = "upd_url", "upd_test_press", "upd_first_delay_s"
local TEXT = {
  checking = T.t("upd_checking"), downloading = T.t("upd_downloading"), unpacking = T.t("upd_unpacking"), internal = T.t("upd_internal"),
  no_offer = T.t("upd_no_offer"), failed = T.t("upd_failed"), working = T.t("upd_working"), applied = T.t("upd_applied"),
  unloaded = T.t("upd_unloaded"), refuse = T.t("upd_refuse"), stopped = T.t("upd_stopped"), none_yet = T.t("upd_none_yet"),
  latest = T.t("upd_latest"),
}

function M.new(user_env)
  local env = {}
  for k, v in pairs(DEFAULTS) do env[k] = v end
  for k, v in pairs(user_env) do env[k] = v end
  local obs = env.obs
  local st = { phase = PHASE_IDLE, text = "", auto_check = true, busy = false, url = M.STABLE_MANIFEST_URL, test_mode = false,
    test_press = false, first_delay_s = FIRST_DELAY_S, timer_on = false, verify_on = false }
  local u = {}
  local tick, verify_tick

  local function dl_path(name) return env.dir .. "/" .. DL_DIR .. "/" .. name end
  local function set_timer(on)
    if on == st.timer_on then return end
    st.timer_on = on
    if on then obs.timer_add(tick, TICK_MS) else obs.timer_remove(tick) end
  end
  local function mutate(fn)   -- state.txt 를 그때그때 읽어 고쳐 쓴다(스텁이 쓴 값을 덮지 않도록)
    local s = env.store.read_state(env.dir)
    fn(s)
    return env.store.write_state(env.dir, s)
  end
  local function record_check(err, extra)
    st.last_check = env.now()
    st.result_at = err == nil and st.last_check or nil   -- 이번 세션에서 확인에 성공한 시각(실패면 다시 누를 때 새로 확인)
    mutate(function(s) s.last_check, s.last_error = st.last_check, err or ""; if extra then extra(s) end end)
  end
  local function go_idle(text)
    st.phase, st.job, st.unpack, st.then_pack = PHASE_IDLE, nil, nil, false
    if text then st.text = text end
    set_timer(false)
  end
  local function abort_work()   -- 받던 프로세스 끝내기·받은 파일 지우기·풀던 .part 지우기
    if st.job then env.net.cancel(st.job); env.fs.remove(st.job.out) end
    env.store.abort_unpack(st.unpack)
  end
  local function fail(why)
    abort_work()
    record_check(why)
    go_idle(TEXT.failed .. tostring(why))
  end
  local function ensure_dl() return env.fs.mkdirs(env.dir .. "/" .. DL_DIR) end   -- 받기 폴더
  -- ---------- 팩 받기 → 풀기 → 사전 컴파일 → 포인터 ----------
  local function start_pack()
    local job, why = ensure_dl() and env.net.start(st.manifest.url, dl_path(PACK_PART), { test = st.test_mode })
    if not job then return fail(why or "could not create the download folder") end
    st.job, st.phase, st.text = job, PHASE_PACK, TEXT.downloading
    set_timer(true); return true
  end
  local function precompile(m)   -- 실행 없이 문법만(실행 전에 걸러야 같은 세션 대체가 안전하다, 설계 §6.3-5)
    for _, e in ipairs(m.files) do
      local name = e.name:sub(#manifest.CORE_PREFIX + 1)
      if name:sub(-4) == ".lua" then
        local fn, err = env.compile(env.fs.read(env.store.version_dir(env.dir, m.version) .. "/" .. name) or "", "=" .. name)
        if not fn then return nil, name .. ": " .. tostring(err) end
      end
    end
    return true
  end
  local function prune_old()   -- state 의 active·previous 만 남기고 판 폴더·목록을 정리(방금 풀었지만 쓰지 않는 판도 여기서 지워진다)
    local s = env.store.read_state(env.dir)
    env.store.prune(env.dir, { [s.active] = true, [s.previous] = s.previous ~= "" or nil })
  end
  local function finalize()
    local m = st.manifest
    local ok, why = precompile(m)
    local wrote = ok and mutate(function(s)
      s.previous, s.active, s.verified, s.pending, s.offered, s.last_error = s.active, m.version, false, "", nil, ""
    end)
    prune_old()
    if not ok then return fail("syntax error — " .. why) end
    if not wrote then return fail("could not write state.txt") end
    st.manifest = nil
    go_idle(TEXT.applied:format(m.version))
  end

  -- ---------- 매니페스트 확인 ----------
  local function check_context(s)
    return { active = s.active ~= "" and s.active or env.core_version, bad = s.bad, skip = s.skip,
      obs_version = env.obs_version, stub_version = env.stub_version }
  end
  local function finish_manifest(data)
    local m, why = env.manifest.parse(data, { allow_test_host = st.test_mode })
    if not m then return fail(why) end
    local ctx = check_context(env.store.read_state(env.dir))
    local ok, code, reason = env.manifest.check(m, ctx)
    if not ok then
      st.manifest = nil
      record_check(nil, function(s) s.offered = nil end)
      if code == WHY_NOT_NEWER then return go_idle(TEXT.latest:format(m.version)) end
      -- 이유는 코드로 번역한다(없는 코드면 영어 원문)
      local arg = ({ min_obs = m.min_obs, min_stub = m.min_stub })[code]
      local key = "upd_why_" .. tostring(code)
      local why = T.STRINGS.en[key] and (arg ~= nil and T.t(key, arg) or T.t(key)) or reason
      return go_idle(TEXT.no_offer .. why)
    end
    st.manifest = m
    local notes = #m.notes > 0 and table.concat(m.notes, NOTE_SEPARATOR) or "-"
    record_check(nil, function(s) s.offered = { version = m.version, date = m.released, note = notes } end)
    st.text = offer.offer_text({ version = m.version, date = m.released, note = notes })
    -- 자동 확인(타이머)이고 자동 업데이트가 켜져 있으면 즉시 받아 둔다. 적용은 다음 OBS 시작 때 스텁이 한다.
    -- '버전 확인'(손으로 확인)은 받지 않고 '업데이트' 버튼을 켠다
    if (st.then_pack or st.test_press or (st.auto_check and not st.manual)) and not st.busy then return start_pack() end
    go_idle()
  end
  local function start_manifest(then_pack, manual)
    if st.phase ~= PHASE_IDLE then return nil, TEXT.working end
    local job, why = ensure_dl() and env.net.start(st.url, dl_path(MANIFEST_PART), { test = st.test_mode })
    if not job then return fail(why) end
    st.job, st.phase, st.then_pack, st.manual, st.text = job, PHASE_MANIFEST, then_pack, manual == true, TEXT.checking
    set_timer(true)
    return true
  end

  -- ---------- 타이머 틱(받는 동안만) ----------
  local function net_tick()
    local status, detail = env.net.poll(st.job)
    if status == "running" then return end
    if status ~= "done" then return fail(detail or status) end
    local is_manifest = st.phase == PHASE_MANIFEST
    local data, why = env.net.read_result(st.job, is_manifest and manifest.MAX_TEXT_BYTES or st.manifest.pack.size)
    if not data then return fail(why) end
    st.job = nil
    if is_manifest then return finish_manifest(data) end
    local job, begin_why = env.store.begin_unpack(env.dir, st.manifest, data)
    if not job then return fail(begin_why) end
    st.unpack, st.phase, st.text = job, PHASE_UNPACK, TEXT.unpacking
  end
  local function unpack_tick()
    local done, why = env.store.unpack_step(st.unpack)   -- 1틱 1파일
    if done == nil then return fail(why) end
    if done then finalize() end
  end
  tick = function()
    if st.unloaded or st.phase == PHASE_IDLE then return end
    local ok, err = pcall(st.phase == PHASE_UNPACK and unpack_tick or net_tick)
    if ok then return end
    obs.script_log(obs.LOG_WARNING, "[rtc-upd] unexpected error: " .. tostring(err))   -- 같은 오류가 타이머로 계속 나지 않게 쉼으로
    fail(TEXT.internal)
  end

  -- ---------- 외부 진입점 ----------
  function u.apply_settings(settings)   -- 숨은 설정: 시험 채널(127.0.0.1·localhost 주소)일 때만 받아들이고 공개 채널에서는 무시
    local url = obs.obs_data_get_string(settings, SETTING_URL)
    local host = url:match("^https?://([^/:@]+)[:/]")
    local is_test = host ~= nil and env.manifest.TEST_HOSTS[host] == true
    local delay = is_test and obs.obs_data_get_int(settings, SETTING_FIRST_DELAY) or 0
    st.test_mode, st.url = is_test, is_test and url or M.STABLE_MANIFEST_URL
    st.test_press = is_test and obs.obs_data_get_bool(settings, SETTING_TEST_PRESS)
    st.first_delay_s = delay > 0 and delay or FIRST_DELAY_S
  end
  function u.set_auto_check(on) st.auto_check = on == true end
  function u.on_loaded() st.loaded_at = env.now() end
  function u.on_event()   -- 로드 60초 뒤 · 자동 확인 켬 · 방송 아님 · 마지막 확인 6시간 뒤
    if st.unloaded or not st.auto_check or st.busy or st.phase ~= PHASE_IDLE or st.loaded_at == nil then return end
    local now = env.now()
    st.last_check = st.last_check or env.store.read_state(env.dir).last_check   -- 처음 한 번만 파일에서
    if now - st.loaded_at < st.first_delay_s or now - st.last_check < CHECK_INTERVAL_S then return end
    start_manifest(false)
  end
  function u.set_busy(on)   -- 방송·녹화·가상 카메라·리플레이 시작/끝 이벤트. 시작하면 받던 것을 끝내고 .part 를 지운다
    st.busy = on == true
    if not st.busy or st.phase == PHASE_IDLE then return end
    abort_work()
    go_idle(TEXT.stopped)
  end
  local function has_fresh_result()
    return st.result_at ~= nil and st.text ~= "" and env.now() - st.result_at < FRESH_CHECK_S
  end
  -- '버전 확인' 버튼. 돌려줌: true(확인 시작) | false(최근 결과를 바로 보여 줌) | nil, 사유(진행 중·내려감)
  function u.check_now()
    if st.unloaded then return nil, TEXT.unloaded end
    if st.phase ~= PHASE_IDLE then return nil, TEXT.working end
    if has_fresh_result() then return false end
    return start_manifest(false, true)
  end
  -- 스크립트 창을 열 때 미리 확인(받지는 않음). 자동 업데이트를 끈 사람에게는 창을 연다고 접속하지 않는다. 방송·녹화 중에는 하지 않는다
  function u.prefetch()
    if st.unloaded or not st.auto_check or st.busy or st.phase ~= PHASE_IDLE or has_fresh_result() then return false end
    return start_manifest(false, true)
  end
  function u.press_update()   -- UI 스레드의 버튼 콜백: 시작만 하고 무거운 일은 틱이 한다
    if st.unloaded then return nil, TEXT.unloaded end
    if st.busy or (env.is_busy ~= nil and env.is_busy()) then
      st.text = TEXT.refuse
      return nil, st.text
    end
    if st.phase ~= PHASE_IDLE then return nil, TEXT.working end
    if st.manifest then return start_pack() end
    if not env.store.read_state(env.dir).offered then
      st.text = TEXT.none_yet
      return nil, st.text
    end
    return start_manifest(true)   -- 다시 켠 뒤: offered 만 파일에 있으니 매니페스트부터 다시 받고 이어서 팩
  end
  function u.status() return { phase = st.phase, text = st.text, busy = st.busy } end

  -- ---------- 새 판 첫 시작 확인(30초 1회 타이머) ----------
  local function count_stubs(only_ok)   -- session.txt 의 `<진입 이름> start|ok` 줄(같은 이름은 한 번). 뜬 수·ok 수가 같은 해석을 쓴다(세는 곳은 여기 한 곳)
    local seen, n = {}, 0
    for line in (env.fs.read(env.dir .. "/" .. SESSION_FILE) or ""):gmatch("[^\n]+") do
      local name, status = line:match("^([%w_]+%.lua) (%a+)%s*$")
      if name and not seen[name] and (status == STUB_OK or (status == STUB_START and not only_ok)) then seen[name], n = true, n + 1 end
    end
    return n
  end
  function u.count_ok_stubs() return count_stubs(true) end
  function u.count_started_stubs() return count_stubs(false) end
  verify_tick = function()
    obs.timer_remove(verify_tick)
    st.verify_on = false
    local v = st.verify
    st.verify = nil
    if st.unloaded or not v then return end
    local s = env.store.read_state(env.dir)
    if s.active ~= v.active or s.verified or s.pending == "" then return end   -- 그 사이 판이 바뀌었거나 이미 확정
    local want = v.expected()
    if type(want) ~= "number" or want <= 0 or u.count_ok_stubs() < want then return end
    mutate(function(x) x.verified, x.pending = true, "" end)
  end
  function u.start_verify(expected)   -- expected() = 이번 세션에 실제로 뜬 스텁 수. 새 판 첫 시작(verified no + pending)일 때만 타이머를 만든다
    if st.unloaded or st.verify_on then return false end
    local s = env.store.read_state(env.dir)
    if s.verified or s.pending == "" then return false end
    st.verify, st.verify_on = { active = s.active, expected = expected }, true
    obs.timer_add(verify_tick, VERIFY_DELAY_MS)
    return true
  end

  function u.unload()
    if st.unloaded then return end
    abort_work()
    st.unloaded = true
    go_idle()
    if st.verify_on then obs.timer_remove(verify_tick) end
    st.verify_on = false
  end

  return u
end

return M
