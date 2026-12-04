-- ReadyToCue — https://github.com/studiodandance/readytocue
-- Copyright (c) 2026 studio dandance (studiodandance@gmail.com). All rights reserved.
-- License: ReadyToCue License (LICENSE) — 무료 사용만 허락, 수정·재배포·판매 금지. 이 표기를 지우지 말 것.
-- readytocue.lua (스텁) — 미디어 소스 일괄 설정 설치 폴더 맨 위에 두는 진입 파일. OBS 도구 > 스크립트에는 이 파일을 추가한다.
-- 업데이트로 바뀌지 않는다. 실제 코드는 core/ 또는 update/versions/<판>/ 의 같은 이름 파일이다.
-- (auto-chroma obs/stub/ac_stub.lua 에서 이식, 2026-12-03. 로직 동일 — 진입 1개(readytocue.lua), 판 파일 rtc_version.lua)
-- 판 폴더(core/ 또는 update/versions/<판>/)를 골라 사전 컴파일 검사 뒤 그 폴더의 같은 이름 진입 파일을 실행한다. 자기 이름 = debug.getinfo(1,"S").source 끝 조각(F23).
-- update/disable(빈 파일도 됨: 존재로 판단) → core(W31). 같은 세션(session.txt 의 pid@시작 시각)은 판 고정. 첫 시도 = state 의 pending. 다음 시작 때 pending 이 다른 프로세스고 앞 세션 진입이 모두 ok 가 아니면 이전 판. 실행 중 오류는 같은 세션 대체 없이 다음 시작부터 이전 판(F27·F28). package.path 의 스크립트 폴더 항목은 지운다(F24).
-- 파일은 libobs UTF-8 FFI 로만(한글 경로). rtc_ 모듈 호출·전역 error() 금지(OBS 가 error 를 무력화). 시험 이음새: 전역 RTC_STUB_IO = { read, write, rename, exists, process_id }.
local obs, ffi = obslua, require("ffi")
local STUB_VERSION, TAG = 1, "[rtc-upd] "
local STATE_HEADER, CORE, YES, NO = "rtc-state 1", "core", "yes", "no"
local FILES_LIST, EDITION_FILE, TMP_SUFFIX, STATUS_START, STATUS_OK = "files.txt", "rtc_version.lua", ".tmp", "start", "ok"
local VERSION_STEP, WIN_UNITS_PER_SEC, USEC_PER_SEC, TOKEN_FORMAT, MAX_ERROR_CHARS = 1000, 10000000, 1000000, "%d@%.2f", 200
local MAC_MIB, MAC_BUF_BYTES, MAC_USEC_OFFSET = { 1, 14, 1 }, 1024, 8   -- CTL_KERN·KERN_PROC·KERN_PROC_PID, kinfo_proc 맨 앞 = p_starttime(timeval)
local dir = script_path()   -- 전역 함수(obslua 표에 없음, A5 실측)
if not dir:find("[/\\]$") then dir = dir .. "/" end
local self_name = (debug.getinfo(1, "S").source:match("([^/\\]+)$")) or "?"
local STATE_PATH, SESSION_PATH, DISABLE_PATH = dir .. "update/state.txt", dir .. "update/session.txt", dir .. "update/disable"
local function warn(text) obs.script_log(obs.LOG_WARNING, TAG .. text) end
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
local function one_line(text) return valid_utf8(valid_utf8((tostring(text):gsub("%s+", " "))):sub(1, MAX_ERROR_CHARS)) end

-- ---------- 파일·프로세스 (libobs FFI) ----------
local function make_native_io()
  pcall(ffi.cdef, [[char *os_quick_read_utf8_file(const char *path); void bfree(void *ptr);
bool os_quick_write_utf8_file(const char *path, const char *str, size_t len, bool marker); int os_rename(const char *old_path, const char *new_path); bool os_file_exists(const char *path);]])
  local function usable(lib) return (pcall(function() return lib.os_quick_read_utf8_file, lib.os_quick_write_utf8_file, lib.os_rename, lib.os_file_exists, lib.bfree end)) end
  local loaded_ok, loaded = pcall(ffi.load, "obs")
  local lib = (usable(ffi.C) and ffi.C) or (loaded_ok and usable(loaded) and loaded) or nil
  if lib == nil then return nil end
  return {
    read = function(path)
      local p = lib.os_quick_read_utf8_file(path)
      if p == nil then return nil end
      local text = ffi.string(p); lib.bfree(p)
      return text
    end,
    write = function(path, text) return lib.os_quick_write_utf8_file(path, text, #text, false) == true end,
    rename = function(a, b) return lib.os_rename(a, b) == 0 end,
    exists = function(path) return lib.os_file_exists(path) == true end,   -- 빈 파일은 read 가 NULL 이라 존재 여부는 따로(비상 스위치 disable)
  }
end
-- pid@시작 시각(초): 윈도우 GetProcessTimes, 맥 sysctl kern.proc (PID 재사용 대비, §15-1). 시작 시각을 못 얻으면 pid@0
local function native_process_token()
  local ok, token = pcall(function()
    if ffi.os == "Windows" then
      pcall(ffi.cdef, "unsigned long GetCurrentProcessId(void); void *GetCurrentProcess(void); int GetProcessTimes(void *h, uint64_t *c, uint64_t *e, uint64_t *k, uint64_t *u);")
      local created, scratch = ffi.new("uint64_t[1]"), ffi.new("uint64_t[3]")
      ffi.C.GetProcessTimes(ffi.C.GetCurrentProcess(), created, scratch, scratch + 1, scratch + 2)
      return string.format(TOKEN_FORMAT, tonumber(ffi.C.GetCurrentProcessId()), tonumber(created[0]) / WIN_UNITS_PER_SEC)
    end
    pcall(ffi.cdef, "int getpid(void); int sysctl(int *name, unsigned int namelen, void *oldp, size_t *oldlenp, void *newp, size_t newlen);")
    local pid = ffi.C.getpid()
    local mib = ffi.new("int[4]", MAC_MIB[1], MAC_MIB[2], MAC_MIB[3], pid)
    local buf, len = ffi.new("uint8_t[?]", MAC_BUF_BYTES), ffi.new("size_t[1]", MAC_BUF_BYTES)
    if ffi.C.sysctl(mib, 4, buf, len, nil, 0) ~= 0 then return string.format(TOKEN_FORMAT, pid, 0) end
    local sec, usec = tonumber(ffi.cast("int64_t*", buf)[0]), tonumber(ffi.cast("int32_t*", buf + MAC_USEC_OFFSET)[0])
    return string.format(TOKEN_FORMAT, pid, sec + usec / USEC_PER_SEC)
  end)
  return ok and token or string.format(TOKEN_FORMAT, 0, 0)
end
local fsio = rawget(_G, "RTC_STUB_IO") or make_native_io() or {}
local function read(path) return fsio.read and fsio.read(path) or nil end
local function write(path, text)   -- 임시 파일에 쓰고 이름을 바꾼다(원자적, §6.2)
  if not fsio.write then return false end
  return fsio.write(path .. TMP_SUFFIX, text) == true and fsio.rename(path .. TMP_SUFFIX, path) == true
end

-- ---------- state.txt: 줄 목록(모르는 줄 skip·offered·last_check 는 그대로 보존 — rtc_upd_store 가 다룬다) ----------
local function read_state()
  local lines = {}
  for line in (read(STATE_PATH) or ""):gmatch("[^\r\n]+") do lines[#lines + 1] = line end
  if lines[1] ~= STATE_HEADER then return {} end   -- 머리가 틀리면 기본값(rtc_upd_store 와 같다)
  table.remove(lines, 1)
  return lines
end
local function find(st, key)
  for i, line in ipairs(st) do
    if line:match("^(%S+)") == key then return i end
  end
end
local function get(st, key) local i = find(st, key); return i and st[i]:match("^%S+ ?(.*)$") or "" end
local function set(st, key, value) st[find(st, key) or (#st + 1)] = key .. " " .. value end
local function save_state(st) return write(STATE_PATH, STATE_HEADER .. "\n" .. table.concat(st, "\n") .. (#st > 0 and "\n" or "")) end
-- 판을 바꿔 적는다: bad_list 의 판은 bad 에(core 제외), active=to(core 면 빈 값), 확인된 판으로 본다
local function switch_to(st, to, bad_list, reason)
  for _, ver in ipairs(bad_list) do
    local seen = ver == CORE
    for _, line in ipairs(st) do seen = seen or line == "bad " .. ver end
    if not seen then st[#st + 1] = "bad " .. ver end
  end
  set(st, "active", to == CORE and "" or to)
  set(st, "previous", "")
  set(st, "verified", YES)
  set(st, "pending", "")
  if reason then set(st, "last_error", one_line(reason)) end
  save_state(st)
  return to
end
local function previous_or_core(st) return get(st, "previous") ~= "" and get(st, "previous") or CORE end
local function version_key(text)   -- x.y.z → 숫자(각 자리 < 1000)
  local a, b, c = tostring(text):match("^(%d+)%.(%d+)%.(%d+)$")
  return a and (tonumber(a) * VERSION_STEP + tonumber(b)) * VERSION_STEP + tonumber(c)
end
local function is_newer(a, b) return version_key(a) ~= nil and version_key(b) ~= nil and version_key(a) > version_key(b) end

-- ---------- session.txt: 첫 줄 "<pid@시각> <판>", 다음 줄들 "<진입 이름> start|ok" ----------
local function session_all_ok(text)   -- 앞 세션 진입이 하나 이상이고 모두 ok (rtc_upd_ui 없는 설치의 확인 대용, §6.3-8)
  local body = (text or ""):match("^[^\n]*\n(.*)$") or ""
  return body:find(" " .. STATUS_OK .. "\n", 1, true) ~= nil and body:find(" " .. STATUS_START .. "\n", 1, true) == nil
end
local function mark_session(name, status)
  local kept = {}
  for line in (read(SESSION_PATH) or ""):gmatch("[^\r\n]+") do
    if line:sub(1, #name + 1) ~= name .. " " then kept[#kept + 1] = line end
  end
  kept[#kept + 1] = name .. " " .. status
  write(SESSION_PATH, table.concat(kept, "\n") .. "\n")
end

-- ---------- 판 고르기 ----------
local function version_dir(ver) return ver == CORE and (dir .. "core/") or (dir .. "update/versions/" .. ver .. "/") end
-- 반환 = 판, 방식(disable·reset·pinned·verified·first_try·confirmed·rollback)
local function pick_version(me, st)
  if (fsio.exists and fsio.exists(DISABLE_PATH)) or read(DISABLE_PATH) ~= nil then return CORE, "disable" end
  local active = get(st, "active")
  local core_ver = (read(dir .. "core/" .. EDITION_FILE) or ""):match('VERSION%s*=%s*"(%d+%.%d+%.%d+)"')
  if active ~= "" and core_ver and is_newer(core_ver, active) then   -- 수동 재설치로 core 가 더 높아짐(강등 방지, W31)
    for i = #st, 1, -1 do st[i] = nil end
    warn("bundled version " .. core_ver .. " is newer than " .. active .. "; update state was reset")
    return switch_to(st, CORE, {}), "reset"
  end
  local session = read(SESSION_PATH)
  local token, pinned = (session or ""):match("^(%S+) (%S+)")
  if token == me then return pinned, "pinned" end
  local ver = active ~= "" and active or CORE
  if ver == CORE or get(st, "verified") ~= NO then return ver, "verified" end
  local pending = get(st, "pending")
  if pending == "" or pending == me then   -- 첫 시도
    set(st, "pending", me)
    save_state(st)
    return ver, "first_try"
  end
  if token == pending and session_all_ok(session) then   -- 앞 시작이 끝까지 떴다
    set(st, "verified", YES)
    set(st, "pending", "")
    save_state(st)
    return ver, "confirmed"
  end
  return switch_to(st, previous_or_core(st), { ver }, "new version " .. ver .. " did not finish starting last time"), "rollback"
end
-- 사전 컴파일 검사: 진입 파일과 files.txt 의 파일이 다 있고 .lua 가 실행 없이 컴파일되는지(실행 전이라 같은 세션 대체가 안전). core 는 진입 파일만
local function check_version(ver)
  local vdir, names = version_dir(ver), { self_name }
  local list = ver == CORE and "" or read(vdir .. FILES_LIST)
  if list == nil then return false end
  for line in list:gmatch("[^\r\n]+") do names[#names + 1] = line:match("^(%S+)") end
  for _, name in ipairs(names) do
    local src = read(vdir .. name)
    if src == nil or (name:match("%.lua$") and loadstring(src, "@" .. vdir .. name) == nil) then return false end
  end
  return true
end
-- 반환 = 실제로 쓸 판(nil = 쓸 판 없음). 실패한 판은 bad, 되돌려 쓴 판은 active
local function pick_precompiled(st, ver)
  local previous, candidates = get(st, "previous"), { ver }
  if previous ~= "" and previous ~= ver then candidates[#candidates + 1] = previous end
  if ver ~= CORE then candidates[#candidates + 1] = CORE end
  for index, cand in ipairs(candidates) do
    if check_version(cand) then
      if index == 1 then return cand end
      warn("version " .. ver .. " failed the pre-check — starting " .. cand)
      return switch_to(st, cand, { unpack(candidates, 1, index - 1) }, "pre-check failed: " .. ver)
    end
  end
  return nil
end

-- ---------- 실행 ----------
local function clean_package_path()   -- 스크립트 폴더 항목 제거(F24: OBS 가 script_path()/?.lua 를 붙임). 역슬래시도 같은 경로로 본다
  local prefix, kept = dir:gsub("\\", "/"), {}
  for entry in package.path:gmatch("[^;]+") do
    if entry:gsub("\\", "/"):sub(1, #prefix) ~= prefix then kept[#kept + 1] = entry end
  end
  package.path = table.concat(kept, ";")
end
-- 등록 뒤일 수 있어 같은 세션 대체는 하지 않는다 → state 만 이전 판으로, 다음 시작부터 적용
local function note_runtime_error(ver, err)
  warn("runtime error: " .. one_line(err))
  local st = read_state()
  if ver == CORE or get(st, "active") ~= ver then return end   -- core 는 내릴 곳이 없고, 다른 진입 스크립트가 이미 처리했을 수 있다
  local back = switch_to(st, previous_or_core(st), { ver }, "runtime error " .. ver .. ": " .. tostring(err))
  warn("new version " .. ver .. " hit a runtime error — it will return to " .. back .. " when OBS restarts")
end
local function run_entry(ver)
  local path = version_dir(ver) .. self_name
  local src = read(path)
  local fn, compile_err = src and loadstring(src, "@" .. path)
  if not fn then return false, compile_err or "entry file missing" end
  local ok, err = pcall(fn)
  if not ok then return false, err end
  local original = rawget(_G, "script_load")
  if type(original) ~= "function" then return mark_session(self_name, STATUS_OK) or true end
  _G.script_load = function(settings)   -- 정상 반환 때만 ok 를 남긴다(§6.3-8)
    local load_ok, load_err = pcall(original, settings)
    if load_ok then mark_session(self_name, STATUS_OK) else note_runtime_error(ver, load_err) end
  end
  return true
end
local function start()
  local me = (fsio.process_id or native_process_token)()
  local st = read_state()
  local ver, mode = pick_version(me, st)
  local final = mode == "pinned" and ver or pick_precompiled(st, ver)
  if final == nil then return warn("no usable version found (check the core folder)") end
  if mode ~= "pinned" then write(SESSION_PATH, me .. " " .. final .. "\n") end
  mark_session(self_name, STATUS_START)
  clean_package_path()
  _G.RTC_CODE_DIR, _G.RTC_STUB_VERSION = version_dir(final), STUB_VERSION
  local ok, err = run_entry(final)
  if not ok then note_runtime_error(final, err) end
end
function script_description() return "ReadyToCue (stub) — © 2026 studio dandance. All rights reserved." end   -- 진입 파일이 같은 이름으로 덮어쓴다
local started, start_err = pcall(start)
if not started then warn("stub error: " .. one_line(start_err)) end
