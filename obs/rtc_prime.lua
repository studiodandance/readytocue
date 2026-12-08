-- ReadyToCue — https://github.com/studiodandance/readytocue
-- Copyright (c) 2026 studio dandance (studiodandance@gmail.com). All rights reserved.
-- License: ReadyToCue License (LICENSE) — 무료 사용만 허락, 수정·재배포·판매 금지. 이 표기를 지우지 말 것.
-- rtc_prime.lua — 송출 전 미디어에 첫 화면 띄우기, 끝난 미디어를 첫 화면으로 되감기
-- 방식: 재생(restart) → 일시정지 → 0초로 이동. 일시정지 중 이동하면 OBS 가 그 프레임을 바로 그린다(media.c seek_to → v_seek_cb).
-- 송출로 넘어가면 OBS 의 activate → restart 가 재생 스레드를 재설정해 일시정지가 풀리고 처음부터 재생된다.
-- 그때 OBS 가 화면을 비우며 생기는 검은 1프레임은 띄워 둔 0초 화면으로 덮는다(M.arm_cover).
-- 대상: 스튜디오 모드 미리보기 장면 안에서 눈이 켜진 미디어만(장면 속 장면·그룹 포함).
--   멀티뷰·프로젝터에만 보이는 다른 장면의 영상은 열지 않는다(영상마다 메모리·CPU 를 쓰므로).
local obs = obslua
local C = require("rtc_const")
local U = require("rtc_util")
local S = require("rtc_sources")

local M = {}

local jobs = {}            -- uuid -> { step, started_ms, rewind, ready, cursor, flush, calm, flushed }
local last_prime_ms = {}   -- uuid -> 마지막으로 첫 화면을 띄운 시각
local fails = {}           -- uuid -> 띄웠는데 곧바로 다시 빈 횟수(파일 오류로 무한 반복 방지)
local tick_count = 0
local covers = {}           -- uuid -> true: 송출로 나가며 다시 시작할 때 첫 화면으로 덮을 소스
local hooked = {}           -- uuid -> true: media_restart 신호를 이미 연결한 소스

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

-- 첫 화면이 필요한가: 멈춰 있지 않거나, 멈춰 있어도 화면이 비었거나 0초가 아닌 곳에 멈춘 경우.
-- '비활성 시 파일 닫기'가 켜져 있으면 미리보기에서 빠질 때 파일이 닫혀 화면이 비는데 상태는 PAUSED 로 남는다
local function needs_first_frame(source, state)
  if is_idle(state) then return true end
  if state ~= obs.OBS_MEDIA_STATE_PAUSED then return false end
  return obs.obs_source_get_width(source) == 0 or obs.obs_source_media_get_time(source) > C.PRIME_PLAYING_MS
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
  if first_frame and in_preview and restarts and needs_first_frame(source, state) and not obs.obs_source_active(source) then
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

-- 한 번 점검. 돌려줌: 일을 계속할지
-- 처음 여는 파일은 재생 스레드가 파일을 다 연 뒤 일시정지를 풀어 버린다(media.c mp_media_reset 의 pause = false).
-- 그래서 띄운 뒤 PRIME_WATCH_MS 동안 커서를 보고, 움직이면 바로 다시 멈춘다
local function step_job(uuid, job, source, now)
  if not obs.obs_source_showing(source) then return false end
  if not job.rewind and obs.obs_source_active(source) then return false end   -- 그새 송출로 나갔으면 OBS 재생에 맡긴다
  if job.step == 1 then
    obs.obs_source_media_restart(source)
    pause_at_start(source)
    job.step = 2
    return true
  end
  local state = obs.obs_source_media_get_state(source)
  if not job.ready then
    -- 파일을 여는 중이면(상태가 아직 NONE·ENDED 등) 기다린다. 열리자마자 재생되면(PLAYING) 다시 멈춘다.
    -- 일시정지가 잡힌 때부터 PRIME_WATCH_MS 동안 지켜본다
    if state == obs.OBS_MEDIA_STATE_PAUSED then
      job.ready, job.started_ms = true, now
    else
      if now - job.started_ms >= C.PRIME_OPEN_WAIT_MS then
        last_prime_ms[uuid] = now   -- 곧바로 다시 시도하면 실패로 세어 PRIME_MAX_FAILS 에서 멈춘다(열리지 않는 파일)
        U.log("file did not open in time: %s", obs.obs_source_get_name(source))
        return false
      end
      if state == obs.OBS_MEDIA_STATE_PLAYING then
        pause_at_start(source)
        job.flush, job.calm = true, 0
      end
      return true
    end
  end
  if state ~= obs.OBS_MEDIA_STATE_PAUSED then return false end   -- 사용자가 재생을 눌렀으면 손대지 않는다
  local cursor = obs.obs_source_media_get_time(source)
  local playing = job.cursor ~= nil and cursor > job.cursor and cursor > C.PRIME_PLAYING_MS
  job.cursor = cursor
  if playing then
    pause_at_start(source)
    job.flush, job.calm = true, 0
    return true
  end
  -- 재생 중 쌓인 프레임은 0초로 옮겨도 남아 있다가 늦게 그려진다(obs-source.c async_frames) → 비우고 0초 화면을 다시 보인다
  if job.flush then
    job.calm = cursor <= C.PRIME_PLAYING_MS and job.calm + 1 or 0   -- 0초 화면이 실제로 잡혔을 때만 센다
    if job.calm >= C.PRIME_SETTLE_CHECKS then
      obs.obs_source_output_video(source, nil)
      obs.obs_source_show_preloaded_video(source)
      job.flush, job.flushed = false, true
      U.log("flushed queued frames: %s", obs.obs_source_get_name(source))
    end
  elseif job.flushed and obs.obs_source_get_width(source) == 0 then
    -- 비울 때 보일 화면이 아직 없었으면 빈 채로 남는다(async_active 꺼짐) → 0초로 다시 옮기고 그 화면을 보인다
    pause_at_start(source)
    obs.obs_source_show_preloaded_video(source)
    U.log("blank after flush, showing again: %s", obs.obs_source_get_name(source))
    if now - job.started_ms < C.PRIME_WATCH_MS * 2 then return true end
  end
  if now - job.started_ms < C.PRIME_WATCH_MS then return true end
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

-- 송출로 나갈 때 검은 프레임 덮기.
-- OBS 는 '활성화되면 다시 시작'에서 다시 시작을 다음 틱으로 미뤘다가(media action) 처리하면서 화면을 비우고
-- (obs-ffmpeg-source.c ffmpeg_source_start → obs_source_output_video NULL) 첫 프레임을 풀 때까지 검은 화면이 1프레임 나간다.
-- 첫 화면을 띄워 둔 소스는 0초 화면이 저장돼 있으므로(seek 때) 그 소스의 media_restart 신호(비운 직후, 그리기 전)에서 다시 보인다
local function on_media_restart(cd)
  local source = obs.calldata_source(cd, "source")
  local uuid = obs.obs_source_get_uuid(source)
  if not covers[uuid] then return end
  covers[uuid] = nil
  if obs.obs_source_active(source) then obs.obs_source_show_preloaded_video(source) end
end

-- source_activate 신호에서 부른다(아직 다시 시작 전이라 커서·상태는 미리보기 때 그대로)
function M.arm_cover(cfg, source)
  if not obs.obs_data_get_bool(cfg, C.K_FIRST_FRAME) then return end
  local has_file, restarts = file_settings(source)
  if not (has_file and restarts) then return end
  if obs.obs_source_media_get_state(source) ~= obs.OBS_MEDIA_STATE_PAUSED then return end
  if obs.obs_source_media_get_time(source) > C.PRIME_PLAYING_MS then return end   -- 0초에 멈춰 있던 것만(다른 곳에 멈춘 소스는 저장된 화면이 다름)
  local uuid = obs.obs_source_get_uuid(source)
  if not hooked[uuid] then
    obs.signal_handler_connect(obs.obs_source_get_signal_handler(source), "media_restart", function(c) U.safe(on_media_restart, c) end)
    hooked[uuid] = true
  end
  covers[uuid] = true
end

-- hooked 는 지우지 않는다(신호 연결은 소스가 없어질 때까지 남으므로 다시 연결하면 두 번 불린다)
function M.reset()
  jobs, last_prime_ms, fails, covers = {}, {}, {}, {}
end

return M
