-- ReadyToCue — https://github.com/studiodandance/readytocue
-- Copyright (c) 2026 studio dandance (studiodandance@gmail.com). All rights reserved.
-- License: ReadyToCue License (LICENSE) — 무료 사용만 허락, 수정·재배포·판매 금지. 이 표기를 지우지 말 것.
-- rtc_upd_net.lua — 백그라운드 받기 프로세스 (PLAN [58], 설계 §6.5·§6.6, 스파이크 43 docs/results.md [11]).
-- (auto-chroma obs/ac_upd_net.lua 에서 이식, 2026-12-03. 로직 동일 — 이름·배포 주소·머리글만 mm 으로)
-- OBS UI·렌더 스레드를 막지 않으려고 curl 을 따로 띄우고, 호출자(rtc_upd)의 타이머가 poll 로 끝났는지만 본다(이 모듈에 타이머 없음).
--   윈도우: FFI CreateProcessW(CREATE_NO_WINDOW | EXTENDED_STARTUPINFO_PRESENT) + PROC_THREAD_ATTRIBUTE_HANDLE_LIST(출력 파일 핸들 1개) + System32\curl.exe
--   맥: /usr/bin/curl 을 sh 스크립트(.sh·.pid·.exit 를 받는 파일 옆에 둠)로 띄운다. os.execute 는 run_sh 1곳뿐(정적 시험 [66]).
-- start(주소, 받을 경로, {test}) -> 작업 | nil, 사유 · poll(작업) -> "running"|"done"|"failed"|"timeout"|"cancelled", 사유
-- read_result(작업, 최대 바이트) -> 내용 | nil, 사유(done 일 때만, 받던 파일은 항상 지움) · cancel(작업): 끝내기 + 파일 지움(여러 번 안전)
-- 공개 채널 = https + github.com 만, 시험 채널(test) = 127.0.0.1·localhost 만(http 가능). 리다이렉트도 같은 프로토콜로 제한. 오류는 던지지 않는다.
local ffi = require("ffi")
local fs = require("rtc_fs")
local manifest = require("rtc_upd_manifest")

local M = {}

local PROTO_PUBLIC, PROTO_TEST = "=https", "=http,https"
local MAX_TIME_S, MAX_FILESIZE = 120, manifest.MAX_PACK_BYTES
local TIMEOUT_GRACE_S = 10   -- curl 자신의 --max-time 이 먼저 끊어야 정상. 그래도 안 끝나면 이 여유 뒤 강제 종료
local OS_WINDOWS = "Windows"
local MAC_CURL, SYSTEM_ROOT_DEFAULT = "/usr/bin/curl", "C:\\Windows"
local URL_PATTERN = "^(https?)://([^/:]+)(:?%d*)/([%w%-._~/%%?=&+,@:]*)$"
local CREATE_NO_WINDOW, EXTENDED_STARTUPINFO_PRESENT = 0x08000000, 0x00080000
local PROC_THREAD_ATTRIBUTE_HANDLE_LIST, STARTF_USESTDHANDLES = 0x00020002, 0x00000100
local GENERIC_WRITE, SHARE_ALL, CREATE_ALWAYS, ATTR_NORMAL, CP_UTF8 = 0x40000000, 7, 2, 0x80, 65001
local WAIT_OBJECT_0, KILL_EXIT_CODE, KILL_WAIT_MS = 0, 1, 500
local STATE_RUNNING, STATE_DONE, STATE_FAILED, STATE_TIMEOUT, STATE_CANCELLED = "running", "done", "failed", "timeout", "cancelled"

local CDEF_WIN = [[
typedef struct { uint32_t nLength; void* lpSecurityDescriptor; int bInheritHandle; } AcSecAttr;
typedef struct { uint32_t cb; uint16_t *lpReserved, *lpDesktop, *lpTitle;
  uint32_t dwX, dwY, dwXSize, dwYSize, dwXCountChars, dwYCountChars, dwFillAttribute, dwFlags;
  uint16_t wShowWindow, cbReserved2; uint8_t* lpReserved2; void *hStdInput, *hStdOutput, *hStdError; } AcStartupInfo;
typedef struct { AcStartupInfo StartupInfo; void* lpAttributeList; } AcStartupInfoEx;
typedef struct { void *hProcess, *hThread; uint32_t dwProcessId, dwThreadId; } AcProcInfo;
int MultiByteToWideChar(uint32_t cp, uint32_t flags, const char* s, int n, uint16_t* out, int outn);
void* CreateFileW(const uint16_t* path, uint32_t access, uint32_t share, AcSecAttr* sa, uint32_t disp, uint32_t attrs, void* tmpl);
int CloseHandle(void* h);
int CreateProcessW(const uint16_t* app, uint16_t* cmd, AcSecAttr* pa, AcSecAttr* ta, int inherit, uint32_t flags, void* env,
                   const uint16_t* cwd, AcStartupInfo* si, AcProcInfo* pi);
int InitializeProcThreadAttributeList(void* list, uint32_t count, uint32_t flags, size_t* size);
int UpdateProcThreadAttribute(void* list, uint32_t flags, uintptr_t attr, void* value, size_t size, void* prev, size_t* retsize);
void DeleteProcThreadAttributeList(void* list);
uint32_t WaitForSingleObject(void* h, uint32_t ms);
int GetExitCodeProcess(void* h, uint32_t* code);
int TerminateProcess(void* h, uint32_t code);
]]

local active_backend, clock = nil, os.time

-- ---------- 윈도우 백엔드 ----------
local function utf16(k32, s)
  local n = k32.MultiByteToWideChar(CP_UTF8, 0, s, -1, nil, 0)
  local buf = ffi.new("uint16_t[?]", n)
  k32.MultiByteToWideChar(CP_UTF8, 0, s, -1, buf, n)
  return buf
end
local function win_command_line(curl, args)   -- 출력 "-o -" = 표준 출력 = 넘긴 파일 핸들
  return '"' .. curl .. '" ' .. table.concat(args.argv, " ") .. ' -o - "' .. args.url .. '"'
end
-- 창 없이, 핸들 목록에 출력 파일 하나만 넣어 띄운다. 반환 = 프로세스 표 | nil, 사유
local function win_spawn(k32, curl, args)
  if not fs.exists(curl) then return nil, "curl not found (automatic updates unavailable)" end
  local sa = ffi.new("AcSecAttr")
  sa.nLength, sa.bInheritHandle = ffi.sizeof(sa), 1   -- 출력 파일 핸들은 상속 가능
  local file = k32.CreateFileW(utf16(k32, (args.out:gsub("/", "\\"))), GENERIC_WRITE, SHARE_ALL, sa, CREATE_ALWAYS, ATTR_NORMAL, nil)
  if tonumber(ffi.cast("intptr_t", file)) == -1 then return nil, "could not create the download file" end
  local size = ffi.new("size_t[1]")
  k32.InitializeProcThreadAttributeList(nil, 1, 0, size)
  local list = ffi.new("uint8_t[?]", tonumber(size[0]))
  if k32.InitializeProcThreadAttributeList(list, 1, 0, size) == 0 then
    k32.CloseHandle(file)
    return nil, "could not create the process attribute list"
  end
  local handles = ffi.new("void*[1]", file)
  k32.UpdateProcThreadAttribute(list, 0, PROC_THREAD_ATTRIBUTE_HANDLE_LIST, handles, ffi.sizeof(handles), nil, nil)
  local si = ffi.new("AcStartupInfoEx")
  si.StartupInfo.cb, si.StartupInfo.dwFlags = ffi.sizeof(si), STARTF_USESTDHANDLES
  si.StartupInfo.hStdInput, si.StartupInfo.hStdOutput, si.StartupInfo.hStdError = file, file, file
  si.lpAttributeList = list
  local pi = ffi.new("AcProcInfo")
  local ok = k32.CreateProcessW(nil, utf16(k32, win_command_line(curl, args)), nil, nil, 1,
    CREATE_NO_WINDOW + EXTENDED_STARTUPINFO_PRESENT, nil, nil, ffi.cast("AcStartupInfo*", si), pi)
  k32.DeleteProcThreadAttributeList(list)
  if ok == 0 then
    k32.CloseHandle(file)
    return nil, "could not start curl"
  end
  return { file = file, process = pi.hProcess, thread = pi.hThread, handles = 1, closed = false }
end

-- k32 = kernel32 라이브러리(시험이 가짜를 넣는다), opts.curl = curl.exe 경로
function M.make_win_backend(k32, opts)
  pcall(ffi.cdef, CDEF_WIN)   -- 이미 선언돼 있으면 무시
  if not pcall(ffi.typeof, "AcStartupInfoEx") then return nil end
  local curl = (opts and opts.curl) or ((os.getenv("SystemRoot") or SYSTEM_ROOT_DEFAULT) .. "\\System32\\curl.exe")
  local b = {}
  function b.spawn(args) return win_spawn(k32, curl, args) end
  function b.exit_code(proc)
    if k32.WaitForSingleObject(proc.process, 0) ~= WAIT_OBJECT_0 then return nil end
    local code = ffi.new("uint32_t[1]")
    return k32.GetExitCodeProcess(proc.process, code) ~= 0 and tonumber(code[0]) or nil
  end
  function b.kill(proc)
    k32.TerminateProcess(proc.process, KILL_EXIT_CODE)
    k32.WaitForSingleObject(proc.process, KILL_WAIT_MS)   -- 파일을 지울 수 있게 잠깐 기다린다(상한 0.5초)
  end
  function b.close(proc)
    if proc.closed then return end
    proc.closed = true
    for _, h in ipairs({ proc.thread, proc.process, proc.file }) do k32.CloseHandle(h) end
  end
  return b
end

-- ---------- 맥 백엔드 ----------
local function shell_quote(s) return "'" .. s:gsub("'", "'\\''") .. "'" end
local function run_sh(command) return os.execute(command) end   -- os.execute 는 이 한 곳뿐

local function mmm_script(curl, args, pid_path, exit_path)
  local parts = { shell_quote(curl) }
  for _, a in ipairs(args.argv) do parts[#parts + 1] = shell_quote(a) end
  local run = table.concat(parts, " ") .. " -o " .. shell_quote(args.out) .. " " .. shell_quote(args.url) .. " &"
  return table.concat({ run, "echo $$ $! > " .. shell_quote(pid_path), "wait $!", "echo $? > " .. shell_quote(exit_path), "" }, "\n")
end
local function read_numbers(path, pattern)   -- 줄바꿈까지 적힌 것만 인정(쓰는 중인 파일을 반쯤 읽지 않음)
  local a, b = (fs.read(path) or ""):match(pattern)
  return tonumber(a), tonumber(b)
end
function M.make_mmm_backend(opts)
  local curl = (opts and opts.curl) or MAC_CURL
  local b = {}
  function b.spawn(args)
    if not fs.exists(curl) then return nil, "curl not found (automatic updates unavailable)" end
    local proc = { sh = args.out .. ".sh", pid = args.out .. ".pid", exit = args.out .. ".exit" }
    b.close(proc)   -- 앞선 찌꺼기 지우기
    if not fs.write(proc.sh, mmm_script(curl, args, proc.pid, proc.exit)) then return nil, "could not write the download script" end
    if run_sh("/bin/sh " .. shell_quote(proc.sh) .. " </dev/null >/dev/null 2>&1 &") ~= 0 then
      b.close(proc)
      return nil, "could not start curl"
    end
    return proc
  end
  function b.exit_code(proc) return (read_numbers(proc.exit, "^(%d+)\n")) end
  function b.kill(proc)
    -- sh 를 먼저 끝내야 curl 이 죽은 뒤 .exit 를 다시 쓰지 않는다. 아직 안 적혔으면 못 끝낸다(--max-time 이 끊어 준다)
    local sh_pid, curl_pid = read_numbers(proc.pid, "^(%d+) (%d+)\n")   -- "<스크립트 sh pid> <curl pid>"
    if sh_pid then run_sh(string.format("kill %d %d >/dev/null 2>&1", sh_pid, curl_pid)) end
  end
  function b.close(proc)
    for _, path in ipairs({ proc.sh, proc.pid, proc.exit }) do fs.remove(path) end
  end
  return b
end

-- ---------- 공용 ----------
function M.set_backend(b) active_backend = b end
function M.set_clock(fn) clock = fn or os.time end   -- 시험이 시간 초과를 흉내 낼 때

local function backend()
  if active_backend then return active_backend end
  if jit.os == OS_WINDOWS then
    local ok, k32 = pcall(ffi.load, "kernel32")
    active_backend = ok and M.make_win_backend(k32) or nil
  else
    active_backend = M.make_mmm_backend()
  end
  return active_backend
end

-- 주소 검사: 공개 채널 = https + github.com, 시험 채널 = 127.0.0.1·localhost. 반환 = true | nil, 사유
local function check_url(url, is_test)
  if type(url) ~= "string" then return nil, "url is not a string" end
  local scheme, host, port = url:match(URL_PATTERN)
  if not scheme then return nil, "url format not allowed" end
  local allowed = is_test and manifest.TEST_HOSTS[host] or (scheme == "https" and host == manifest.PUBLIC_HOST and port == "")
  if allowed then return true end
  return nil, is_test and "the test channel only allows 127.0.0.1 or localhost" or ("the public channel only allows https://" .. manifest.PUBLIC_HOST)
end

local function curl_options(proto)
  return { "-s", "--proto", proto, "--proto-redir", proto, "--max-time", tostring(MAX_TIME_S), "--max-filesize", tostring(MAX_FILESIZE),
    "--fail", "--location" }
end

function M.start(url, out_path, opts)
  local is_test = opts and opts.test == true
  local ok, why = check_url(url, is_test)
  if not ok then return nil, why end
  local b = backend()
  if not b then return nil, "downloading is not available on this system" end
  fs.remove(out_path)
  local proc, spawn_why = b.spawn({ argv = curl_options(is_test and PROTO_TEST or PROTO_PUBLIC), url = url, out = out_path })
  if not proc then return nil, spawn_why or "could not start the download" end
  return { proc = proc, backend = b, out = out_path, started = clock(), state = STATE_RUNNING }
end

local function finish(job, state, detail)
  job.backend.close(job.proc)
  job.state, job.detail = state, detail
  return state, detail
end

function M.poll(job)
  if job.state ~= STATE_RUNNING then return job.state, job.detail end
  local code = job.backend.exit_code(job.proc)
  if code == nil then
    if clock() - job.started <= MAX_TIME_S + TIMEOUT_GRACE_S then return STATE_RUNNING end
    job.backend.kill(job.proc)
    return finish(job, STATE_TIMEOUT, "timed out (" .. MAX_TIME_S .. " s)")
  end
  if code == 0 then return finish(job, STATE_DONE) end
  return finish(job, STATE_FAILED, "curl exit code " .. code)
end

function M.cancel(job)
  if job.state ~= STATE_RUNNING then return end
  job.backend.kill(job.proc)
  finish(job, STATE_CANCELLED, "cancelled")
  fs.remove(job.out)
end

function M.read_result(job, max_bytes)
  if job.state ~= STATE_DONE then return nil, "download not finished" end
  local data = fs.read(job.out)
  fs.remove(job.out)
  if type(data) ~= "string" or #data == 0 then return nil, "downloaded file is missing or empty" end
  if #data > max_bytes then return nil, "downloaded file is too large" end
  return data
end

return M
