-- ReadyToCue — https://github.com/studiodandance/readytocue
-- Copyright (c) 2026 studio dandance (studiodandance@gmail.com). All rights reserved.
-- License: ReadyToCue License (LICENSE) — 무료 사용만 허락, 수정·재배포·판매 금지. 이 표기를 지우지 말 것.
-- rtc_upd_manifest.lua — 업데이트 매니페스트 읽기·검사 (PLAN [54], 설계 §6.4·§6.5). 순수 함수만(파일·네트워크·OBS 호출 없음, 오류는 던지지 않고 nil, 사유).
-- (auto-chroma obs/ac_upd_manifest.lua 에서 이식, 2026-12-03. 로직 동일 — 이름·배포 주소·머리글만 mm 으로)
-- 형식·상수 SSOT = tools/pack_manifest.py (아래 상수는 tests/test_pack_manifest.py 가 같은 값인지 고정).
-- parse(text, {allow_test_host}) -> 표 | nil, 사유 · check(표, {active, bad, skip, obs_version, stub_version}) -> true | nil, 코드, 사유
-- compare_versions(a, b) -> -1|0|1 (숫자 비교, 1.2.10 > 1.2.9) · valid_core_name(이름): 저장소(풀기)도 같은 허용식을 쓰게 공개
local M = {}

local HEADER = "rtc-manifest 1"
local CHANNEL_STABLE = "stable"
local CORE_PREFIX = "core/"
local PACK_MAGIC = "RTCPK1\n"
local PUBLIC_HOST = "github.com"
local MAX_FILES = 64
local MAX_STUBS = 3
local MAX_PACK_BYTES = 2097152
local MAX_NOTES = 3
local MAX_NOTE_CHARS = 80
local MAX_TEXT_BYTES, SHA_HEX_LEN = 65536, 64
local TEST_HOSTS = { ["127.0.0.1"] = true, localhost = true }
local CORE_EXTENSIONS = { ".lua", ".effect" }

M.PACK_MAGIC, M.CORE_PREFIX, M.MAX_FILES, M.MAX_PACK_BYTES = PACK_MAGIC, CORE_PREFIX, MAX_FILES, MAX_PACK_BYTES
M.PUBLIC_HOST, M.TEST_HOSTS, M.MAX_TEXT_BYTES = PUBLIC_HOST, TEST_HOSTS, MAX_TEXT_BYTES   -- 받기 모듈(rtc_upd_net)이 같은 호스트 허용식을 쓴다
local function utf8_len(s)
  local _, n = s:gsub("[^\128-\191]", "")
  return n
end
local function split_lines(text)
  local out = {}
  for line in (text .. "\n"):gmatch("(.-)\n") do
    line = line:gsub("%s+$", "")   -- CR·끝 공백 제거
    if line ~= "" then out[#out + 1] = line end
  end
  return out
end
local function version_parts(v)
  if type(v) ~= "string" then return nil end
  local a, b, c = v:match("^(%d+)%.(%d+)%.(%d+)$")
  if not a then return nil end
  return { tonumber(a), tonumber(b), tonumber(c) }
end
function M.compare_versions(a, b)
  local pa, pb = version_parts(a), version_parts(b)
  if not pa or not pb then return nil end
  for i = 1, 3 do
    if pa[i] ~= pb[i] then return pa[i] < pb[i] and -1 or 1 end
  end
  return 0
end

function M.valid_version(v) return version_parts(v) ~= nil end
-- core/<소문자·숫자·_>.lua|.effect 만(../·하위 폴더·대문자 거절)
function M.valid_core_name(name)
  if type(name) ~= "string" or name:sub(1, #CORE_PREFIX) ~= CORE_PREFIX then return false end
  local rest = name:sub(#CORE_PREFIX + 1)
  for _, ext in ipairs(CORE_EXTENSIONS) do
    if rest:sub(-#ext) == ext and rest:sub(1, -#ext - 1):match("^[a-z0-9_]+$") then return true end
  end
  return false
end

local function valid_stub_name(n) return n:match("^[a-z0-9_]+%.lua$") ~= nil end
local function valid_pack_name(n) return n:match("^readytocue%-v[%d.]+%.pack$") ~= nil end
-- "<이름> <크기> <sha256>" 항목. name_ok(이름) 이 거짓이면 거절
local function parse_entry(rest, name_ok, what)
  local name, size, sha = rest:match("^(%S+) (%d+) (%x+)$")
  if not name or #sha ~= SHA_HEX_LEN or sha:find("%u") or not name_ok(name) then return nil, what .. " line: bad format" end
  size = tonumber(size)
  if size > MAX_PACK_BYTES then return nil, what .. " too large" end
  return { name = name, size = size, sha256 = sha }
end

local function url_ok(url, opts)
  local scheme, host, port, path = url:match("^(https?)://([^/:]+)(:?%d*)/(%S*)$")
  if not scheme or path:find("..", 1, true) then return false end
  if scheme == "https" and host == PUBLIC_HOST and port == "" then return true end
  return opts.allow_test_host == true and TEST_HOSTS[host] == true
end

-- 키별 읽기. 반환 = true | nil, 사유
local SINGLE = {
  channel = function(m, v) m.channel = v; return v == CHANNEL_STABLE or nil, "bad channel" end,
  version = function(m, v) m.version = v; return version_parts(v) ~= nil or nil, "bad version format" end,
  released = function(m, v) m.released = v; return v:match("^%d%d%d%d%-%d%d%-%d%d$") ~= nil or nil, "bad date format" end,
  min_obs = function(m, v) m.min_obs = v; return version_parts(v) ~= nil or nil, "bad min_obs format" end,
  min_stub = function(m, v) m.min_stub = tonumber(v); return v:match("^%d+$") ~= nil or nil, "bad min_stub format" end,
  url = function(m, v, opts) m.url = v; return url_ok(v, opts) or nil, "url host or format rejected" end,
}

local LISTED = {
  note = function(m, v)
    if v == "" or utf8_len(v) > MAX_NOTE_CHARS or #m.notes >= MAX_NOTES then return nil, "note too long or too many notes" end
    m.notes[#m.notes + 1] = v
    return true
  end,
  file = function(m, v)
    local e, err = parse_entry(v, M.valid_core_name, "file")
    if not e or #m.files >= MAX_FILES then return nil, err or "too many file lines" end
    m.files[#m.files + 1] = e
    return true
  end,
  stub = function(m, v)
    local e, err = parse_entry(v, valid_stub_name, "stub")
    if not e or #m.stubs >= MAX_STUBS then return nil, err or "too many stub lines" end
    m.stubs[#m.stubs + 1] = e
    return true
  end,
  pack = function(m, v)
    local e, err = parse_entry(v, valid_pack_name, "pack")
    m.pack = e
    return e and true or nil, err
  end,
}

local REQUIRED = { "channel", "version", "released", "min_obs", "min_stub", "url" }
-- 전체 일관성: 필수 줄·이름 중복·팩 이름·팩 크기 = 매직 + 파일 크기 합계
local function validate(m)
  for _, key in ipairs(REQUIRED) do
    if m[key] == nil then return nil, "missing required line: " .. key end
  end
  if not m.pack or #m.files == 0 then return nil, "missing required line: pack/file" end
  if m.pack.name ~= "readytocue-v" .. m.version .. ".pack" then return nil, "pack name does not match the version" end
  local total, names = #PACK_MAGIC, {}
  for _, e in ipairs(m.files) do
    if names[e.name] then return nil, "duplicate file name" end
    names[e.name], total = true, total + e.size
  end
  if total ~= m.pack.size then return nil, "pack size does not match the sum of file sizes" end
  return m
end

function M.parse(text, opts)
  opts = opts or {}
  if type(text) ~= "string" or #text > MAX_TEXT_BYTES then return nil, "manifest is missing or too large" end
  local lines = split_lines(text)
  if lines[1] ~= HEADER then return nil, "bad header line" end
  if lines[#lines] ~= "end" then return nil, "missing end line (truncated)" end
  local m, seen = { notes = {}, files = {}, stubs = {} }, {}
  for i = 2, #lines - 1 do
    local key, value = lines[i]:match("^(%S+) ?(.*)$")
    local handler = SINGLE[key] or LISTED[key]
    if SINGLE[key] or key == "pack" then
      if seen[key] then return nil, "duplicate line: " .. key end
      seen[key] = true
    end
    if handler then
      local ok, err = handler(m, value, opts)
      if not ok then return nil, err end
    end
  end
  return validate(m)
end

-- 정책 검사: 제안해도 되는 판인가
function M.check(m, ctx)
  ctx = ctx or {}
  local active = ctx.active
  if active and active ~= "" and M.compare_versions(m.version, active) ~= 1 then
    return nil, "old", "not newer than the current v" .. active
  end
  if ctx.bad and ctx.bad[m.version] then return nil, "bad", "this version failed before" end
  if ctx.skip and ctx.skip[m.version] then return nil, "skip", "this version was skipped" end
  if ctx.obs_version and M.compare_versions(ctx.obs_version, m.min_obs) == -1 then
    return nil, "min_obs", "needs OBS " .. m.min_obs .. " or later"
  end
  if ctx.stub_version and ctx.stub_version < m.min_stub then
    return nil, "min_stub", "needs stub " .. m.min_stub .. " or later (reinstall)"
  end
  return true
end

return M
