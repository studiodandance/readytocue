-- ReadyToCue — https://github.com/studiodandance/readytocue
-- Copyright (c) 2026 studio dandance (studiodandance@gmail.com). All rights reserved.
-- License: ReadyToCue License (LICENSE) — 무료 사용만 허락, 수정·재배포·판매 금지. 이 표기를 지우지 말 것.
-- rtc_upd_offer.lua — 새 판 안내 문구 (PLAN [65], 설계 §6.5). 두 곳이 같은 글을 쓰도록 한 곳에 둔다:
-- (auto-chroma obs/ac_upd_offer.lua 에서 이식, 2026-12-03. 로직 동일 — 이름·배포 주소·머리글만 mm 으로)
--   ① rtc_upd(상태 기계)·rtc_upd_ui(업데이트 묶음)의 '새 판 v… (날짜) 있습니다 — 바뀐 점: …'  ② notice(): 다른 화면용 한 줄 안내(state.txt 의 offered 를 읽음).
-- 파일 읽기는 rtc_upd_store 로만(한글 경로). 타이머·frontend·obs_data 쓰기 없음 — 속성을 여는 UI 스레드에서 파일 1개만 읽는다.
local store = require("rtc_upd_store")
local T = require("rtc_i18n")

local M = {}

local TEXT_OFFER = T.t("upd_offer")
local TEXT_NOTICE = T.t("upd_notice")

-- offered = { version, date, note }
function M.offer_text(offered) return TEXT_OFFER:format(offered.version, offered.date, offered.note) end

-- update 폴더의 state.txt 에 새 판 안내(offered)가 있으면 한 줄 글, 없거나 못 읽으면 nil(오류를 던지지 않는다)
function M.notice(update_dir)
  local ok, state = pcall(store.read_state, update_dir)
  if not ok or type(state) ~= "table" or state.offered == nil then return nil end
  return TEXT_NOTICE:format(state.offered.version)
end

return M
