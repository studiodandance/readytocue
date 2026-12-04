# ReadyToCue — https://github.com/studiodandance/readytocue
# Copyright (c) 2026 studio dandance (studiodandance@gmail.com). All rights reserved.
# License: ReadyToCue License (LICENSE) — 무료 사용만 허락, 수정·재배포·판매 금지. 이 표기를 지우지 말 것.
"""만드는 쪽(tools/pack_manifest.py)과 읽는 쪽(obs/rtc_upd_manifest.lua)이 같은 형식인지 — OBS 없이 luajit 으로 확인.

실행: pytest tests/test_pack_manifest.py   (luajit 필요: brew install luajit)
"""
import shutil
import subprocess
import sys
from pathlib import Path

import pytest

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "tools"))
import pack_manifest  # noqa: E402
import release  # noqa: E402

LUAJIT = shutil.which("luajit")
LUA_DRIVER = """
package.path = arg[1] .. "/?.lua;" .. package.path
local manifest = require("rtc_upd_manifest")
local f = io.open(arg[2], "rb"); local text = f:read("*a"); f:close()
local m, why = manifest.parse(text, { allow_test_host = arg[3] == "test" })
if not m then print("FAIL " .. tostring(why)) return end
print("OK " .. m.version .. " " .. #m.files .. " " .. m.pack.name)
"""


def lua_parse(tmp_path: Path, text: str, mode: str = "public") -> str:
    manifest_path = tmp_path / "manifest.txt"
    manifest_path.write_text(text, encoding="utf-8")
    driver = tmp_path / "driver.lua"
    driver.write_text(LUA_DRIVER, encoding="utf-8")
    result = subprocess.run([LUAJIT, str(driver), str(ROOT / "obs"), str(manifest_path), mode],
                            capture_output=True, text=True, check=True)
    return result.stdout.strip()


def build(version: str = "1.0.0", url: str | None = None) -> str:
    files = release.core_files()
    return pack_manifest.build_manifest(version, "2026-12-03", ["시험"], files, pack=pack_manifest.build_pack(files), url=url)


@pytest.mark.skipif(LUAJIT is None, reason="luajit 없음")
def test_lua_reads_public_manifest(tmp_path: Path) -> None:
    out = lua_parse(tmp_path, build())
    assert out == f"OK 1.0.0 {len(release.core_files())} readytocue-v1.0.0.pack"


@pytest.mark.skipif(LUAJIT is None, reason="luajit 없음")
def test_lua_reads_local_test_manifest(tmp_path: Path) -> None:
    out = lua_parse(tmp_path, build("1.0.1", "http://127.0.0.1:18474/readytocue-v1.0.1.pack"), "test")
    assert out.startswith("OK 1.0.1 ")


@pytest.mark.skipif(LUAJIT is None, reason="luajit 없음")
def test_lua_rejects_local_url_on_public_channel(tmp_path: Path) -> None:
    out = lua_parse(tmp_path, build("1.0.1", "http://127.0.0.1:18474/readytocue-v1.0.1.pack"))
    assert out.startswith("FAIL")


def test_constants_match_lua() -> None:
    lua = (ROOT / "obs" / "rtc_upd_manifest.lua").read_text(encoding="utf-8")
    assert f'"{pack_manifest.MANIFEST_HEADER}"' in lua
    assert pack_manifest.PACK_MAGIC.decode().strip() in lua
    assert "readytocue%-v" in lua
    assert pack_manifest.PUBLIC_REPO_URL == "https://github.com/studiodandance/readytocue"
    upd = (ROOT / "obs" / "rtc_upd.lua").read_text(encoding="utf-8")
    assert f'"{pack_manifest.PUBLIC_REPO_URL}/releases/latest/download/manifest.txt"' in upd


def test_python_round_trip() -> None:
    files = release.core_files()
    pack = pack_manifest.build_pack(files)
    text = pack_manifest.build_manifest("1.0.0", "2026-12-03", ["시험"], files, pack=pack)
    pack_manifest.verify_pack(pack_manifest.parse_manifest(text), pack)
