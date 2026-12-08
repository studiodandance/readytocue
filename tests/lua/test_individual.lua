-- ReadyToCue — https://github.com/studiodandance/readytocue
-- Copyright (c) 2026 studio dandance (studiodandance@gmail.com). All rights reserved.
-- License: ReadyToCue License (LICENSE) — 무료 사용만 허락, 수정·재배포·판매 금지. 이 표기를 지우지 말 것.
-- test_individual.lua — 전체 설정·개별 설정·개별 지정 목록(✕) 흐름을 가짜 OBS 로 확인
-- 실행: luajit tests/lua/test_individual.lua <저장소 obs 폴더> <tests/lua 폴더>
package.path = arg[1] .. "/?.lua;" .. arg[2] .. "/?.lua;" .. package.path
obslua = require("fake_obs")   -- 모듈들이 불러올 때 obslua 를 읽으므로 먼저
local obs = obslua
local C = require("rtc_const")
local S = require("rtc_sources")
local R = require("rtc_rows")
local T = require("rtc_i18n")

local passed, failed = 0, 0
local function check(name, ok, detail)
  if ok then passed = passed + 1 else failed = failed + 1 end
  print((ok and "PASS  " or "FAIL  ") .. name .. (detail and ("  " .. tostring(detail)) or ""))
end

local function setting(src, key) return obs.obs_data_get_bool(src.settings, key) end

-- 소스: 미디어 3개(이름순 A·B·C) + 미디어 아닌 것 1개
local A = obs.add_source("A_오프닝", "uuid-a")
local B = obs.add_source("B_본편", "uuid-b")
local Cc = obs.add_source("C_엔딩", "uuid-c")
obs.add_source("텍스트", "uuid-t", "text_ft2_source")

-- 스크립트 설정(전체 설정 기본값 = OBS 기본값)
local cfg = obs.new_data()
for _, opt in ipairs(C.BOOL_OPTIONS) do obs.obs_data_set_bool(cfg, C.K_DEFAULT_PREFIX .. opt.key, opt.default) end
obs.obs_data_set_int(cfg, C.K_DEFAULT_PREFIX .. C.SPEED_KEY, C.SPEED_DEFAULT)
local status = ""
R.bind(cfg, function(text) status = text end)

local props = obs.obs_properties_create()
R.add_editor(cfg, props)
R.add_list(cfg, props)
local pick = obs.obs_properties_get(props, C.K_IND_SOURCE)
local function labels() local t = {} for _, it in ipairs(pick.items) do table.insert(t, it.label) end return table.concat(t, ",") end
-- 목록은 '개별 설정' 바로 다음 묶음(grp_indlist) 안에 있다
local function list_group_index()
  for i, p in ipairs(props.list) do if p.name == C.K_LIST_GROUP then return i end end
end
local function list_buttons()
  local t = {}
  for _, p in ipairs(props.list[list_group_index()].content.list) do
    if p.kind == "button" and p.name:match("^" .. C.LIST_PREFIX .. "%d+$") then table.insert(t, p) end
  end
  return t
end
local function list_labels()
  local t = {}
  for _, p in ipairs(list_buttons()) do table.insert(t, p.desc) end
  return t
end
local function info() return obs.obs_data_get_string(cfg, C.K_LIST_INFO) end
local function select(src)
  obs.obs_data_set_string(cfg, C.K_IND_SOURCE, src.uuid)
  pick.modified(props, pick, cfg)
end

check("드롭다운 = 미디어 소스 3개 이름순", labels() == "A_오프닝,B_본편,C_엔딩", labels())
check("처음엔 첫 소스가 골라져 있음", obs.obs_data_get_string(cfg, C.K_IND_SOURCE) == "uuid-a")
check("개별 지정 목록 비어 있음", #list_labels() == 0 and info() == "없음", info())
check("목록 묶음이 '개별 설정' 바로 다음", props.list[list_group_index() - 1].name == "grp_individual")

-- 1. B 를 골라 루프 켜고 '이 소스에 적용'
select(B)
check("B 를 고르면 B 의 지금 값이 칸에 들어옴", obs.obs_data_get_bool(cfg, "ind_looping") == false)
obs.obs_data_set_bool(cfg, "ind_looping", true)
obs.click(props, "ind_apply")
check("B 에만 루프 적용", setting(B, "looping") and not setting(A, "looping") and not setting(Cc, "looping"))
check("B 개별 지정 표시", S.is_individual(B) and not S.is_individual(A))
check("결과 문장", status:find("B_본편", 1, true) and status:find("루프 켬", 1, true), status)
check("목록에 B 한 줄", #list_labels() == 1 and list_labels()[1] == "✕  B_본편 — 루프 켬", list_labels()[1])
check("드롭다운에 B 개별 표시", labels() == "A_오프닝,B_본편" .. T.t("ind_mark") .. ",C_엔딩", labels())

-- 2. 전체 설정을 바꾸고 '모든 미디어 소스에 적용' → B 는 그대로
obs.obs_data_set_bool(cfg, C.K_DEFAULT_PREFIX .. "hw_decode", true)
status = S.apply_defaults(cfg, S.collect_all(), "전체")
check("A·C 에 전체 설정 반영", setting(A, "hw_decode") and setting(Cc, "hw_decode"))
check("개별 B 는 안 바뀜(루프 켬·하드웨어 끔 유지)", setting(B, "looping") and not setting(B, "hw_decode"))
check("결과 문장에 건너뛴 수", status:find("개별 지정 1개는 그대로", 1, true), status)
R.refresh(cfg, props)
check("목록 문장이 새 전체 설정 기준으로", list_labels()[1] == "✕  B_본편 — 루프 켬 · 하드웨어 디코딩 끔", list_labels()[1])

-- 3. 전체 적용 뒤 C 만 속도 120% → C 만 바뀜
select(Cc)
obs.obs_data_set_int(cfg, "ind_" .. C.SPEED_KEY, 120)
obs.click(props, "ind_apply")
check("C 만 속도 120%", obs.obs_data_get_int(Cc.settings, C.SPEED_KEY) == 120 and obs.obs_data_get_int(A.settings, C.SPEED_KEY) == 100)
check("목록 2줄", #list_labels() == 2 and list_labels()[2] == "✕  C_엔딩 — 속도 120%", table.concat(list_labels(), " | "))
check("목록 안내 문장", info():find("2개", 1, true), info())

-- 4. 전체 설정과 같은 값으로 개별 적용하면 개별 지정이 풀림
select(A)
obs.click(props, "ind_apply")
check("A 는 전체와 같아 개별 아님", not S.is_individual(A) and status:find("풀었습니다", 1, true), status)

-- 5. ✕ 누르면 전체 설정으로 되돌아감(묶음 밖 버튼이라도 맨 위 props 로 다시 그림)
select(B)
local first = list_buttons()[1]
obs.click(props, first.name)
check("B 가 전체 설정으로(루프 끔·하드웨어 켬)", not setting(B, "looping") and setting(B, "hw_decode"))
check("고른 B 를 되돌리면 개별 칸도 새 값(루프 끔·하드웨어 켬)",
  not obs.obs_data_get_bool(cfg, "ind_looping") and obs.obs_data_get_bool(cfg, "ind_hw_decode"))
check("B 개별 표시 풀림", not S.is_individual(B))
check("목록에 C 만 남음", #list_labels() == 1 and list_labels()[1]:find("C_엔딩", 1, true), list_labels()[1])
obs.click(props, list_buttons()[1].name)
check("C 도 되돌림 → 목록 비고 안내 '없음'", #list_labels() == 0 and info() == "없음" and obs.obs_data_get_int(Cc.settings, C.SPEED_KEY) == 100)

-- 5-1. 송출 중인 소스: 속도는 건너뛰고(처음부터 다시 재생되므로) 알린다, 루프는 바로 바뀜
A.active = true
select(A)
obs.obs_data_set_int(cfg, "ind_" .. C.SPEED_KEY, 150)
obs.obs_data_set_bool(cfg, "ind_looping", true)
obs.click(props, "ind_apply")
check("송출 중 A: 속도는 그대로, 루프만 켜짐",
  obs.obs_data_get_int(A.settings, C.SPEED_KEY) == 100 and setting(A, "looping"))
check("송출 중 건너뜀 안내", status:find("송출 중이라", 1, true) and status:find("루프 켬", 1, true), status)
check("개별 표시는 실제 값 기준(루프 켬)", S.is_individual(A) and list_labels()[1] == "✕  A_오프닝 — 루프 켬", list_labels()[1])
obs.click(props, list_buttons()[1].name)
check("송출 중 ✕ → 루프는 전체 설정으로, 표시 풀림", not setting(A, "looping") and not S.is_individual(A), status)
obs.obs_data_set_int(A.settings, C.SPEED_KEY, 130)   -- 속성 창에서 직접 바꾼 속도라 치고 개별 지정
S.set_individual(A, true)
R.refresh(cfg, props)
obs.click(props, list_buttons()[1].name)
check("송출 중 ✕ 로 속도는 못 되돌리면 표시 유지·안내", S.is_individual(A) and status:find("아직 전체 설정과 다릅니다", 1, true), status)
A.active = false
obs.click(props, list_buttons()[1].name)
check("송출에서 내린 뒤 ✕ → 다 되돌아감", obs.obs_data_get_int(A.settings, C.SPEED_KEY) == 100 and not S.is_individual(A), status)

-- 5-2. 속성 창에서 직접 바꾼 소스는 자동으로 개별 지정(전체 설정과 같아지면 풂)
S.remember_all()
local function user_edit(src, key, value) src.settings.values[key] = value; return S.note_user_change(cfg, src) end
local diff, flipped = user_edit(B, "looping", true)
check("속성 창에서 B 루프 켬 → 자동 개별 지정", S.is_individual(B) and flipped and diff:find("루프 켬", 1, true), diff)
R.refresh(cfg, props)
check("목록에 B 가 보임", list_labels()[1] and list_labels()[1]:find("B_본편", 1, true), list_labels()[1])
diff, flipped = user_edit(B, C.SPEED_KEY, 120)
check("이미 개별인 B 를 더 바꾸면 표시 그대로·알림 없음", S.is_individual(B) and not flipped)
user_edit(B, C.SPEED_KEY, 100)
diff, flipped = user_edit(B, "looping", false)
check("전체 설정과 같아지면 개별 지정 풂", not S.is_individual(B) and flipped and diff == "", diff)
B.settings.values.local_file = "/새/파일.mp4"
check("파일 경로만 바꾸면 무시", S.note_user_change(cfg, B) == nil and not S.is_individual(B))
obs.obs_data_set_bool(cfg, C.K_DEFAULT_PREFIX .. "looping", true)
S.apply_defaults(cfg, S.collect_all(), "전체")
check("스크립트가 쓴 값은 사용자 변경으로 안 봄", S.note_user_change(cfg, A) == nil and not S.is_individual(A))
obs.obs_data_set_bool(cfg, C.K_DEFAULT_PREFIX .. "looping", false)
S.apply_defaults(cfg, S.collect_all(), "전체")

-- 5-3. 바깥에서 바뀐 소스는 이 창을 건드리면 목록에 들어온다(OBS 는 같은 props 로 다시 그리므로 새로 만들지 않고 확인)
local content = props.list[list_group_index()].content.list
check("목록 묶음 맨 위 = 안내·'목록 새로고침'", content[1].name == C.K_LIST_HINT and content[2].name == C.K_REFRESH
  and obs.obs_data_get_string(cfg, C.K_LIST_HINT):find("목록 새로고침", 1, true) ~= nil)
R.refresh(cfg, props)   -- 앞 시험이 남긴 목록을 지금 상태로 맞추고 시작
check("시작: 개별 지정 없음", #list_labels() == 0, table.concat(list_labels(), " | "))
S.remember_all()
user_edit(Cc, "looping", true)
check("바깥 변경 직후에는 아직 목록에 없음(창이 다시 그려지기 전)", #list_labels() == 0, table.concat(list_labels(), " | "))
local ind_loop = obs.obs_properties_get(props, C.K_IND_PREFIX .. "looping")
obs.obs_data_set_bool(cfg, C.K_IND_PREFIX .. "looping", true)   -- 개별 칸을 고치는 중
local before_loop = obs.obs_data_get_bool(cfg, C.K_IND_PREFIX .. "looping")
check("개별 칸 체크박스에 변경 콜백이 붙음", ind_loop.modified ~= nil)
check("체크박스를 바꾸면 창을 다시 그리라고 함(true)", ind_loop.modified(props.list[1].content, ind_loop, cfg) == true)
check("체크박스를 건드리면 목록에 C 가 들어옴", #list_labels() == 1 and list_labels()[1]:find("C_엔딩", 1, true), table.concat(list_labels(), " | "))
check("고치던 개별 칸 값은 그대로", obs.obs_data_get_bool(cfg, C.K_IND_PREFIX .. "looping") == before_loop)
check("드롭다운에도 개별 표시", labels():find("C_엔딩" .. T.t("ind_mark"), 1, true) ~= nil, labels())
user_edit(Cc, "looping", false)
obs.click(props, C.K_REFRESH)
check("'목록 새로고침'(목록 위)을 누르면 빠짐", #list_labels() == 0, table.concat(list_labels(), " | "))
user_edit(A, "looping", true)
select(B)
check("드롭다운에서 소스를 고르기만 해도 목록이 새로", #list_labels() == 1 and list_labels()[1]:find("A_오프닝", 1, true), table.concat(list_labels(), " | "))
check("R.touch 는 true(창 다시 그리기)", R.touch(props) == true)
user_edit(A, "looping", false)
R.refresh(cfg, props)

-- 6. 고른 소스가 지워졌으면 첫 소스로
obs.obs_data_set_string(cfg, C.K_IND_SOURCE, "uuid-gone")
R.refresh(cfg, props)
check("지워진 소스 → 첫 소스로 바꿔 고름", obs.obs_data_get_string(cfg, C.K_IND_SOURCE) == "uuid-a")

-- 7. 미디어 소스가 하나도 없을 때
for uuid, s in pairs(obs.sources) do if s.id == C.SOURCE_ID then obs.sources[uuid] = nil end end
R.refresh(cfg, props)
check("소스 없음 → 드롭다운 비고 고른 값 없음", #pick.items == 0 and obs.obs_data_get_string(cfg, C.K_IND_SOURCE) == "")
obs.click(props, "ind_apply")
check("소스 없을 때 적용 → 안내 문장", status:find("고른 미디어 소스가 없습니다", 1, true), status)

check("오류 로그 없음", #obs.logs == 0, table.concat(obs.logs, " / "))

-- 8. 화면 문구: 두 언어의 키가 같고 %자리(수·순서)가 같다, 영어로 바꾸면 영어 문구
local function holes(s) local t = {} for h in s:gmatch("%%[ds]") do table.insert(t, h) end return table.concat(t) end
local bad = {}
for key, en in pairs(T.STRINGS.en) do
  local ko = T.STRINGS.ko[key]
  if ko == nil or holes(ko) ~= holes(en) then table.insert(bad, key) end
end
for key in pairs(T.STRINGS.ko) do if T.STRINGS.en[key] == nil then table.insert(bad, key) end end
check("영어·한국어 키와 %자리가 같음", #bad == 0, table.concat(bad, ","))
for _, opt in ipairs(C.BOOL_OPTIONS) do
  if T.STRINGS.en["label_" .. opt.key] == nil or T.STRINGS.en["short_" .. opt.key] == nil then table.insert(bad, opt.key) end
end
check("미디어 항목마다 이름·짧은 이름이 있음", #bad == 0, table.concat(bad, ","))
check("한국어 OBS 면 한국어", T.lang() == "ko" and T.t("grp_individual") == "개별 설정")
T.set_locale("en-US")
check("영어 OBS 면 영어", T.t("applied", "B", "Loop on") == "Applied per-source settings to 'B' (Loop on).")
local base = { looping = false, restart_on_activate = true, hw_decode = false, clear_on_media_end = true, close_when_inactive = false, [C.SPEED_KEY] = 100 }
local changed = {}
for k, v in pairs(base) do changed[k] = v end
changed.looping, changed[C.SPEED_KEY] = true, 120
local diff_en = S.diff_text(changed, base)
check("영어 목록 다른 점", diff_en == "Loop on" .. C.LIST_SEPARATOR .. "Speed 120%", diff_en)
T.set_locale("de-DE")
check("다른 언어 OBS 는 영어", T.lang() == "en")
check("없는 키는 키 그대로", T.t("no_such_key") == "no_such_key")
T.set_locale("ko-KR")
print(string.format("== %d/%d 통과", passed, passed + failed))
os.exit(failed == 0 and 0 or 1)
