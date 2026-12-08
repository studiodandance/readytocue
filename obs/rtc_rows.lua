-- ReadyToCue — https://github.com/studiodandance/readytocue
-- Copyright (c) 2026 studio dandance (studiodandance@gmail.com). All rights reserved.
-- License: ReadyToCue License (LICENSE) — 무료 사용만 허락, 수정·재배포·판매 금지. 이 표기를 지우지 말 것.
-- rtc_rows.lua — 스크립트 속성 창의 '개별 설정' 칸과 그 바로 아래 '개별 지정된 소스' 묶음
-- 개별 설정: 소스를 고르면 그 소스의 지금 값이 칸에 보이고, '이 소스에 적용'으로 그 소스에만 쓴다.
--   전체 설정과 다르면 개별 지정으로 표시해 '모든 미디어 소스에 적용'이 건너뛴다(같으면 표시를 푼다).
-- 목록: 개별 지정된 소스마다 ✕ 버튼 하나. 누르면 전체 설정 값으로 되돌리고 표시를 푼다.
-- OBS 스크립트 창은 바깥(소스 속성 창)에서 소스가 바뀌어도 저절로 다시 그려지지 않는다(창은 처음 열 때 한 번 만들고, 닫아도 숨기기만 함).
--   그래서 이 창에서 체크박스·드롭다운·버튼을 건드리면 목록도 같이 다시 만든다(M.touch·M.watch). 슬라이더는 끄는 중에 다시 그리면 드래그가 끊겨 제외.
local obs = obslua
local C = require("rtc_const")
local U = require("rtc_util")
local S = require("rtc_sources")
local T = require("rtc_i18n")

local M = {}

local list_uuids = {}   -- ✕ 버튼 번호 -> 소스 uuid
local list_count = 0
local bound_cfg = nil   -- 스크립트 설정(버튼 콜백은 설정을 받지 않으므로 묶어 둔다)
local set_status = function() end

local function ind_key(key) return C.K_IND_PREFIX .. key end

-- 버튼·변경 콜백이 받는 props 가 묶음 안쪽일 수 있어 맨 위까지 올라간다
local function top(props)
  local parent = obs.obs_properties_get_parent and obs.obs_properties_get_parent(props)
  while parent ~= nil do
    props = parent
    parent = obs.obs_properties_get_parent(props)
  end
  return props
end

local function selected_source(cfg)
  local uuid = obs.obs_data_get_string(cfg, C.K_IND_SOURCE)
  if uuid == "" then return nil end
  return U.get_source_by_uuid(uuid)
end

-- 개별 칸의 값
local function ind_values(cfg)
  local values = {}
  for _, opt in ipairs(C.BOOL_OPTIONS) do values[opt.key] = obs.obs_data_get_bool(cfg, ind_key(opt.key)) end
  values[C.SPEED_KEY] = obs.obs_data_get_int(cfg, ind_key(C.SPEED_KEY))
  return values
end

-- 고른 소스의 지금 값을 개별 칸에 옮긴다
local function load_selected(cfg)
  local source = selected_source(cfg)
  if source == nil then return end
  local values = S.read_values(source)
  obs.obs_source_release(source)
  for _, opt in ipairs(C.BOOL_OPTIONS) do obs.obs_data_set_bool(cfg, ind_key(opt.key), values[opt.key]) end
  obs.obs_data_set_int(cfg, ind_key(C.SPEED_KEY), values[C.SPEED_KEY])
end

-- 드롭다운 항목(이름순, 개별 지정이면 표시). 고른 소스가 사라졌으면 첫 소스를 고른다
local function fill_choices(cfg, prop)
  obs.obs_property_list_clear(prop)
  local list = S.collect_all()
  local current = obs.obs_data_get_string(cfg, C.K_IND_SOURCE)
  local found = false
  for _, source in ipairs(list) do
    local uuid = obs.obs_source_get_uuid(source)
    local name = obs.obs_source_get_name(source)
    if S.is_individual(source) then name = name .. T.t("ind_mark") end
    obs.obs_property_list_add_string(prop, name, uuid)
    if uuid == current then found = true end
  end
  if not found then
    obs.obs_data_set_string(cfg, C.K_IND_SOURCE, #list > 0 and obs.obs_source_get_uuid(list[1]) or "")
    load_selected(cfg)
  end
  S.release_all(list)
end

-- ================= 동작(상태 문장을 돌려준다) =================
-- 값을 쓰고(송출 중이면 처음부터 다시 여는 값은 건너뜀) 실제 값 기준으로 개별 지정 표시를 맞춘다.
-- 돌려줌: 전체 설정과 다른 점(""=같음), 건너뛴 값 수
local function write(cfg, source, values)
  local _, skipped = S.apply_values(source, values, true)
  local diff = S.diff_text(S.read_values(source), S.default_values(cfg))
  S.set_individual(source, diff ~= "")
  return diff, skipped
end

local function skipped_note(skipped)
  if skipped == 0 then return "" end
  return T.t("skipped_note", skipped)
end

function M.apply_selected(cfg)
  local source = selected_source(cfg)
  if source == nil then return T.t("no_source") end
  local name = obs.obs_source_get_name(source)
  local diff, skipped = write(cfg, source, ind_values(cfg))
  obs.obs_source_release(source)
  if diff == "" then return T.t("unmark_same", name) .. skipped_note(skipped) end
  return T.t("applied", name, diff) .. skipped_note(skipped)
end

function M.revert(cfg, uuid)
  local source = U.get_source_by_uuid(uuid)
  if source == nil then return T.t("not_found") end
  local name = obs.obs_source_get_name(source)
  local diff, skipped = write(cfg, source, S.default_values(cfg))
  obs.obs_source_release(source)
  if diff ~= "" then return T.t("still_differs", name, diff) .. skipped_note(skipped) end
  return T.t("reverted", name)
end

-- ================= 속성 창 =================
local rebuild

-- script_update 마다 부른다. status_fn(text) = '결과' 칸에 쓰기
function M.bind(cfg, status_fn)
  bound_cfg = cfg
  set_status = status_fn
end

local function on_source_changed(props, prop, settings)
  U.safe(rebuild, settings, top(props))   -- 고른 소스의 값을 칸에 옮기고 목록도 다시
  return true
end

-- 이 창의 다른 칸·버튼을 건드렸을 때: 드롭다운 표시와 목록만 다시 만든다(개별 칸 값은 고치는 중일 수 있어 그대로)
function M.touch(props)
  if bound_cfg ~= nil and props ~= nil then U.safe(rebuild, bound_cfg, top(props), true) end
  return true
end
local function on_touch(props) return M.touch(props) end
-- 체크박스·드롭다운에 붙인다: 바꾸면 OBS 가 창을 다시 그리며(변경 콜백이 true) 목록이 최신이 된다
function M.watch(prop) obs.obs_property_set_modified_callback(prop, on_touch) end

local function on_refresh(props)
  U.safe(rebuild, bound_cfg, top(props))
  return true
end

local function on_apply(props)
  U.safe(function() set_status(M.apply_selected(bound_cfg)) end)
  U.safe(rebuild, bound_cfg, top(props))
  return true
end

local function on_revert(props, prop)
  local uuid = list_uuids[tonumber(string.match(obs.obs_property_name(prop), "(%d+)$"))]
  if uuid ~= nil then U.safe(function() set_status(M.revert(bound_cfg, uuid)) end) end
  U.safe(rebuild, bound_cfg, top(props))
  return true
end

-- '개별 설정' 묶음
function M.add_editor(cfg, props)
  local group = obs.obs_properties_create()
  local pick = obs.obs_properties_add_list(group, C.K_IND_SOURCE, T.t("source_label"), obs.OBS_COMBO_TYPE_LIST, obs.OBS_COMBO_FORMAT_STRING)
  fill_choices(cfg, pick)
  obs.obs_property_set_modified_callback(pick, on_source_changed)
  for _, opt in ipairs(C.BOOL_OPTIONS) do M.watch(obs.obs_properties_add_bool(group, ind_key(opt.key), T.t("label_" .. opt.key))) end
  obs.obs_properties_add_int_slider(group, ind_key(C.SPEED_KEY), T.t("speed_label"), C.SPEED_MIN, C.SPEED_MAX, 1)
  obs.obs_properties_add_button(group, "ind_apply", T.t("apply_this"), on_apply)
  obs.obs_properties_add_group(props, "grp_individual", T.t("grp_individual"), obs.OBS_GROUP_NORMAL, group)
end

-- '개별 지정된 소스' 묶음 안을 채운다(content = 묶음 안쪽 속성)
local function fill_list(cfg, content)
  list_uuids, list_count = {}, 0
  local defaults = S.default_values(cfg)
  local list = S.collect_all()
  local labels = {}
  for _, source in ipairs(list) do
    if S.is_individual(source) then
      local diff = S.diff_text(S.read_values(source), defaults)
      list_count = list_count + 1
      list_uuids[list_count] = obs.obs_source_get_uuid(source)
      labels[list_count] = string.format("✕  %s — %s", obs.obs_source_get_name(source), diff ~= "" and diff or T.t("same_as_global"))
    end
  end
  S.release_all(list)
  -- 정보 칸은 왼쪽에 이름, 오른쪽에 설정 값을 보이므로 문장은 값으로 넣는다
  local info = list_count == 0 and T.t("list_none") or T.t("list_count", list_count)
  obs.obs_data_set_string(cfg, C.K_LIST_INFO, info)
  obs.obs_properties_add_text(content, C.K_LIST_INFO, T.t("list_label"), obs.OBS_TEXT_INFO)
  for n = 1, list_count do obs.obs_properties_add_button(content, C.LIST_PREFIX .. n, labels[n], on_revert) end
end

-- '개별 지정된 소스' 묶음. '개별 설정' 바로 다음에 부른다. 맨 위 = 안내·'목록 새로고침'(다시 만들 때 지우지 않음), 그 아래 = 목록
function M.add_list(cfg, props)
  local content = obs.obs_properties_create()
  obs.obs_data_set_string(cfg, C.K_LIST_HINT, T.t("list_hint"))
  obs.obs_properties_add_text(content, C.K_LIST_HINT, "", obs.OBS_TEXT_INFO)
  obs.obs_properties_add_button(content, C.K_REFRESH, T.t("refresh"), on_refresh)
  fill_list(cfg, content)
  obs.obs_properties_add_group(props, C.K_LIST_GROUP, T.t("grp_list"), obs.OBS_GROUP_NORMAL, content)
end

-- 드롭다운(개별 표시)·개별 칸 값·목록을 다시 만든다. props = 맨 위 속성
-- 개별 칸도 다시 읽는다: 고른 소스를 ✕ 나 전체 적용으로 바꿨는데 옛 값이 남아 있으면 '이 소스에 적용'이 옛 값을 다시 쓴다
-- keep_values = true 면 개별 칸 값은 그대로 둔다(다른 칸을 건드렸을 뿐일 때)
rebuild = function(cfg, props, keep_values)
  local pick = obs.obs_properties_get(props, C.K_IND_SOURCE)
  if pick ~= nil then fill_choices(cfg, pick) end
  if not keep_values then load_selected(cfg) end
  local group = obs.obs_properties_get(props, C.K_LIST_GROUP)
  if group == nil then return end
  local content = obs.obs_property_group_content(group)
  obs.obs_properties_remove_by_name(content, C.K_LIST_INFO)
  for n = 1, list_count do obs.obs_properties_remove_by_name(content, C.LIST_PREFIX .. n) end
  fill_list(cfg, content)
end

function M.refresh(cfg, props)
  rebuild(cfg, top(props))
end

return M
