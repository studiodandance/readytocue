# ReadyToCue — https://github.com/studiodandance/readytocue
# Copyright (c) 2026 studio dandance (studiodandance@gmail.com). All rights reserved.
# License: ReadyToCue License (LICENSE) — 무료 사용만 허락, 수정·재배포·판매 금지. 이 표기를 지우지 말 것.
"""OBS 없이 luajit 으로 도는 Lua 단위 시험 묶음.
- test_individual.lua: 전체 설정·개별 설정·개별 지정 목록(✕)·속성 창 자동 지정(가짜 obslua = tests/lua/fake_obs.lua)
- test_utf8.lua: 깨진 UTF-8 거르기(스텁·rtc_upd_store)
- test_prime.lua: 첫 화면 띄우기(잠깐 재생되면 다시 멈춤·쌓인 프레임 비우기·파일이 열릴 때까지 기다림·닫혀 빈 화면 다시 띄우기)·컷 검은 프레임 덮기
- test_upd_buttons.lua: 업데이트 묶음 '버전 확인'·'업데이트' 버튼(손으로 확인하면 받지 않고 버튼만 켬·방금 결과 다시 보기·자동 확인은 바로 받기)

실행: pytest tests/test_lua.py   (luajit 필요: brew install luajit)
"""
import shutil
import subprocess
from pathlib import Path

import pytest

ROOT = Path(__file__).resolve().parents[1]
LUA_DIR = ROOT / "tests" / "lua"
LUAJIT = shutil.which("luajit")


@pytest.mark.skipif(LUAJIT is None, reason="luajit 없음")
def test_individual_flow() -> None:
    result = subprocess.run([LUAJIT, str(LUA_DIR / "test_individual.lua"), str(ROOT / "obs"), str(LUA_DIR)],
                            capture_output=True, text=True, timeout=30)
    assert result.returncode == 0, result.stdout + result.stderr
    assert "FAIL" not in result.stdout


@pytest.mark.skipif(LUAJIT is None, reason="luajit 없음")
def test_utf8_trim() -> None:
    result = subprocess.run([LUAJIT, str(LUA_DIR / "test_utf8.lua"), str(ROOT / "obs")], capture_output=True, text=True, timeout=30)
    assert result.returncode == 0, result.stdout + result.stderr


@pytest.mark.skipif(LUAJIT is None, reason="luajit 없음")
def test_prime() -> None:
    result = subprocess.run([LUAJIT, str(LUA_DIR / "test_prime.lua"), str(ROOT / "obs"), str(LUA_DIR)],
                            capture_output=True, text=True, timeout=30)
    assert result.returncode == 0, result.stdout + result.stderr
    assert "FAIL" not in result.stdout


@pytest.mark.skipif(LUAJIT is None, reason="luajit 없음")
def test_upd_buttons() -> None:
    result = subprocess.run([LUAJIT, str(LUA_DIR / "test_upd_buttons.lua"), str(ROOT / "obs"), str(LUA_DIR)],
                            capture_output=True, text=True, timeout=30)
    assert result.returncode == 0, result.stdout + result.stderr
    assert "FAIL" not in result.stdout
