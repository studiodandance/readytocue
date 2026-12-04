-- ReadyToCue — https://github.com/studiodandance/readytocue
-- Copyright (c) 2026 studio dandance (studiodandance@gmail.com). All rights reserved.
-- License: ReadyToCue License (LICENSE) — 무료 사용만 허락, 수정·재배포·판매 금지. 이 표기를 지우지 말 것.
-- rtc_fs.lua — UTF-8 경로 파일 함수 (exists·read·write·rename·remove). Windows 한글 경로에서 Lua io 가 실패하는 문제(ANSI fopen) 대응.
-- (auto-chroma obs/ac_fs.lua 에서 이식, 2026-12-03. 로직 동일 — 이름·배포 주소·머리글만 mm 으로)
-- 백엔드 선택 순서: ① libobs FFI(rtc_filters 가 찾은 핸들 재사용) ② obslua(D18: 읽기는 nil — obslua 의 os_quick_read_utf8_file 은 NUL 에서 잘리고
--   해제할 수 없어 쓰지 않으므로 별도 백엔드 없이 ③이 맡는다) ③ Lua io/os(OBS 밖 시험).
-- config_path(name): 같은 libobs 핸들로 설정 폴더 경로를 받아 복사 후 bfree(Windows 는 ffi.C 에 심볼이 없어 ffi.load 핸들이 필요).
-- 의존: rtc_filters(libobs 핸들, 단방향). 이 모듈 밖에서는 io.open·os.rename·os.remove 를 쓰지 않는다(tests/test_win_paths_static.py).
-- 반환 규칙: read → string|nil / write·rename·remove·exists·mkdirs·rmdir → boolean (예외를 던지지 않음).
-- mkdirs: 중첩 폴더를 만든다(이미 있으면 true). rmdir: 빈 폴더만 지운다(비어 있지 않거나 없으면 false). 업데이트 저장소(rtc_upd_store)가 쓴다.
-- 주의: libobs 의 os_quick_read_utf8_file 은 파일 앞 UTF-8 BOM(EF BB BF)을 건너뛴다. 바이너리(BMP)는 BOM 으로 시작하지 않지만
--       호출자는 읽은 내용을 형식 검사(BMP 머리 'BM'·크기 필드)로 한 번 더 확인해야 한다.
local ffi = require("ffi")
local libobs = require("rtc_libobs")

local M = {}

local BACKEND_FFI, BACKEND_IO, BACKEND_INJECTED = "ffi", "io", "injected"
local RENAME_OK, UNLINK_OK, RMDIR_OK = 0, 0, 0  -- libobs os_rename·os_unlink·os_rmdir 성공 코드
local MKDIR_FAILED = -1                           -- libobs os_mkdirs: 0 = 만듦, 1 = 이미 있음, -1 = 실패
local FFI_SYMBOLS = { "os_quick_read_utf8_file", "os_get_file_size", "os_quick_write_utf8_file",
  "os_rename", "os_unlink", "os_file_exists", "os_mkdirs", "os_rmdir", "bfree" }
local CDEF = [[
char *os_quick_read_utf8_file(const char *path);
size_t os_get_file_size(const char *path);
bool os_quick_write_utf8_file(const char *path, const char *str, size_t len, bool marker);
int os_rename(const char *old_path, const char *new_path);
int os_unlink(const char *path);
bool os_file_exists(const char *path);
int os_mkdirs(const char *path);
int os_rmdir(const char *path);
void bfree(void *ptr);
]]

local function is_path(p) return type(p) == "string" and p ~= "" end

-- ③ Lua io/os 백엔드. 전역을 호출 시점에 찾는다(시험의 Windows 흉내가 적용되도록)
function M.make_io_backend()
  local b = {}
  function b.exists(path)
    local f = io.open(path, "rb")
    if f == nil then return false end
    f:close()
    return true
  end
  function b.read(path)
    local f = io.open(path, "rb")
    if f == nil then return nil end
    local s = f:read("*a")
    f:close()
    return s
  end
  function b.write(path, data)
    local f = io.open(path, "wb")
    if f == nil then return false end
    local ok = f:write(data)
    local closed = f:close()
    return ok ~= nil and closed == true
  end
  function b.rename(a, c)
    -- 윈도의 os.rename 은 기존 파일이 있으면 실패하므로 지운 뒤 옮긴다
    if b.exists(c) then os.remove(c) end
    return os.rename(a, c) == true
  end
  function b.remove(path)
    if not b.exists(path) then return false end
    return os.remove(path) == true
  end
  function b.mkdirs(path)
    if path:find("[\'\"\n]") then return false end  -- 셸에 넘기므로 따옴표·줄바꿈이 든 경로는 거절(시험 전용 백엔드)
    if b.exists(path) then return true end
    return os.execute("mkdir -p '" .. path .. "' 2>/dev/null") == 0 and b.exists(path)
  end
  function b.rmdir(path)
    if not b.exists(path) then return false end
    return os.remove(path) == true  -- 비어 있지 않은 폴더는 실패
  end
  return b
end

-- ① libobs FFI 백엔드. 핸들·심볼이 없으면 nil
function M.make_ffi_backend()
  local lib = libobs.lib()
  if lib == nil then return nil end
  pcall(ffi.cdef, CDEF)  -- 같은 선언이 이미 있으면 에러 → 무시하고 심볼 존재로 확인
  for _, name in ipairs(FFI_SYMBOLS) do
    if not pcall(function() return lib[name] end) then return nil end
  end
  local b = {}
  function b.exists(path) return lib.os_file_exists(path) == true end
  function b.read(path)
    if not b.exists(path) then return nil end
    local size = tonumber(lib.os_get_file_size(path))
    if size == 0 then return "" end  -- 빈 파일은 libobs 가 NULL 을 돌려주므로 따로 처리
    local p = lib.os_quick_read_utf8_file(path)
    if p == nil then return nil end
    -- 길이를 주고 복사한다(길이 없이 복사하면 바이너리의 NUL 에서 잘림). 복사 직후 해제
    local s = ffi.string(p, size)
    lib.bfree(p)
    return s
  end
  function b.write(path, data) return lib.os_quick_write_utf8_file(path, data, #data, false) == true end
  function b.rename(a, c) return lib.os_rename(a, c) == RENAME_OK end
  function b.remove(path)
    if not b.exists(path) then return false end
    return lib.os_unlink(path) == UNLINK_OK
  end
  function b.mkdirs(path) return lib.os_mkdirs(path) ~= MKDIR_FAILED end
  function b.rmdir(path)
    if not b.exists(path) then return false end
    return lib.os_rmdir(path) == RMDIR_OK
  end
  return b
end

-- 설정 폴더 경로(libobs os_get_config_path_ptr 는 bmalloc 문자열을 돌려줌 -> 복사 직후 bfree). lib 인자는 시험 주입용(기본 libobs 핸들)
-- 실패(핸들·심볼 없음, NULL) 시 nil — 호출자가 obslua 로 대신 얻는다(종료 시 누수 1건)
local CONFIG_PATH_DECLS = { "char *os_get_config_path_ptr(const char *name);", "void bfree(void *ptr);" }
function M.config_path(name, lib)
  if not is_path(name) then return nil end
  lib = lib or libobs.lib()
  if lib == nil then return nil end
  for _, decl in ipairs(CONFIG_PATH_DECLS) do pcall(ffi.cdef, decl) end  -- 이미 선언돼 있으면 무시
  local ok, ptr = pcall(function() return lib.os_get_config_path_ptr(name) end)
  if not ok or ptr == nil then return nil end
  local path = ffi.string(ptr)
  pcall(function() lib.bfree(ptr) end)  -- 복사는 끝났으므로 해제가 실패해도 경로는 쓴다
  return path
end

local active, active_name = nil, nil

local function select_backend()
  local b = M.make_ffi_backend()
  if b ~= nil then return b, BACKEND_FFI end
  return M.make_io_backend(), BACKEND_IO
end

local function backend()
  if active == nil then active, active_name = select_backend() end
  return active
end

-- 시험 주입. nil 이면 자동 선택으로 되돌린다
function M.set_backend(b)
  active, active_name = b, b and BACKEND_INJECTED or nil
end

function M.backend_name()
  backend()
  return active_name
end

function M.exists(path)
  if not is_path(path) then return false end
  return backend().exists(path)
end

function M.read(path)
  if not is_path(path) then return nil end
  return backend().read(path)
end

function M.write(path, data)
  if not is_path(path) or type(data) ~= "string" then return false end
  return backend().write(path, data)
end

function M.rename(a, c)
  if not is_path(a) or not is_path(c) then return false end
  return backend().rename(a, c)
end

function M.remove(path)
  if not is_path(path) then return false end
  return backend().remove(path)
end

function M.mkdirs(path)
  if not is_path(path) then return false end
  return backend().mkdirs(path)
end

function M.rmdir(path)
  if not is_path(path) then return false end
  return backend().rmdir(path)
end

return M
