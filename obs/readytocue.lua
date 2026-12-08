-- ReadyToCue — https://github.com/studiodandance/readytocue
-- Copyright (c) 2026 studio dandance (studiodandance@gmail.com). All rights reserved.
-- License: ReadyToCue License (LICENSE) — 무료 사용만 허락, 수정·재배포·판매 금지. 이 표기를 지우지 말 것.
-- readytocue.lua — OBS 미디어 소스 일괄·개별 설정 + 송출 전 첫 화면 보이기 (진입점: 도구 > 스크립트에 이 파일만 추가)
--
-- 왜 미리보기가 비는가 (OBS 31~33 plugins/obs-ffmpeg/obs-ffmpeg-source.c):
--   "소스가 활성화되면 재생을 다시 시작"(기본 켜짐)이면 프로그램(송출)에 나가기 전에는 파일을 재생하지 않아
--   스튜디오 모드 미리보기·멀티뷰에 아무것도 안 그린다. 송출에서 내려오면 정지되고 "재생이 끝나면 아무 것도
--   표시하지 않기"(기본 켜짐)면 화면을 비운다. → rtc_prime 이 첫 화면만 띄워 둔다.
-- 모듈: rtc_const(상수) · rtc_util(공용) · rtc_sources(소스 모으기·값 쓰기·개별 지정 표시) · rtc_prime(첫 화면)
--   · rtc_rows(개별 설정 칸·개별 지정 목록)
--   · rtc_version(판 SSOT) · rtc_upd_ui 와 그 아래 rtc_upd*·rtc_fs·rtc_libobs(자동 업데이트, auto-chroma 에서 이식)
-- 설치(배포 zip) 구조: 맨 위 readytocue.lua = 스텁(stub/) → core/ 또는 update/versions/<판>/ 의 이 파일을 실행.
--   스텁 없이 이 파일을 직접 추가하면(개발) 업데이트 묶음 없이 돈다.
-- 단축키: readytocue.apply_all(개별 지정 소스는 건너뜀) / readytocue.prime_all
local obs = obslua

-- [rtc-boot] begin
-- 한글 폴더 require 로더(auto-chroma ac-boot v2 와 같은 방식). LuaJIT 표준 검색기는 ANSI fopen 이라 윈도우 한글 경로에서 실패한다
-- → 'rtc_' 모듈만 libobs 의 UTF-8 읽기(FFI)로 읽는 검색기를 2번 자리에 둔다. 읽기 수단이 없으면 표준 검색기(영문 폴더만 됨)로.
do
  local ffi = require("ffi")
  local dir = RTC_CODE_DIR or script_path()   -- 스텁이 고른 판 폴더(끝 /), 없으면 이 파일 폴더
  pcall(ffi.cdef, "char *os_quick_read_utf8_file(const char *path); void bfree(void *ptr);")
  local function usable(lib) return (pcall(function() return lib.os_quick_read_utf8_file, lib.bfree end)) end
  local function pick_lib()
    if usable(ffi.C) then return ffi.C end
    local ok, lib = pcall(ffi.load, "obs")
    if ok and usable(lib) then return lib end
    ok, lib = pcall(ffi.load, "/Applications/OBS.app/Contents/Frameworks/libobs.framework/libobs")
    if ok and usable(lib) then return lib end
    return nil
  end
  local lib = pick_lib()
  local function read(path)
    if lib == nil then return nil end
    local p = lib.os_quick_read_utf8_file(path)
    if p == nil then return nil end
    local s = ffi.string(p)
    lib.bfree(p)
    return s
  end
  table.insert(package.loaders, 2, function(name)
    if name:sub(1, 4) ~= "rtc_" then return "\n\tnot an rtc_ module: " .. name end
    local path = dir .. name .. ".lua"
    local src = read(path)
    if src == nil then return "\n\tUTF-8 reader failed: " .. path end
    local fn, err = loadstring(src, "@" .. path)
    if fn == nil then return assert(false, err) end   -- error() 는 OBS 가 무력화하므로 assert
    return fn
  end)
  package.path = dir .. "?.lua;" .. package.path
end
-- [rtc-boot] end

local C = require("rtc_const")
local T = require("rtc_i18n")
local U = require("rtc_util")
local S = require("rtc_sources")
local P = require("rtc_prime")
local R = require("rtc_rows")
local V = require("rtc_version")

local cfg = nil              -- 스크립트 설정(obs_data). script_load·script_update 에서 받는다

-- 자동 업데이트 묶음(스텁으로 설치했을 때만). 오류가 나도 본 기능을 막지 않게 모두 pcall
local upd_ui = nil
if RTC_STUB_VERSION ~= nil then
  local install_dir = script_path():gsub("[/\\]$", "")
  local ok, mod = pcall(require, "rtc_upd_ui")
  if ok then ok, mod = pcall(mod.new, { obs = obs, dir = install_dir .. "/update", code_dir = RTC_CODE_DIR,
    core_version = V.VERSION, stub_version = RTC_STUB_VERSION, now = os.time }) end
  if ok then upd_ui = mod else U.warn("could not load the updater: %s", tostring(mod)) end
end
local function with_updater(method, ...)
  if upd_ui == nil then return end
  local ok, err = pcall(upd_ui[method], ...)
  if not ok then U.warn("updater error (%s): %s", method, tostring(err)) end
end
local hotkey_ids = {}
local collection_loading = false

local function set_status(text)
  if cfg == nil then return end
  obs.obs_data_set_string(cfg, C.K_STATUS, text)
  U.log("%s", text)
end

-- ================= 동작 =================
local function apply_all()
  local list = S.collect_all()
  set_status(S.apply_defaults(cfg, list))
  S.release_all(list)
end


local function prime_all()
  set_status(T.t("prime_all", P.prime_all()))
end

local function tick()
  if cfg == nil or collection_loading then return end
  P.tick(cfg)
end

-- 새로 만든 미디어 소스(설정 항목을 아무것도 안 정한 것)에만 기본값. 장면 모음을 불러오는 중에 만들어지는 소스는 제외
local function on_source_create(cd)
  if cfg == nil or collection_loading then return end
  local source = obs.calldata_source(cd, "source")
  if not U.is_media(source) then return end
  if obs.obs_data_get_bool(cfg, C.K_AUTO_NEW) and not S.has_any_user_value(source) then
    local changed = S.apply_values(source, S.default_values(cfg), false)
    if changed > 0 then U.log("new media source '%s': applied %d default value(s)", obs.obs_source_get_name(source), changed) end
  end
  S.remember(source)
end

-- 속성 창 등에서 미디어 소스 설정이 바뀌면(OBS source_update 신호) 개별 지정을 자동으로 맞춘다
local function on_source_update(cd)
  if cfg == nil or collection_loading then return end
  local source = obs.calldata_source(cd, "source")
  if not U.is_media(source) then return end
  local diff, flipped = S.note_user_change(cfg, source)
  if not flipped then return end   -- 슬라이더를 끄는 동안 여러 번 와도 표시가 바뀔 때만 알린다
  local name = obs.obs_source_get_name(source)
  if diff == "" then
    set_status(T.t("props_unmarked", name))
  else
    set_status(T.t("props_marked", name, diff))
  end
end

local function on_source_activate(cd)
  if cfg == nil or collection_loading then return end
  local source = obs.calldata_source(cd, "source")
  if not U.is_media(source) then return end
  P.arm_cover(cfg, source)
end

local function on_frontend_event(event)
  if event == obs.OBS_FRONTEND_EVENT_SCENE_COLLECTION_CHANGING then
    collection_loading = true
    P.reset()
  elseif event == obs.OBS_FRONTEND_EVENT_SCENE_COLLECTION_CHANGED or event == obs.OBS_FRONTEND_EVENT_FINISHED_LOADING then
    collection_loading = false
    P.reset()
    S.remember_all()
  elseif (event == obs.OBS_FRONTEND_EVENT_PREVIEW_SCENE_CHANGED or event == obs.OBS_FRONTEND_EVENT_STUDIO_MODE_ENABLED)
      and cfg ~= nil and not collection_loading then
    P.scan_now(cfg)
  end
end

-- ================= 속성 창 =================
local function button(fn)
  return function()
    U.safe(fn)
    return true
  end
end

local function add_defaults_group(props)
  local group = obs.obs_properties_create()
  for _, opt in ipairs(C.BOOL_OPTIONS) do
    obs.obs_properties_add_bool(group, C.K_DEFAULT_PREFIX .. opt.key, T.t("label_" .. opt.key))
  end
  obs.obs_properties_add_int_slider(group, C.K_DEFAULT_PREFIX .. C.SPEED_KEY, T.t("speed_label"), C.SPEED_MIN, C.SPEED_MAX, 1)
  local auto = obs.obs_properties_add_bool(group, C.K_AUTO_NEW, T.t("auto_new"))
  obs.obs_property_set_long_description(auto, T.t("auto_new_desc"))
  local all = obs.obs_properties_add_button(group, "apply_all", T.t("apply_all"), function(p)
    U.safe(apply_all)
    U.safe(R.refresh, cfg, p)
    return true
  end)
  obs.obs_property_set_long_description(all, T.t("apply_all_desc"))
  obs.obs_properties_add_group(props, "grp_defaults", T.t("grp_defaults"), obs.OBS_GROUP_NORMAL, group)
end

local function add_preview_group(props)
  local group = obs.obs_properties_create()
  local first = obs.obs_properties_add_bool(group, C.K_FIRST_FRAME, T.t("first_frame"))
  obs.obs_property_set_long_description(first, T.t("first_frame_desc"))
  local rewind = obs.obs_properties_add_bool(group, C.K_REWIND_ON_END, T.t("rewind"))
  obs.obs_property_set_long_description(rewind, T.t("rewind_desc"))
  obs.obs_properties_add_button(group, "prime_all", T.t("prime_all_btn"), button(prime_all))
  obs.obs_properties_add_group(props, "grp_preview", T.t("grp_preview"), obs.OBS_GROUP_NORMAL, group)
end

-- ================= OBS 스크립트 진입점 =================
function script_description()
  return T.t("description")
end

function script_defaults(settings)
  for _, opt in ipairs(C.BOOL_OPTIONS) do
    obs.obs_data_set_default_bool(settings, C.K_DEFAULT_PREFIX .. opt.key, opt.default)
  end
  obs.obs_data_set_default_int(settings, C.K_DEFAULT_PREFIX .. C.SPEED_KEY, C.SPEED_DEFAULT)
  obs.obs_data_set_default_bool(settings, C.K_AUTO_NEW, true)
  obs.obs_data_set_default_bool(settings, C.K_FIRST_FRAME, true)
  obs.obs_data_set_default_bool(settings, C.K_REWIND_ON_END, false)
  obs.obs_data_set_default_string(settings, C.K_STATUS, T.t("status_idle"))
  with_updater("defaults", settings)
end

function script_properties()
  local props = obs.obs_properties_create()
  add_defaults_group(props)
  U.safe(R.add_editor, cfg, props)
  U.safe(R.add_list, cfg, props)
  add_preview_group(props)
  with_updater("build", props, cfg)
  obs.obs_properties_add_text(props, C.K_STATUS, T.t("status_label"), obs.OBS_TEXT_INFO)
  obs.obs_properties_add_button(props, "refresh_rows", T.t("refresh"), function(p)
    U.safe(R.refresh, cfg, p)
    return true
  end)
  return props
end

function script_update(settings)
  cfg = settings
  R.bind(settings, set_status)
  with_updater("update", settings)
end

local function register_hotkey(name, label, fn)
  hotkey_ids[name] = obs.obs_hotkey_register_frontend(name, label, function(pressed)
    if pressed then U.safe(fn) end
  end)
  local arr = obs.obs_data_get_array(cfg, name)
  obs.obs_hotkey_load(hotkey_ids[name], arr)
  obs.obs_data_array_release(arr)
end

-- OBS 를 켤 때는 스크립트가 장면 모음보다 먼저 올라온다(2026-12-03 실측: '불러옴' 로그 뒤에 소스 생성).
-- 장면이 아직 없으면 불러오는 중으로 보고 FINISHED_LOADING 까지 기존 소스를 '새 소스'로 오인하지 않게 한다
local function scenes_exist()
  local scenes = obs.obs_frontend_get_scenes()
  if scenes == nil then return false end
  local count = #scenes
  obs.source_list_release(scenes)
  return count > 0
end

function script_load(settings)
  cfg = settings
  R.bind(settings, set_status)
  collection_loading = not scenes_exist()
  register_hotkey(C.HOTKEY_APPLY_ALL, T.t("hotkey_apply_all"), apply_all)
  register_hotkey(C.HOTKEY_PRIME_ALL, T.t("hotkey_prime_all"), prime_all)
  obs.signal_handler_connect(obs.obs_get_signal_handler(), "source_create", function(cd) U.safe(on_source_create, cd) end)
  obs.signal_handler_connect(obs.obs_get_signal_handler(), "source_update", function(cd) U.safe(on_source_update, cd) end)
  obs.signal_handler_connect(obs.obs_get_signal_handler(), "source_activate", function(cd) U.safe(on_source_activate, cd) end)
  if not collection_loading then S.remember_all() end
  obs.obs_frontend_add_event_callback(function(event) U.safe(on_frontend_event, event) end)
  obs.timer_add(function() U.safe(tick) end, C.TICK_MS)
  with_updater("load", settings)
  U.log("loaded v%s (OBS %s) — © 2026 studio dandance, all rights reserved", V.VERSION, obs.obs_get_version_string())
end

function script_save(settings)
  for name, id in pairs(hotkey_ids) do
    local arr = obs.obs_hotkey_save(id)
    obs.obs_data_set_array(settings, name, arr)
    obs.obs_data_array_release(arr)
  end
end

function script_unload()
  with_updater("unload")
  P.reset()
  cfg = nil
end
