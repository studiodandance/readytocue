-- ReadyToCue — https://github.com/studiodandance/readytocue
-- Copyright (c) 2026 studio dandance (studiodandance@gmail.com). All rights reserved.
-- License: ReadyToCue License (LICENSE) — 무료 사용만 허락, 수정·재배포·판매 금지. 이 표기를 지우지 말 것.
-- test_utf8.lua — 스텁·rtc_upd_store 의 valid_utf8(깨진 UTF-8 거르기)이 같고 맞게 동작하는지
-- 실행: luajit tests/lua/test_utf8.lua <저장소 obs 폴더>
local function load_fn(path)
  local src = assert(io.open(path)):read("*a")
  local body = assert(src:match("(local function valid_utf8.-\nend\n)"), "valid_utf8 없음: " .. path)
  return body, loadstring(body .. " return valid_utf8")()
end
local stub_body, v = load_fn(arg[1] .. "/stub/readytocue.lua")
local store_body = load_fn(arg[1] .. "/rtc_upd_store.lua")
local failed = 0
local function check(name, ok)
  if not ok then failed = failed + 1 end
  print((ok and "PASS  " or "FAIL  ") .. name)
end
check("스텁과 rtc_upd_store 의 함수가 같음", stub_body == store_body)
check("영문 그대로", v("abc") == "abc")
check("한글 그대로", v("한글") == "한글")
check("Lua 가 앞을 자른 경로의 깨진 조각 제거", v("...\152 \237\143\180\235\141\148/x") == "... 폴더/x")
check("끝이 잘린 글자 제거", v("한\237") == "한")
check("잘못된 바이트 제거", v("\255a") == "a")
check("4바이트 글자 그대로", v("😀") == "😀")
os.exit(failed == 0 and 0 or 1)
