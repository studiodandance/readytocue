-- ReadyToCue — https://github.com/studiodandance/readytocue
-- Copyright (c) 2026 studio dandance (studiodandance@gmail.com). All rights reserved.
-- License: ReadyToCue License (LICENSE) — 무료 사용만 허락, 수정·재배포·판매 금지. 이 표기를 지우지 말 것.
-- rtc_upd_store.lua — update/ 폴더 저장소 (PLAN [56], 설계 §6.1·§6.2): state.txt 읽기·쓰기, 팩 풀기(1틱 1파일), files.txt, 판 정리.
-- (auto-chroma obs/ac_upd_store.lua 에서 이식, 2026-12-03. 로직 동일 — 이름·배포 주소·머리글만 mm 으로)
-- 모든 파일·폴더 접근은 rtc_fs 로만 한다(한글 경로). 오류는 던지지 않고 nil, 사유 / false 로 돌려준다(받은 글·파일은 믿지 않는다).
-- 배치(dir = <설치 폴더>/update): state.txt · versions.txt(설치된 판 목록, 오래된 순) · versions/<판>/ (파일 + files.txt) · versions/<판>.part/ (풀기 중)
-- 풀기: begin_unpack(팩 크기·SHA·머리 검사, .part 만들기) → unpack_step 을 틱마다 호출(파일 1개 + 파일 SHA 검사, 마지막 틱이 files.txt 쓰고 .part → 판 폴더)
--       파일 SHA 가 틀리면 .part 를 통째로 지우고 사유를 돌려준다.
local fs = require("rtc_fs")
local sha = require("rtc_upd_sha")
local manifest = require("rtc_upd_manifest")

local M = {}

local STATE_FILE, STATE_HEADER = "state.txt", "rtc-state 1"
local VERSIONS_FILE, VERSIONS_DIR, FILES_LIST, PART_SUFFIX, TMP_SUFFIX = "versions.txt", "versions", "files.txt", ".part", ".tmp"
local VERIFIED_YES, VERIFIED_NO = "yes", "no"
local MAX_ERROR_CHARS = 200
-- 온전한 UTF-8 글자만 남긴다. Lua 는 오류 문구의 긴 경로를 바이트로 잘라('...폴더') 한글이 깨질 수 있다(스텁·rtc_upd_store 에 같은 함수)
local function valid_utf8(s)
  local out, i, n = {}, 1, #s
  while i <= n do
    local c = s:byte(i)
    local len = c < 0x80 and 1 or (c >= 0xC2 and c < 0xE0) and 2 or (c >= 0xE0 and c < 0xF0) and 3 or (c >= 0xF0 and c < 0xF5) and 4 or 0
    local ok = len > 0 and i + len - 1 <= n
    for k = i + 1, i + len - 1 do
      local b = s:byte(k)
      if not b or b < 0x80 or b >= 0xC0 then ok = false end
    end
    if ok then
      out[#out + 1] = s:sub(i, i + len - 1)
      i = i + len
    else
      i = i + 1
    end
  end
  return table.concat(out)
end
local UTF8_BOM = "\239\187\191"
local PENDING_FORMAT = "%d@%.2f"

local function join(dir, ...) return dir .. "/" .. table.concat({ ... }, "/") end
local function plain_name(core_name) return (core_name:gsub("^" .. manifest.CORE_PREFIX, "")) end

-- 원자적 쓰기: .tmp 에 쓰고 rename (실패하면 .tmp 를 지우고 false, 옛 파일은 그대로)
local function write_atomic(path, text)
  local tmp = path .. TMP_SUFFIX
  if not fs.write(tmp, text) then return false end
  if fs.rename(tmp, path) then return true end
  fs.remove(tmp)
  return false
end

function M.pending_token(pid, started) return string.format(PENDING_FORMAT, pid, started) end

-- ---------- state ----------
local function default_state()
  return { active = "", previous = "", verified = true, pending = "", bad = {}, skip = {}, offered = nil, last_check = 0, last_error = "" }
end

local function version_or_empty(v) return manifest.valid_version(v) and v or "" end

local FIELD_READERS = {
  active = function(s, v) s.active = version_or_empty(v) end,
  previous = function(s, v) s.previous = version_or_empty(v) end,
  verified = function(s, v) s.verified = (v == VERIFIED_YES) end,
  pending = function(s, v) s.pending = v:match("^%d+@[%d.]+$") and v or "" end,
  bad = function(s, v) if manifest.valid_version(v) then s.bad[v] = true end end,
  skip = function(s, v) if manifest.valid_version(v) then s.skip[v] = true end end,
  offered = function(s, v)
    local ver, date, note = v:match("^(%d+%.%d+%.%d+) (%d%d%d%d%-%d%d%-%d%d) '(.*)'$")
    if ver then s.offered = { version = ver, date = date, note = note } end
  end,
  last_check = function(s, v) s.last_check = tonumber(v) or 0 end,
  last_error = function(s, v) s.last_error = valid_utf8(valid_utf8(v):sub(1, MAX_ERROR_CHARS)) end,
}

function M.read_state(dir)
  local state = default_state()
  local text = fs.read(join(dir, STATE_FILE))
  if type(text) ~= "string" then return state end
  local first = true
  for line in (text .. "\n"):gmatch("(.-)\n") do
    line = line:gsub("%s+$", "")
    if first then
      if line ~= STATE_HEADER then return default_state() end
      first = false
    else
      local key, value = line:match("^(%S+) ?(.*)$")
      if key and FIELD_READERS[key] then FIELD_READERS[key](state, value) end
    end
  end
  return state
end

local function one_line(s) return valid_utf8((tostring(s or ""):gsub("[\r\n]+", " "))) end

local function sorted_keys(set)
  local keys = {}
  for k in pairs(set or {}) do keys[#keys + 1] = k end
  table.sort(keys)
  return keys
end

function M.write_state(dir, state)
  local lines = { STATE_HEADER, "active " .. (state.active or ""), "previous " .. (state.previous or ""),
    "verified " .. (state.verified == false and VERIFIED_NO or VERIFIED_YES), "pending " .. (state.pending or "") }
  for _, v in ipairs(sorted_keys(state.bad)) do lines[#lines + 1] = "bad " .. v end
  for _, v in ipairs(sorted_keys(state.skip)) do lines[#lines + 1] = "skip " .. v end
  local o = state.offered
  if o then lines[#lines + 1] = string.format("offered %s %s '%s'", o.version, o.date, one_line(o.note)) end
  lines[#lines + 1] = "last_check " .. string.format("%d", state.last_check or 0)
  lines[#lines + 1] = "last_error " .. one_line(state.last_error)
  return write_atomic(join(dir, STATE_FILE), table.concat(lines, "\n") .. "\n")
end

-- ---------- 설치된 판 목록 ----------
function M.list_versions(dir)
  local out = {}
  for line in ((fs.read(join(dir, VERSIONS_FILE)) or "") .. "\n"):gmatch("(.-)\n") do
    line = line:gsub("%s+$", "")
    if manifest.valid_version(line) then out[#out + 1] = line end
  end
  return out
end

local function write_versions(dir, list)
  return write_atomic(join(dir, VERSIONS_FILE), #list > 0 and table.concat(list, "\n") .. "\n" or "")
end

function M.version_dir(dir, version) return join(dir, VERSIONS_DIR, version) end
function M.part_dir(dir, version) return join(dir, VERSIONS_DIR, version .. PART_SUFFIX) end

-- ---------- 폴더 지우기 ----------
-- 폴더 안 파일 이름들(files.txt 가 있으면 그 이름 + 알려 준 이름)을 지우고 폴더를 지운다. 폴더가 없으면 true
local function remove_dir_with(path, names)
  if not fs.exists(path) then return true end
  local listed = fs.read(join(path, FILES_LIST))
  for line in ((listed or "") .. "\n"):gmatch("(.-)\n") do
    local name = line:match("^(%S+) ")
    if name then fs.remove(join(path, name)) end
  end
  for _, name in ipairs(names or {}) do fs.remove(join(path, name)) end
  fs.remove(join(path, FILES_LIST))
  return fs.rmdir(path)
end

local function manifest_names(m)
  local names = {}
  for _, e in ipairs(m.files) do names[#names + 1] = plain_name(e.name) end
  return names
end

function M.remove_version(dir, version)
  if not manifest.valid_version(version) then return false end
  return remove_dir_with(M.version_dir(dir, version))
end

-- keep = {[판]=true}. 목록의 나머지 판 폴더를 지운다(못 지운 판은 목록에 남겨 다음에 다시 시도)
function M.prune(dir, keep)
  local left, all_ok = {}, true
  for _, v in ipairs(M.list_versions(dir)) do
    if keep[v] or not M.remove_version(dir, v) then
      left[#left + 1] = v
      all_ok = all_ok and keep[v] == true
    end
  end
  return write_versions(dir, left) and all_ok
end

-- ---------- 검사 ----------
function M.verify_version(dir, version)
  if not manifest.valid_version(version) then return nil, "bad version name" end
  local base = M.version_dir(dir, version)
  local listed = fs.read(join(base, FILES_LIST))
  if listed == nil then return nil, FILES_LIST .. " missing" end
  local count = 0
  for line in (listed .. "\n"):gmatch("(.-)\n") do
    local name, want = line:match("^(%S+) (%x+)$")
    if name then
      count = count + 1
      local data = fs.read(join(base, name))
      if data == nil then return nil, name .. " missing" end
      if sha.hex(data) ~= want then return nil, name .. " SHA mismatch" end
    end
  end
  if count == 0 then return nil, FILES_LIST .. " is empty" end
  return true
end

-- ---------- 풀기 ----------
local function check_pack(m, pack)
  if type(pack) ~= "string" or not m or not manifest.valid_version(m.version) then return nil, "bad pack or manifest" end
  if pack:sub(1, #manifest.PACK_MAGIC) ~= manifest.PACK_MAGIC then return nil, "pack header (RTCPK1) missing" end
  if #pack ~= m.pack.size then return nil, "pack size mismatch" end
  local got, err = sha.hex(pack)
  if got ~= m.pack.sha256 then return nil, err or "pack SHA mismatch" end
  for _, e in ipairs(m.files) do
    if not manifest.valid_core_name(e.name) then return nil, "bad file name: " .. tostring(e.name) end
  end
  return true
end

function M.begin_unpack(dir, m, pack)
  local ok, err = check_pack(m, pack)
  if not ok then return nil, err end
  local names = manifest_names(m)
  local part, final = M.part_dir(dir, m.version), M.version_dir(dir, m.version)
  if not remove_dir_with(part, names) then return nil, "could not remove the previous .part folder" end
  if not remove_dir_with(final, names) then return nil, "could not remove the existing version folder" end
  if not fs.mkdirs(part) then return nil, "could not create the .part folder" end
  return { dir = dir, m = m, pack = pack, index = 1, offset = #manifest.PACK_MAGIC + 1, part = part, final = final, names = names }
end

local function abort(job, reason)
  remove_dir_with(job.part, job.names)
  job.failed = reason
  return nil, reason
end

-- 풀기 도중 취소(방송 시작·내림): .part 를 지운다. 끝난·실패한 작업은 그대로
function M.abort_unpack(job) if job and not job.done and not job.failed then abort(job, "cancelled") end end

local function finish(job)
  local lines = {}
  for _, e in ipairs(job.m.files) do lines[#lines + 1] = plain_name(e.name) .. " " .. e.sha256 end
  if not fs.write(join(job.part, FILES_LIST), table.concat(lines, "\n") .. "\n") then return abort(job, "could not write " .. FILES_LIST) end
  if not fs.rename(job.part, job.final) then return abort(job, "could not rename the .part folder") end
  local list = M.list_versions(job.dir)
  local seen = false
  for _, v in ipairs(list) do seen = seen or v == job.m.version end
  if not seen then list[#list + 1] = job.m.version end
  write_versions(job.dir, list)
  job.done = true
  return true
end

-- 틱마다 호출: 파일 1개를 풀고 SHA 를 본다. 반환 = true(전부 끝) | false(더 있음) | nil, 사유
function M.unpack_step(job)
  if job.done then return true end
  if job.failed then return nil, job.failed end
  local e = job.m.files[job.index]
  local chunk = job.pack:sub(job.offset, job.offset + e.size - 1)
  local name = plain_name(e.name)
  if #chunk ~= e.size or sha.hex(chunk) ~= e.sha256 then return abort(job, name .. " SHA mismatch") end
  if chunk:sub(1, #UTF8_BOM) == UTF8_BOM then return abort(job, name .. " starts with a BOM") end
  if not fs.write(join(job.part, name), chunk) then return abort(job, "could not write " .. name) end
  job.index, job.offset = job.index + 1, job.offset + e.size
  if job.index > #job.m.files then return finish(job) end
  return false
end

return M
