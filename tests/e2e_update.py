# ReadyToCue — https://github.com/studiodandance/readytocue
# Copyright (c) 2026 studio dandance (studiodandance@gmail.com). All rights reserved.
# License: ReadyToCue License (LICENSE) — 무료 사용만 허락, 수정·재배포·판매 금지. 이 표기를 지우지 말 것.
"""OBS 자동 업데이트 실측 시험(맥·윈도우): 설치 zip(지금 판 = BASE)을 한글 폴더에 풀고, 로컬 서버(127.0.0.1)가 새 판을 내준다.
판 번호: BASE = obs/rtc_version.lua, NEW = BASE 의 끝자리 +1, BROKEN = +2 (아래 1.0.0·1.0.1·1.0.2 는 BASE 가 1.0.0 일 때의 예).

단계: U1 켜면 1.0.1 을 받아 둔다 → U2 다시 켜면 1.0.1 로 뜨고 확인됨(verified) + 본 기능 동작
      → U3 고장 난 1.0.2(script_load 오류)를 받는다 → U4 다시 켜면 1.0.2 가 실패해 1.0.1 로 되돌리고 bad 기록
      → U5 다시 켜면 1.0.1 로 뜨고, 매니페스트가 여전히 1.0.2 여도 다시 받지 않는다.
사용: python3 tests/e2e_update.py   (OBS 꺼져 있어야 함. user.ini 는 백업했다가 되돌림)
윈도우: RTC_OBS_PORTABLE=<포터블 OBS 폴더> 를 준다(tests/obs_host.py).
시험용 숨은 설정 upd_url·upd_first_delay_s 는 127.0.0.1·localhost 주소일 때만 받아들여진다(rtc_upd_ui).
"""
import asyncio
import json
import os
import re
import shutil
import subprocess
import sys
import tempfile
import time
import zipfile
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "tools"))
import e2e_obs as h  # noqa: E402
import pack_manifest  # noqa: E402
import release  # noqa: E402

PORT = 18474
SCRATCH = Path(os.environ.get("RTC_E2E_DIR", tempfile.gettempdir())) / "rtc-update-e2e"   # 작업 폴더(환경 변수로 바꿀 수 있음)
INSTALL = SCRATCH / "설치 폴더" / release.ZIP_ROOT          # 한글·공백 경로
SERVE = SCRATCH / "serve"
REQ_LOG = SCRATCH / "req.log"
STATE = INSTALL / "update" / "state.txt"
BASE = release.code_version()


def bump(version, step):
    major, minor, patch = (int(x) for x in version.split("."))
    return f"{major}.{minor}.{patch + step}"


NEW = bump(BASE, 1)
BROKEN = bump(BASE, 2)
BROKEN_MARK = "function script_load(settings)\n"
BROKEN_LINE = f'  assert(false, "시험용 고장 {BROKEN}")\n'
WAIT_DOWNLOAD_S = 60


def check(name, ok, detail=""):
    h.check(name, ok, detail)


# ---------------- 판 만들기 ----------------
def install_zip():
    shutil.rmtree(SCRATCH, ignore_errors=True)
    out = SCRATCH / "dist"
    zip_path = [p for p in release.build(out, None) if p.suffix == ".zip"][0]
    with zipfile.ZipFile(zip_path) as zf:
        zf.extractall(INSTALL.parent)
    SERVE.mkdir(parents=True)


def serve_version(version, broken=False):
    """SERVE 에 version 판의 팩·매니페스트를 둔다(코드는 지금 obs/ 그대로, rtc_version 만 바꿈)."""
    files = release.core_files()
    files["core/rtc_version.lua"] = re.sub(rb'"\d+\.\d+\.\d+"', f'"{version}"'.encode(), files["core/rtc_version.lua"])
    if broken:
        entry = files["core/readytocue.lua"].decode("utf-8")
        assert BROKEN_MARK in entry
        files["core/readytocue.lua"] = entry.replace(BROKEN_MARK, BROKEN_MARK + BROKEN_LINE).encode("utf-8")
    pack = pack_manifest.build_pack(files)
    name = pack_manifest.pack_name(version)
    text = pack_manifest.build_manifest(version, "2026-12-03", [f"시험 판 {version}"], files, pack=pack,
                                        url=f"http://127.0.0.1:{PORT}/{name}")
    (SERVE / name).write_bytes(pack)
    (SERVE / "manifest.txt").write_text(text, encoding="utf-8")


# ---------------- 상태 ----------------
def state():
    lines = STATE.read_text(encoding="utf-8").splitlines() if STATE.exists() else []
    values, bad = {}, []
    for line in lines[1:]:
        key, _, value = line.partition(" ")
        if key == "bad":
            bad.append(value)
        else:
            values[key] = value
    values["bad"] = bad
    return values


def forget_check():
    """다음 시작에서 자동 확인이 다시 돌게 last_check 를 0 으로(6시간 간격 건너뛰기, 시험 전용)."""
    text = STATE.read_text(encoding="utf-8")
    STATE.write_text(re.sub(r"(?m)^last_check .*$", "last_check 0", text), encoding="utf-8")


def requests(prefix):
    if not REQ_LOG.exists():
        return 0
    return sum(1 for line in REQ_LOG.read_text(encoding="utf-8").splitlines() if json.loads(line)["path"].startswith(prefix))


def build_collection():
    h.build_collection(with_script=False)
    data = json.loads(h.COLLECTION_FILE.read_text(encoding="utf-8"))
    data["modules"]["scripts-tool"] = [{"path": (INSTALL / "readytocue.lua").as_posix(), "settings": {
        "upd_url": f"http://127.0.0.1:{PORT}/manifest.txt", "upd_first_delay_s": 2, "upd_auto_check": True}}]
    h.COLLECTION_FILE.write_text(json.dumps(data, ensure_ascii=False), encoding="utf-8")


def obs_log_since(started):
    logs = sorted((h.OBS_DIR / "logs").glob("*.txt"), key=lambda p: p.stat().st_mtime)
    logs = [p for p in logs if p.stat().st_mtime >= started]
    return logs[-1].read_text(encoding="utf-8", errors="replace") if logs else ""


# ---------------- 한 번 켜기 ----------------
async def run_obs(until, timeout_s, extra=None):
    """OBS 를 켜고 until() 이 참이 되거나 시간이 다 될 때까지 기다린 뒤 끈다. 돌려줌: 그 실행의 OBS 로그."""
    started = time.time()
    h.start_obs()
    o = h.Obs()
    await o.connect()
    deadline = time.time() + timeout_s
    while time.time() < deadline and not until():
        await asyncio.sleep(1)
    if extra is not None:
        await extra(o)
    await o.ws.close()
    h.quit_obs()
    time.sleep(2)
    return obs_log_since(started)


async def feature_check(o):
    await o.call("SetCurrentPreviewScene", {"sceneName": "MM_B"})
    await asyncio.sleep(2.5)
    st, _ = await o.state("MM_vidB")
    px = await o.pixel("MM_vidB")
    check("U2 새 판에서도 미리보기 첫 화면", st == "PAUSED" and h.is_red(px), f"state={st} px={px}")


async def scenario():
    install_zip()
    server = subprocess.Popen([sys.executable, str(Path(__file__).parent / "update_server.py"), "--port", str(PORT),
                               "--dir", str(SERVE), "--log", str(REQ_LOG)], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    try:
        build_collection()
        serve_version(NEW)
        log = await run_obs(lambda: state().get("active") == NEW, WAIT_DOWNLOAD_S)
        check(f"U1 {BASE} 으로 시작", f"loaded v{BASE}" in log)
        check(f"U1 새 판 {NEW} 을 받아 둠(active {NEW}, 확인 전)", state().get("active") == NEW and state().get("verified") == "no",
              f"{state()} 팩 요청 {requests(f'/readytocue-v{NEW}.pack')}")

        log = await run_obs(lambda: state().get("verified") == "yes", 45, feature_check)
        check(f"U2 다시 켜면 {NEW} 로 뜸", f"loaded v{NEW}" in log)
        check("U2 첫 시작이 끝까지 떠서 확인됨(verified yes)", state().get("verified") == "yes", f"{state()}")

        serve_version(BROKEN, broken=True)
        forget_check()
        await run_obs(lambda: state().get("active") == BROKEN, WAIT_DOWNLOAD_S)
        check(f"U3 고장 난 {BROKEN} 를 받아 둠", state().get("active") == BROKEN, f"{state()}")

        log = await run_obs(lambda: BROKEN in state().get("bad", []), 20)
        check(f"U4 {BROKEN} 실행 오류 → 이전 판 {NEW} 로, bad {BROKEN}", state().get("active") == NEW and BROKEN in state()["bad"],
              f"{state()} 로그 오류줄={f'시험용 고장 {BROKEN}' in log}")

        forget_check()
        before = requests(f"/readytocue-v{BROKEN}.pack")
        log = await run_obs(lambda: state().get("last_check", "0") != "0", 30)
        check(f"U5 다시 켜면 {NEW} 로 뜸", f"loaded v{NEW}" in log)
        check("U5 매니페스트는 다시 봤지만 bad 판은 안 받음", state().get("last_check", "0") != "0"
              and requests(f"/readytocue-v{BROKEN}.pack") == before, f"{state()}")
    finally:
        server.terminate()


def main():
    h.ensure_ready()
    backup = h.USER_INI.with_name("user.ini.rtc-upd-e2e.bak")
    shutil.copy2(h.USER_INI, backup)
    try:
        asyncio.run(scenario())
    finally:
        h.quit_obs()
        shutil.copy2(backup, h.USER_INI)
        backup.unlink()
        h.COLLECTION_FILE.unlink(missing_ok=True)
        h.COLLECTION_FILE.with_suffix(".json.bak").unlink(missing_ok=True)
        h.HOST.cleanup()
        print("user.ini 원복, 시험 장면 모음 삭제")
    print(f"== {sum(h.results)}/{len(h.results)} 통과")
    sys.exit(0 if all(h.results) else 1)


if __name__ == "__main__":
    main()
