-- ReadyToCue — https://github.com/studiodandance/readytocue
-- Copyright (c) 2026 studio dandance (studiodandance@gmail.com). All rights reserved.
-- License: ReadyToCue License (LICENSE) — 무료 사용만 허락, 수정·재배포·판매 금지. 이 표기를 지우지 말 것.
-- rtc_util.lua — 로그·오류 감싸기·시간·소스 설정 읽기 같은 공용 도구
local obs = obslua
local C = require("rtc_const")

local M = {}

function M.log(fmt, ...)
  obs.script_log(obs.LOG_INFO, C.LOG_PREFIX .. string.format(fmt, ...))
end

function M.warn(fmt, ...)
  obs.script_log(obs.LOG_WARNING, C.LOG_PREFIX .. string.format(fmt, ...))
end

-- 콜백 오류가 스크립트를 멈추지 않게 로그만 남긴다
function M.safe(fn, ...)
  local ok, err = pcall(fn, ...)
  if not ok then M.warn("error: %s", tostring(err)) end
  return ok
end

function M.now_ms()
  return obs.os_gettime_ns() / C.NS_PER_MS
end

function M.is_media(source)
  return source ~= nil and obs.obs_source_get_unversioned_id(source) == C.SOURCE_ID
end

-- OBS 30 이상. 돌려받은 소스는 obs_source_release 로 놓아야 한다
function M.get_source_by_uuid(uuid)
  if obs.obs_get_source_by_uuid == nil then return nil end
  return obs.obs_get_source_by_uuid(uuid)
end

-- 소스 설정을 읽고 바로 놓는다. fn 의 반환값을 모두 돌려준다(여러 개여도)
function M.with_settings(source, fn)
  local data = obs.obs_source_get_settings(source)
  local results = { fn(data) }
  obs.obs_data_release(data)
  return unpack(results)
end

return M
