-- ReadyToCue — https://github.com/studiodandance/readytocue
-- Copyright (c) 2026 studio dandance (studiodandance@gmail.com). All rights reserved.
-- License: ReadyToCue License (LICENSE) — 무료 사용만 허락, 수정·재배포·판매 금지. 이 표기를 지우지 말 것.
-- rtc_upd_sha.lua — SHA-256 (PLAN [56], 설계 §6.4 SHA). 맥 = CommonCrypto CC_SHA256, 윈도우 = bcrypt BCryptHash(Windows 10+ 한 번에 계산 함수).
-- (auto-chroma obs/ac_upd_sha.lua 에서 이식, 2026-12-03. 로직 동일 — 이름·배포 주소·머리글만 mm 으로)
-- 순수 Lua 구현은 두지 않는다: 시스템 라이브러리가 없으면 nil, 사유 를 돌려주고 호출자(업데이트)가 그 판을 거절한다.
-- hex(data) -> 소문자 16진수 64자 | nil, 사유   (예외를 던지지 않음)
-- make_backend(os_name, bcrypt_lib) -> {name, digest(data) -> 32바이트 | nil, 사유} | nil  (시험이 가짜 bcrypt 를 주입)
-- set_backend(b): 시험 주입. nil 이면 자동 선택으로 되돌린다.
local ffi = require("ffi")

local M = {}

local OS_MAC, OS_WINDOWS = "OSX", "Windows"
local SHA256_BYTES = 32
local BCRYPT_SHA256_ALG_HANDLE = 0x41   -- Windows 10+ 의 BCRYPT_SHA256_ALG_HANDLE 가상 핸들(알고리즘 공급자를 열지 않아도 됨)
local BCRYPT_LIB_NAME = "bcrypt"
local STATUS_OK = 0
local CDEF_MAC = "unsigned char *CC_SHA256(const void *data, uint32_t len, unsigned char *md);"
local CDEF_WIN = [[
int32_t BCryptHash(void *alg, unsigned char *secret, uint32_t secret_len, const void *input, uint32_t input_len,
  unsigned char *output, uint32_t output_len);
]]

local function mmm_backend()
  pcall(ffi.cdef, CDEF_MAC)   -- 이미 선언돼 있으면 무시
  if not pcall(function() return ffi.C.CC_SHA256 end) then return nil end
  return { name = "commoncrypto", digest = function(data)
    local out = ffi.new("unsigned char[?]", SHA256_BYTES)
    ffi.C.CC_SHA256(data, #data, out)
    return ffi.string(out, SHA256_BYTES)
  end }
end

local function windows_backend(lib)
  if lib == nil then return nil end
  pcall(ffi.cdef, CDEF_WIN)
  return { name = "bcrypt", digest = function(data)
    local out = ffi.new("unsigned char[?]", SHA256_BYTES)
    local ok, status = pcall(function()
      return lib.BCryptHash(ffi.cast("void *", BCRYPT_SHA256_ALG_HANDLE), nil, 0, data, #data, out, SHA256_BYTES)
    end)
    if not ok then return nil, "BCryptHash call failed" end
    if tonumber(status) ~= STATUS_OK then return nil, string.format("BCryptHash failed with status 0x%08x", tonumber(status) % 0x100000000) end
    return ffi.string(out, SHA256_BYTES)
  end }
end

function M.make_backend(os_name, bcrypt_lib)
  if os_name == OS_MAC then return mmm_backend() end
  if os_name == OS_WINDOWS then return windows_backend(bcrypt_lib) end
  return nil
end

local active = nil

local function backend()
  if active ~= nil then return active end
  local lib = nil
  if ffi.os == OS_WINDOWS then
    local ok, loaded = pcall(ffi.load, BCRYPT_LIB_NAME)
    lib = ok and loaded or nil
  end
  active = M.make_backend(ffi.os, lib)
  return active
end

function M.set_backend(b) active = b end

function M.backend_name()
  local b = backend()
  return b and b.name or nil
end

local HEX_BYTE = "%02x"

function M.hex(data)
  if type(data) ~= "string" then return nil, "SHA input is not a string" end
  local b = backend()
  if b == nil or type(b.digest) ~= "function" then return nil, "SHA-256 is not available on this system" end
  local raw, err = b.digest(data)
  if raw == nil then return nil, err or "SHA calculation failed" end
  return (raw:gsub(".", function(c) return string.format(HEX_BYTE, c:byte()) end))
end

return M
