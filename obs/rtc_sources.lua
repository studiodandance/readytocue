-- ReadyToCue — https://github.com/studiodandance/readytocue
-- Copyright (c) 2026 studio dandance (studiodandance@gmail.com). All rights reserved.
-- License: ReadyToCue License (LICENSE) — 무료 사용만 허락, 수정·재배포·판매 금지. 이 표기를 지우지 말 것.
-- rtc_sources.lua — 미디어 소스 모으기, 설정 값 읽기·쓰기, 개별 지정 표시(속성 창에서 직접 바꾼 소스 자동 지정 포함)
local obs = obslua
local C = require("rtc_const")
local U = require("rtc_util")
local T = require("rtc_i18n")

local M = {}

-- 스크립트가 마지막으로 보거나 쓴 값(uuid -> 값). 속성 창에서 사용자가 바꿨는지 가르는 기준
local known = {}

-- 모든 미디어 소스(이름순). 돌려받은 목록은 release_all 로 놓아야 한다
function M.collect_all()
  local list = {}
  local sources = obs.obs_enum_sources()
  if sources ~= nil then
    for _, source in ipairs(sources) do
      if U.is_media(source) then table.insert(list, obs.obs_source_get_ref(source)) end
    end
    obs.source_list_release(sources)
  end
  table.sort(list, function(a, b) return obs.obs_source_get_name(a) < obs.obs_source_get_name(b) end)
  return list
end

function M.release_all(list)
  for _, source in ipairs(list) do obs.obs_source_release(source) end
end

-- 스크립트 설정의 '전체 설정' 값
function M.default_values(cfg)
  local values = {}
  for _, opt in ipairs(C.BOOL_OPTIONS) do
    values[opt.key] = obs.obs_data_get_bool(cfg, C.K_DEFAULT_PREFIX .. opt.key)
  end
  values[C.SPEED_KEY] = obs.obs_data_get_int(cfg, C.K_DEFAULT_PREFIX .. C.SPEED_KEY)
  return values
end

-- 소스의 지금 값(사용자가 안 바꾼 값은 OBS 기본값)
function M.read_values(source)
  return U.with_settings(source, function(data)
    local values = {}
    for _, opt in ipairs(C.BOOL_OPTIONS) do values[opt.key] = obs.obs_data_get_bool(data, opt.key) end
    values[C.SPEED_KEY] = obs.obs_data_get_int(data, C.SPEED_KEY)
    return values
  end)
end

function M.differs(values, target)
  for key, value in pairs(target) do
    if values[key] ~= value then return true end
  end
  return false
end

-- 사용자가 이 소스의 설정 항목을 하나라도 직접 정했는가(새로 만든 소스 판별용)
function M.has_any_user_value(source)
  return U.with_settings(source, function(data)
    for _, opt in ipairs(C.BOOL_OPTIONS) do
      if obs.obs_data_has_user_value(data, opt.key) then return true end
    end
    return obs.obs_data_has_user_value(data, C.SPEED_KEY)
  end)
end

-- 다른 값만 쓴다. skip_restarting = 송출 중(active)이면 재생을 처음부터 다시 여는 값은 건너뜀
-- 돌려줌: 바꾼 값 수, 건너뛴 값 수
function M.apply_values(source, target, skip_restarting)
  local current = M.read_values(source)
  local active = obs.obs_source_active(source)
  local diff = obs.obs_data_create()
  local changed, skipped = 0, 0
  for key, value in pairs(target) do
    if current[key] ~= value then
      if skip_restarting and active and C.RESTARTING_KEYS[key] then
        skipped = skipped + 1
      else
        if type(value) == "boolean" then obs.obs_data_set_bool(diff, key, value) else obs.obs_data_set_int(diff, key, value) end
        changed = changed + 1
      end
    end
  end
  if changed > 0 then obs.obs_source_update(source, diff) end
  obs.obs_data_release(diff)
  M.remember(source)   -- 스크립트가 쓴 값은 사용자 변경으로 보지 않는다(OBS 의 update 신호는 나중에 온다)
  return changed, skipped
end

function M.remember(source)
  known[obs.obs_source_get_uuid(source)] = M.read_values(source)
end

-- 장면 모음을 다 불러왔을 때: 지금 값을 기준으로 삼는다
function M.remember_all()
  known = {}
  local list = M.collect_all()
  for _, source in ipairs(list) do M.remember(source) end
  M.release_all(list)
end

-- 개별 지정 표시(소스 비공개 설정) 읽기·쓰기
function M.is_individual(source)
  local data = obs.obs_source_get_private_settings(source)
  local on = obs.obs_data_get_bool(data, C.PRIVATE_INDIVIDUAL)
  obs.obs_data_release(data)
  return on
end

function M.set_individual(source, on)
  local data = obs.obs_source_get_private_settings(source)
  if on then obs.obs_data_set_bool(data, C.PRIVATE_INDIVIDUAL, true) else obs.obs_data_erase(data, C.PRIVATE_INDIVIDUAL) end
  obs.obs_data_release(data)
end

-- values 가 target 과 다른 항목을 짧게("루프 켬 · 속도 120%"). 같으면 ""
function M.diff_text(values, target)
  local parts = {}
  for _, opt in ipairs(C.BOOL_OPTIONS) do
    if values[opt.key] ~= target[opt.key] then
      table.insert(parts, T.t("short_" .. opt.key) .. " " .. T.t(values[opt.key] and "on" or "off"))
    end
  end
  if values[C.SPEED_KEY] ~= target[C.SPEED_KEY] then
    table.insert(parts, string.format("%s %d%%", T.t("speed_short"), values[C.SPEED_KEY]))
  end
  return table.concat(parts, C.LIST_SEPARATOR)
end

-- 스크립트 밖(속성 창 등)에서 관리 항목이 바뀌었으면 개별 지정 표시를 맞춘다: 전체 설정과 다르면 지정, 같으면 풂.
-- 돌려줌: nil(관리 항목 변화 없음, 파일 경로만 바꾼 경우 등) 또는 전체 설정과 다른 점(""=같음), 표시가 바뀌었는지
function M.note_user_change(cfg, source)
  local uuid = obs.obs_source_get_uuid(source)
  local values = M.read_values(source)
  local before = known[uuid]
  known[uuid] = values
  if before == nil or not M.differs(values, before) then return nil end
  local diff = M.diff_text(values, M.default_values(cfg))
  local was = M.is_individual(source)
  M.set_individual(source, diff ~= "")
  return diff, was ~= (diff ~= "")
end

-- 개별 지정이 아닌 소스에 기본값을 쓰고 결과 문장을 돌려준다
function M.apply_defaults(cfg, list)
  local target = M.default_values(cfg)
  local touched, skipped, kept = 0, 0, 0
  for _, source in ipairs(list) do
    if M.is_individual(source) then
      kept = kept + 1
    else
      local changed, skip = M.apply_values(source, target, true)
      if changed > 0 then touched = touched + 1 end
      skipped = skipped + skip
    end
  end
  local text = T.t("apply_result", #list, touched)
  if kept > 0 then
    text = text .. T.t("apply_kept", kept)
  end
  if skipped > 0 then
    text = text .. T.t("apply_skipped", skipped)
  end
  return text
end

return M
