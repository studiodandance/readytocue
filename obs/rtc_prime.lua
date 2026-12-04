-- ReadyToCue — https://github.com/studiodandance/readytocue
-- Copyright (c) 2026 studio dandance (studiodandance@gmail.com). All rights reserved.
-- License: ReadyToCue License (LICENSE) — 무료 사용만 허락, 수정·재배포·판매 금지. 이 표기를 지우지 말 것.
-- rtc_prime.lua — 송출 전 미디어에 첫 화면 띄우기, 끝난 미디어를 첫 화면으로 되감기
-- 방식: 재생(restart) → 일시정지 → 0초로 이동. 일시정지 중 이동하면 OBS 가 그 프레임을 바로 그린다(media.c seek_to → v_seek_cb).
-- 송출로 넘어가면 OBS 의 activate → restart 가 재생 스레드를 재설정해 일시정지가 풀리고 처음부터 재생된다.
-- 대상: 스튜디오 모드 미리보기 장면 안에서 눈이 켜진 미디어만(장면 속 장면·그룹 포함).
--   멀티뷰·프로젝터에만 보이는 다른 장면의 영상은 열지 않는다(영상마다 메모리·CPU 를 쓰므로).
local obs = obslua
local C = require("rtc_const")
local U = require("rtc_util")
local S = require("rtc_sources")

local M = {}

local jobs = {}            -- uuid -> { step, started_ms, rewind }
local last_prime_ms = {}   -- uuid -> 마지막으로 첫 화면을 띄운 시각
local fails = {}           -- uuid -> 띄웠는데 곧바로 다시 빈 횟수(파일 오류로 무한 반복 방지)
local tick_count = 0

local function file_settings(source)
  return U.with_settings(source, function(data)
    local has_file = obs.obs_data_get_bool(data, C.KEY_IS_LOCAL_FILE) and obs.obs_data_get_string(data, C.KEY_LOCAL_FILE) ~= ""
    return has_file, obs.obs_data_get_bool(data, C.KEY_RESTART_ON_ACTIVATE)
  end)
end

-- 미리보기 장면 안에서 눈이 켜진 미디어 소스 uuid 집합. 스튜디오 모드가 아니면 빈 집합
local function add_visible_media(scene_source, found, seen)
  local scene = obs.obs_scene_from_source(scene_source) or obs.obs_group_from_source(scene_source)
  if scene == nil then return end
  local items = obs.obs_scene_enum_items(scene)
  if items == nil then return end
  for _, item in ipairs(items) do
    if obs.obs_sceneitem_visible(item) then
      local source = obs.obs_sceneitem_get_source(item)
      local uuid = obs.obs_source_get_uuid(source)
      if U.is_media(source) then
        found[uuid] = true
      elseif not seen[uuid] then   -- 같은 장면이 여러 번 들어 있어도 한 번만(서로 넣은 장면이 있어도 끝난다)
        seen[uuid] = true
        add_visible_media(source, found, seen)
      end
    end
  end
  obs.sceneitem_list_release(items)
end

local function preview_media()
  local found = {}
  local preview = obs.obs_frontend_get_current_preview_scene()
  if preview == nil then return found end
  add_visible_media(preview, found, { [obs.obs_source_get_uuid(preview)] = true })
  obs.obs_source_release(preview)
  return found
end

local function is_idle(state)
  return state == obs.OBS_MEDIA_STATE_NONE or state == obs.OBS_MEDIA_STATE_STOPPED or state == obs.OBS_MEDIA_STATE_ENDED
end

-- 띄울 이유: REASON_PREVIEW(송출 전 미리보기) / REASON_REWIND(끝난 뒤 첫 화면) / nil
local function reason_for(cfg, source, in_preview)
  local first_frame = obs.obs_data_get_bool(cfg, C.K_FIRST_FRAME)
  local rewind = obs.obs_data_get_bool(cfg, C.K_REWIND_ON_END)
  if not (first_frame or rewind) then return nil end
  local state = obs.obs_source_media_get_state(source)
  local has_file, restarts = file_settings(source)
  if not has_file then return nil end
  -- '활성화되면 다시 시작'이 꺼진 소스는 송출로 넘어가도 처음부터 재생되지 않으므로 멈춰 두면 안 된다
  if first_frame and in_preview and restarts and is_idle(state) and not obs.obs_source_active(source) then
    return C.REASON_PREVIEW
  end
  if rewind and state == obs.OBS_MEDIA_STATE_ENDED then return C.REASON_REWIND end
  return nil
end

local function start_job(uuid, reason, now)
  if jobs[uuid] ~= nil or (fails[uuid] or 0) >= C.PRIME_MAX_FAILS then return end
  local last = last_prime_ms[uuid]
  if last ~= nil and now - last < C.PRIME_COOLDOWN_MS then
    fails[uuid] = (fails[uuid] or 0) + 1
    return
  end
  jobs[uuid] = { step = 1, started_ms = now, rewind = reason == C.REASON_REWIND }
end

local function pause_at_start(source)
  obs.obs_source_media_play_pause(source, true)
  obs.obs_source_media_set_time(source, 0)
end

-- 한 단계 진행. 돌려줌: 일을 계속할지
local function step_job(uuid, job, source, now)
  if not obs.obs_source_showing(source) then return false end
  if not job.rewind and obs.obs_source_active(source) then return false end   -- 그새 송출로 나갔으면 OBS 재생에 맡긴다
  if now - job.started_ms < C.PRIME_STEPS_MS[job.step] then return true end
  if job.step == 1 then
    obs.obs_source_media_restart(source)
    pause_at_start(source)
  elseif obs.obs_source_media_get_state(source) == obs.OBS_MEDIA_STATE_PAUSED then
    pause_at_start(source)   -- 멱등. 사용자가 그새 재생을 눌렀으면(PLAYING) 건드리지 않는다
  else
    return false
  end
  job.step = job.step + 1
  if job.step <= #C.PRIME_STEPS_MS then return true end
  last_prime_ms[uuid] = now
  U.log("first frame shown: %s", obs.obs_source_get_name(source))
  return false
end

local function run_jobs(now)
  for uuid, job in pairs(jobs) do
    local source = U.get_source_by_uuid(uuid)
    local keep = false
    if source ~= nil then
      keep = step_job(uuid, job, source, now)
      obs.obs_source_release(source)
    end
    if not keep then jobs[uuid] = nil end
  end
end

local function scan(cfg, now)
  local targets = preview_media()
  local list = S.collect_all()
  for _, source in ipairs(list) do
    local uuid = obs.obs_source_get_uuid(source)
    if obs.obs_source_active(source) or not targets[uuid] then
      -- 송출에 나갔거나 미리보기에서 빠지면 실패 기록을 잊는다. 송출 빠른 왕복(1.5초 안)을 파일 오류로 오인하지 않게
      fails[uuid], last_prime_ms[uuid] = nil, nil
    end
    if obs.obs_source_showing(source) then
      local reason = reason_for(cfg, source, targets[uuid] == true)
      if reason ~= nil then start_job(uuid, reason, now) end
    end
  end
  S.release_all(list)
end

-- 미리보기 장면이 바뀌었을 때: 다음 점검을 기다리지 않고 바로 찾아 첫 단계를 돌린다
function M.scan_now(cfg)
  local now = U.now_ms()
  scan(cfg, now)
  run_jobs(now)
end

-- 스크립트 타이머(TICK_MS)마다 부른다
function M.tick(cfg)
  local now = U.now_ms()
  tick_count = tick_count + 1
  if tick_count % C.SCAN_EVERY_TICKS == 0 then scan(cfg, now) end
  run_jobs(now)
end

-- 미리보기 장면에서 눈이 켜져 있고 송출 중이 아닌 미디어에 첫 화면을 다시 띄운다. 돌려줌: 대상 수
function M.prime_all()
  M.reset()
  local targets = preview_media()
  local list = S.collect_all()
  local now = U.now_ms()
  local count = 0
  for _, source in ipairs(list) do
    local has_file = file_settings(source)
    if has_file and targets[obs.obs_source_get_uuid(source)] and not obs.obs_source_active(source) then
      jobs[obs.obs_source_get_uuid(source)] = { step = 1, started_ms = now, rewind = false }
      count = count + 1
    end
  end
  S.release_all(list)
  return count
end

function M.reset()
  jobs, last_prime_ms, fails = {}, {}, {}
end

return M
