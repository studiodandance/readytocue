-- ReadyToCue — https://github.com/studiodandance/readytocue
-- Copyright (c) 2026 studio dandance (studiodandance@gmail.com). All rights reserved.
-- License: ReadyToCue License (LICENSE) — 무료 사용만 허락, 수정·재배포·판매 금지. 이 표기를 지우지 말 것.
-- fake_obs.lua — 시험용 가짜 obslua. rtc_sources·rtc_rows 가 쓰는 함수만 흉내 낸다(OBS 없이 luajit 으로)
local C = require("rtc_const")

local obs = {}
obs.LOG_INFO, obs.LOG_WARNING = 300, 200
obs.OBS_GROUP_NORMAL, obs.OBS_TEXT_INFO = 1, 3
obs.OBS_COMBO_TYPE_LIST, obs.OBS_COMBO_FORMAT_STRING = 2, 3
obs.logs = {}

function obs.script_log(_, text) table.insert(obs.logs, text) end
function obs.os_gettime_ns() return 0 end
obs.locale = "ko-KR"   -- 기존 시험은 한국어 문구로 확인한다(영어는 test_individual.lua 끝에서 따로)
function obs.obs_get_locale() return obs.locale end

-- ---------- obs_data: 사용자 값 + 기본값 ----------
local function new_data(defaults) return { values = {}, defaults = defaults or {} } end
local function get(d, k)
  if d.values[k] ~= nil then return d.values[k] end
  return d.defaults[k]
end
obs.obs_data_create = function() return new_data() end
obs.obs_data_release = function() end
obs.obs_data_get_bool = function(d, k) return get(d, k) == true end
obs.obs_data_get_int = function(d, k) return get(d, k) or 0 end
obs.obs_data_get_string = function(d, k) return get(d, k) or "" end
obs.obs_data_set_bool = function(d, k, v) d.values[k] = v end
obs.obs_data_set_int = function(d, k, v) d.values[k] = v end
obs.obs_data_set_string = function(d, k, v) d.values[k] = v end
obs.obs_data_erase = function(d, k) d.values[k] = nil end
obs.obs_data_has_user_value = function(d, k) return d.values[k] ~= nil end
obs.new_data = new_data

-- ---------- 소스 ----------
local sources = {}   -- uuid -> 소스
local MEDIA_DEFAULTS = { [C.SPEED_KEY] = C.SPEED_DEFAULT }
for _, opt in ipairs(C.BOOL_OPTIONS) do MEDIA_DEFAULTS[opt.key] = opt.default end

function obs.add_source(name, uuid, id)
  local s = { name = name, uuid = uuid, id = id or C.SOURCE_ID, settings = new_data(MEDIA_DEFAULTS),
              private = new_data(), active = false }
  sources[uuid] = s
  return s
end
obs.sources = sources

obs.obs_enum_sources = function()
  local list = {}
  for _, s in pairs(sources) do table.insert(list, s) end
  return list
end
obs.source_list_release = function() end
obs.obs_source_get_unversioned_id = function(s) return s.id end
obs.obs_source_get_ref = function(s) return s end
obs.obs_source_release = function() end
obs.obs_source_get_name = function(s) return s.name end
obs.obs_source_get_uuid = function(s) return s.uuid end
obs.obs_get_source_by_uuid = function(uuid) return sources[uuid] end
obs.obs_source_get_settings = function(s) return s.settings end
obs.obs_source_get_private_settings = function(s) return s.private end
obs.obs_source_active = function(s) return s.active end
obs.obs_source_update = function(s, diff)
  for k, v in pairs(diff.values) do s.settings.values[k] = v end
end

-- ---------- 속성 ----------
local function new_props(parent) return { list = {}, parent = parent } end
obs.obs_properties_create = function() return new_props() end
obs.obs_properties_get_parent = function(p) return p.parent end

local function add(props, prop)
  prop.parent = props
  table.insert(props.list, prop)
  return prop
end
obs.obs_properties_add_bool = function(p, name, desc) return add(p, { name = name, desc = desc, kind = "bool" }) end
obs.obs_properties_add_int_slider = function(p, name, desc) return add(p, { name = name, desc = desc, kind = "int" }) end
obs.obs_properties_add_text = function(p, name, desc) return add(p, { name = name, desc = desc, kind = "text" }) end
obs.obs_properties_add_button = function(p, name, desc, cb) return add(p, { name = name, desc = desc, kind = "button", cb = cb }) end
obs.obs_properties_add_list = function(p, name, desc) return add(p, { name = name, desc = desc, kind = "list", items = {} }) end
obs.obs_properties_add_group = function(p, name, desc, _, group)
  group.parent = p
  return add(p, { name = name, desc = desc, kind = "group", content = group })
end
obs.obs_property_list_clear = function(prop) prop.items = {} end
obs.obs_property_list_add_string = function(prop, label, value) table.insert(prop.items, { label = label, value = value }) end
obs.obs_property_set_modified_callback = function(prop, cb) prop.modified = cb end
obs.obs_property_set_long_description = function(prop, text) prop.long = text end
obs.obs_property_name = function(prop) return prop.name end
obs.obs_property_group_content = function(prop) return prop.content end

-- 묶음 안까지 찾는다(OBS 와 같게)
local function find(props, name)
  for i, prop in ipairs(props.list) do
    if prop.name == name then return prop, props, i end
    if prop.kind == "group" then
      local found, owner, idx = find(prop.content, name)
      if found then return found, owner, idx end
    end
  end
  return nil
end
obs.obs_properties_get = function(props, name) return (find(props, name)) end
obs.obs_properties_remove_by_name = function(props, name)
  local _, owner, idx = find(props, name)
  if owner then table.remove(owner.list, idx) end
end

-- 버튼 누르기: OBS 처럼 그 버튼이 든 묶음의 props 를 넘긴다(맨 위가 아닐 수 있음)
function obs.click(props, name)
  local prop, owner = find(props, name)
  assert(prop, "버튼 없음: " .. name)
  return prop.cb(owner, prop)
end

return obs
