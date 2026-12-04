# ReadyToCue — https://github.com/studiodandance/readytocue
# Copyright (c) 2026 studio dandance (studiodandance@gmail.com). All rights reserved.
# License: ReadyToCue License (LICENSE) — 무료 사용만 허락, 수정·재배포·판매 금지. 이 표기를 지우지 말 것.
"""OBS 실측 시험: 시험용 장면 모음(MM_test)으로 OBS 를 켜고 websocket 으로 확인한다(맥·윈도우).

사용: python3 tests/e2e_obs.py baseline   # 스크립트 없이 — 문제(미리보기 빈 화면) 재현
      python3 tests/e2e_obs.py script     # 스크립트 넣고 — 첫 화면·송출 재생·되감기·일괄 적용(개별 지정 건너뜀)·새 소스 자동 적용
윈도우: RTC_OBS_PORTABLE=<포터블 OBS 폴더> 를 주고 돌린다(tests/obs_host.py). 시험 영상은 맥에서 만든 out/ 것을 복사해 둔다.
전제: OBS 꺼져 있음, obs-websocket 포트 4455 인증 없음. user.ini 는 백업했다가 끝나면 되돌린다(시험 장면 모음 파일도 지운다).
"""
import asyncio
import base64
import io
import json
import shutil
import subprocess
import sys
import time
import uuid
from pathlib import Path

import websockets
from PIL import Image

sys.path.insert(0, str(Path(__file__).resolve().parent))
from obs_host import HOST, WS_PORT  # noqa: E402

ROOT = Path(__file__).resolve().parents[1]
OBS_DIR = HOST.obs_dir
SCENES_DIR = OBS_DIR / "basic/scenes"
USER_INI = OBS_DIR / "user.ini"
COLLECTION = "MM_test"
COLLECTION_FILE = SCENES_DIR / f"{COLLECTION}.json"
FIXTURE = ROOT / "out/fixture_red_blue.mp4"
SCRIPT = ROOT / "obs/readytocue.lua"
URL = f"ws://127.0.0.1:{WS_PORT}"
RED_SECONDS = 0.5
CLIP_SECONDS = 3

results = []


def check(name, ok, detail=""):
    results.append(ok)
    print(f"{'PASS' if ok else 'FAIL'}  {name}  {detail}")


# ---------------- 준비 ----------------
def make_fixture():
    """앞 0.5초 빨강, 뒤 파랑인 3초 영상(첫 화면이 빨강인지로 판정)."""
    if FIXTURE.exists():
        return
    FIXTURE.parent.mkdir(parents=True, exist_ok=True)
    flt = f"color=c=red:s=320x180:r=30:d={RED_SECONDS}[a];color=c=blue:s=320x180:r=30:d={CLIP_SECONDS - RED_SECONDS}[b];[a][b]concat=n=2:v=1:a=0"
    subprocess.run(["ffmpeg", "-y", "-loglevel", "error", "-filter_complex", flt, "-pix_fmt", "yuv420p", str(FIXTURE)], check=True)


def media(name, settings, private=None):
    return {"name": name, "uuid": str(uuid.uuid4()), "id": "ffmpeg_source", "versioned_id": "ffmpeg_source", "settings": settings,
            "private_settings": private or {}}


def scene(name, children):
    items = [{"name": c["name"], "source_uuid": c["uuid"], "visible": True, "id": i + 1, "pos": {"x": 0.0, "y": 0.0},
              "scale": {"x": 1.0, "y": 1.0}, "align": 5} for i, c in enumerate(children)]
    return {"name": name, "uuid": str(uuid.uuid4()), "id": "scene", "versioned_id": "scene",
            "settings": {"id_counter": len(items), "custom_size": False, "items": items}}


def build_collection(with_script):
    # 스크립트 경로는 '/' 로 — OBS 스크립트 창(Qt)도 윈도우에서 C:/... 로 넘기고, OBS Lua 는 '/' 로만 폴더를 가른다
    path = str(FIXTURE)
    vid_a = media("MM_vidA", {"local_file": path})
    vid_b = media("MM_vidB", {"local_file": path})
    vid_c = media("MM_vidC", {"local_file": path})
    # MM_vidD = 개별 지정된 소스(스크립트 '이 소스에 적용'이 남기는 비공개 설정과 같게) → 전체 적용이 건너뛰어야 한다
    vid_d = media("MM_vidD", {"local_file": path, "hw_decode": False}, {"rtc_individual": True})
    sc_c = scene("MM_C", [vid_c])
    scenes = [scene("MM_A", [vid_a]), scene("MM_B", [vid_b, sc_c]), sc_c, scene("MM_D", [vid_d])]
    modules = {}
    if with_script:
        modules["scripts-tool"] = [{"path": SCRIPT.as_posix(), "settings": {
            "def_looping": True, "first_frame": True, "rewind_on_end": True, "auto_new": True}}]
    data = {"name": COLLECTION, "sources": [vid_a, vid_b, vid_c, vid_d] + scenes, "groups": [],
            "scene_order": [{"name": s["name"]} for s in scenes], "current_scene": "MM_A", "current_program_scene": "MM_A",
            "transitions": [], "current_transition": "자르기", "transition_duration": 300, "modules": modules,
            "resolution": {"x": 1920, "y": 1080}, "version": 2}
    COLLECTION_FILE.parent.mkdir(parents=True, exist_ok=True)   # 처음 푼 포터블 OBS 엔 아직 없다
    COLLECTION_FILE.write_text(json.dumps(data, ensure_ascii=False), encoding="utf-8")


# ---------------- OBS 켜기·끄기 ----------------
def start_obs():
    text = USER_INI.read_text(encoding="utf-8").replace("ConfirmOnExit=true", "ConfirmOnExit=false")
    USER_INI.write_text(text, encoding="utf-8")
    HOST.start(["--collection", COLLECTION, "--studio-mode", "--scene", "MM_A", "--disable-shutdown-check"])


def quit_obs():
    return HOST.quit()


def ensure_ready():
    """OBS 가 켜져 있으면 중단(사용 중일 수 있음). 아니면 시험 영상·OBS 설정을 준비한다."""
    if HOST.is_running():
        sys.exit("OBS 켜져 있음 — 중단(사용 중일 수 있음)")
    HOST.prepare()
    make_fixture()


# ---------------- websocket ----------------
class Obs:
    async def connect(self):
        for _ in range(40):
            try:
                self.ws = await websockets.connect(URL, max_size=None)
                break
            except OSError:
                await asyncio.sleep(1)
        hello = json.loads(await self.ws.recv())
        await self.ws.send(json.dumps({"op": 1, "d": {"rpcVersion": hello["d"]["rpcVersion"], "eventSubscriptions": 0}}))
        await self.ws.recv()

    async def call(self, rtype, data=None):
        rid = uuid.uuid4().hex
        await self.ws.send(json.dumps({"op": 6, "d": {"requestType": rtype, "requestId": rid, "requestData": data or {}}}))
        while True:
            msg = json.loads(await self.ws.recv())
            if msg["op"] == 7 and msg["d"]["requestId"] == rid:
                if not msg["d"]["requestStatus"]["result"]:
                    raise RuntimeError(f"{rtype} 실패: {msg['d']['requestStatus']}")
                return msg["d"].get("responseData", {})

    async def state(self, name):
        st = await self.call("GetMediaInputStatus", {"inputName": name})
        return st["mediaState"].replace("OBS_MEDIA_STATE_", ""), st.get("mediaCursor")

    async def pixel(self, name):
        """가운데 픽셀 RGBA. 그릴 화면이 없으면(크기 0) OBS 가 스크린샷을 거부하므로 None = 빈 화면."""
        try:
            shot = await self.call("GetSourceScreenshot", {"sourceName": name, "imageFormat": "png", "imageWidth": 64})
        except RuntimeError:
            return None
        img = Image.open(io.BytesIO(base64.b64decode(shot["imageData"].split(",", 1)[1]))).convert("RGBA")
        return img.getpixel((img.width // 2, img.height // 2))

    async def settings(self, name):
        return (await self.call("GetInputSettings", {"inputName": name}))["inputSettings"]


def is_red(px):
    return px is not None and px[3] > 200 and px[0] > 180 and px[1] < 80 and px[2] < 80


def is_blue(px):
    return px is not None and px[3] > 200 and px[2] > 180 and px[0] < 80


def is_blank(px):
    return px is None or px[3] == 0 or max(px[:3]) < 10


# ---------------- 시험 ----------------
async def run_baseline(o):
    await o.call("SetCurrentPreviewScene", {"sceneName": "MM_B"})
    await asyncio.sleep(3)
    st, _ = await o.state("MM_vidB")
    px = await o.pixel("MM_vidB")
    check("[문제 재현] 스크립트 없이 미리보기 장면 영상은 빈 화면", is_blank(px), f"state={st} px={px}")


async def run_script(o):
    s = await o.settings("MM_vidA")
    check("불러올 때 있던 소스에는 기본값 자동 적용 안 함", "looping" not in s, f"settings={s}")

    # 멀티뷰에만 보이는 장면(MM_B·MM_D)의 영상은 열지 않는다(미리보기·송출 = MM_A)
    await o.call("OpenVideoMixProjector", {"videoMixType": "OBS_WEBSOCKET_VIDEO_MIX_TYPE_MULTIVIEW"})
    await asyncio.sleep(2.5)
    states = {n: (await o.state(n))[0] for n in ("MM_vidB", "MM_vidC", "MM_vidD")}
    check("멀티뷰에만 보이는 영상은 열지 않음", set(states.values()) == {"NONE"}, f"{states}")

    # 눈을 끈 채 미리보기에 올리면 그 영상은 열지 않고, 눈을 켜면 첫 화면을 띄운다
    item = (await o.call("GetSceneItemId", {"sceneName": "MM_B", "sourceName": "MM_vidB"}))["sceneItemId"]
    await o.call("SetSceneItemEnabled", {"sceneName": "MM_B", "sceneItemId": item, "sceneItemEnabled": False})
    await o.call("SetCurrentPreviewScene", {"sceneName": "MM_B"})
    await asyncio.sleep(1.5)
    st, _ = await o.state("MM_vidB")
    check("미리보기에서 눈 꺼진 영상은 열지 않음", st == "NONE", f"state={st}")
    await o.call("SetSceneItemEnabled", {"sceneName": "MM_B", "sceneItemId": item, "sceneItemEnabled": True})
    await asyncio.sleep(2.5)
    for name in ("MM_vidB", "MM_vidC"):
        st, cur = await o.state(name)
        px = await o.pixel(name)
        check(f"미리보기 첫 화면 표시 {name}", st == "PAUSED" and is_red(px), f"state={st} cursor={cur} px={px}")

    await o.call("SetCurrentProgramScene", {"sceneName": "MM_B"})
    await asyncio.sleep(0.25)
    st, cur = await o.state("MM_vidB")
    check("송출로 넘기면 처음부터 재생", st == "PLAYING" and cur is not None and cur < 600, f"state={st} cursor={cur}")
    await asyncio.sleep(1.2)
    st, cur = await o.state("MM_vidB")
    px = await o.pixel("MM_vidB")
    check("송출 중 계속 재생(파랑 구간 도달)", st == "PLAYING" and is_blue(px), f"state={st} cursor={cur} px={px}")

    await o.call("SetCurrentProgramScene", {"sceneName": "MM_A"})
    await o.call("SetCurrentPreviewScene", {"sceneName": "MM_B"})
    await asyncio.sleep(2.5)
    st, cur = await o.state("MM_vidB")
    px = await o.pixel("MM_vidB")
    check("송출에서 내려온 뒤 다시 첫 화면", st == "PAUSED" and is_red(px), f"state={st} cursor={cur} px={px}")

    for _ in range(4):   # 송출로 보냈다 1.5초 안에 내리기를 반복해도 파일 오류로 오인하지 않는다
        await o.call("SetCurrentProgramScene", {"sceneName": "MM_B"})
        await asyncio.sleep(0.4)
        await o.call("SetCurrentProgramScene", {"sceneName": "MM_A"})
        await asyncio.sleep(0.9)
    await asyncio.sleep(2)
    st, cur = await o.state("MM_vidB")
    px = await o.pixel("MM_vidB")
    check("송출 빠른 왕복 4번 뒤에도 첫 화면", st == "PAUSED" and is_red(px), f"state={st} cursor={cur} px={px}")

    await asyncio.sleep(CLIP_SECONDS + 2)
    st, cur = await o.state("MM_vidA")
    px = await o.pixel("MM_vidA")
    check("송출 영상이 끝나면 첫 화면으로 되감아 멈춤", st == "PAUSED" and is_red(px), f"state={st} cursor={cur} px={px}")

    # 속성 창에서 직접 바꾼 것처럼(OBS 가 source_update 신호를 냄) MM_vidC 속도를 바꾸면 자동 개별 지정 → 전체 적용이 건너뜀
    await o.call("SetInputSettings", {"inputName": "MM_vidC", "inputSettings": {"speed_percent": 150}, "overlay": True})
    await asyncio.sleep(0.5)
    await o.call("TriggerHotkeyByName", {"hotkeyName": "readytocue.apply_all"})
    await asyncio.sleep(0.5)
    loops = {n: (await o.settings(n)).get("looping") for n in ("MM_vidA", "MM_vidB", "MM_vidC", "MM_vidD")}
    check("모든 미디어 소스에 적용(개별 지정 MM_vidD·속성 창에서 바꾼 MM_vidC 는 그대로)",
          loops == {"MM_vidA": True, "MM_vidB": True, "MM_vidC": None, "MM_vidD": None}, f"{loops}")

    await o.call("CreateInput", {"sceneName": "MM_D", "inputName": "MM_new", "inputKind": "ffmpeg_source",
                                 "inputSettings": {"local_file": str(FIXTURE)}})
    await asyncio.sleep(0.5)
    s = await o.settings("MM_new")
    check("새로 만든 미디어 소스에 기본값 자동 적용", s.get("looping") is True, f"settings={s}")


def script_errors_in_log(since):
    logs = sorted((OBS_DIR / "logs").glob("*.txt"), key=lambda p: p.stat().st_mtime)
    if not logs or logs[-1].stat().st_mtime < since:
        return None
    text = logs[-1].read_text(encoding="utf-8", errors="replace")
    loaded = "[ReadyToCue] loaded v" in text
    errors = [line for line in text.splitlines() if "readytocue" in line and ("error" in line.lower() or "오류" in line)]
    errors += [line for line in text.splitlines() if "[ReadyToCue] error" in line]
    return loaded, errors


async def main(mode):
    ensure_ready()
    backup = USER_INI.with_name("user.ini.rtc-e2e.bak")
    shutil.copy2(USER_INI, backup)
    started = time.time()
    try:
        build_collection(with_script=(mode == "script"))
        start_obs()
        o = Obs()
        await o.connect()
        await asyncio.sleep(4)
        await (run_script(o) if mode == "script" else run_baseline(o))
        await o.ws.close()
    finally:
        quit_ok = quit_obs()
        shutil.copy2(backup, USER_INI)
        backup.unlink()
        COLLECTION_FILE.unlink(missing_ok=True)
        COLLECTION_FILE.with_suffix(".json.bak").unlink(missing_ok=True)
        HOST.cleanup()
        print(f"OBS 종료 {'됨' if quit_ok else '실패'}, user.ini 원복, 시험 장면 모음 삭제")
    if mode == "script":
        log = script_errors_in_log(started)
        check("OBS 로그: 스크립트 불러옴·오류 없음", log is not None and log[0] and not log[1], f"{log}")
    print(f"== {sum(results)}/{len(results)} 통과")
    sys.exit(0 if all(results) else 1)


if __name__ == "__main__":
    asyncio.run(main(sys.argv[1] if len(sys.argv) > 1 else "script"))
