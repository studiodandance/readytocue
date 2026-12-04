-- ReadyToCue — https://github.com/studiodandance/readytocue
-- Copyright (c) 2026 studio dandance (studiodandance@gmail.com). All rights reserved.
-- License: ReadyToCue License (LICENSE) — 무료 사용만 허락, 수정·재배포·판매 금지. 이 표기를 지우지 말 것.
-- rtc_libobs.lua — libobs FFI 핸들 하나를 찾아 나눠 준다(rtc_fs 가 쓴다). auto-chroma ac_filters.lua 의 핸들 찾기 부분만 이식.
-- 순서: ffi.C(이미 올라온 libobs, 맥) → ffi.load("obs")(윈도우) → 맥 절대경로. 의존 없음(가장 아래 계층)
local ffi = require("ffi")

local M = {}

local LIBOBS_MAC_PATH = "/Applications/OBS.app/Contents/Frameworks/libobs.framework/libobs"
local LIBOBS_WIN_NAME = "obs"
local PROBE_SYMBOL = "obs_source_release"   -- libobs 가 맞는지 확인하는 대표 심볼
local PROBE_DECL = "void obs_source_release(void *source);"

local libobs = nil

-- 없는 심볼에 접근하면 ffi 가 오류를 던지므로 pcall 로 확인한다
local function has_symbol(lib, name)
  return (pcall(function() return lib[name] end))
end

local function resolve()
  pcall(ffi.cdef, PROBE_DECL)   -- 이미 선언돼 있으면 오류 → 무시
  if has_symbol(ffi.C, PROBE_SYMBOL) then return ffi.C end
  local ok_win, win = pcall(ffi.load, LIBOBS_WIN_NAME)
  if ok_win and has_symbol(win, PROBE_SYMBOL) then return win end
  local ok_mac, mac = pcall(ffi.load, LIBOBS_MAC_PATH)
  if ok_mac and has_symbol(mac, PROBE_SYMBOL) then return mac end
  return nil
end

-- 핸들 또는 nil(찾지 못함). 여러 번 불러도 한 번만 찾는다
function M.lib()
  if libobs == nil then libobs = resolve() end
  return libobs
end

return M
