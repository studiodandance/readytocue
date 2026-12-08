# ReadyToCue — https://github.com/studiodandance/readytocue
# Copyright (c) 2026 studio dandance (studiodandance@gmail.com). All rights reserved.
# License: ReadyToCue License (LICENSE) — 무료 사용만 허락, 수정·재배포·판매 금지. 이 표기를 지우지 말 것.
"""시험용 OBS 켜기·끄기·설정 폴더 — 맥(설치된 OBS)과 윈도우(포터블 OBS).

맥: 설치된 OBS 를 `open -a OBS` 로 켠다(설정 = ~/Library/Application Support/obs-studio).
윈도우: 환경 변수 RTC_OBS_PORTABLE 에 포터블 OBS 폴더(공식 zip 을 푼 곳)를 주면 그 OBS 만 쓴다.
  설정은 그 폴더 안 config/ 에 따로 생겨 설치된 OBS 와 섞이지 않는다.
  SSH 로 시험을 돌려도 OBS 는 로그인된 화면(대화형 세션)에 떠야 하므로 작업 스케줄러(/IT)로 켜고 끈다.
"""
import json
import os
import subprocess
import sys
import time
from pathlib import Path

WS_PORT = 4455
WIN_CONSOLE = {"encoding": "oem", "errors": "replace"}   # 윈도우 명령 출력은 한글 코드페이지(cp949)
QUIT_WAIT_S = 60
QUIT_TRIES = 3   # 윈도우: 닫기 신호를 보내는 횟수(프로젝터 같은 창이 먼저 닫힐 수 있음)
IS_WINDOWS = sys.platform == "win32"
PORTABLE_ROOT = Path(os.environ["RTC_OBS_PORTABLE"]) if os.environ.get("RTC_OBS_PORTABLE") else None
START_TASK = "rtc_e2e_start"
QUIT_TASK = "rtc_e2e_quit"


def _check_platform():
    if IS_WINDOWS and PORTABLE_ROOT is None:
        sys.exit("윈도우에서는 RTC_OBS_PORTABLE=<포터블 OBS 폴더> 가 필요합니다(설치된 OBS 는 건드리지 않음)")


# ---------------- 맥 ----------------
class MacHost:
    obs_dir = Path.home() / "Library/Application Support/obs-studio"

    def prepare(self):
        """설치된 OBS 를 그대로 쓴다 — 준비할 것 없음."""

    def start(self, args):
        # 출력 통로를 물려주면 파이프(| tail)가 caffeinate 가 끝날 때까지 닫히지 않는다
        subprocess.Popen(["caffeinate", "-u", "-d", "-t", "300"], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        subprocess.run(["open", "-g", "-a", "OBS", "--args", *args], check=True)

    def quit(self):
        subprocess.run(["osascript", "-e", 'quit app "OBS"'], check=False, capture_output=True)
        return _wait_until(lambda: not self.is_running(), QUIT_WAIT_S)

    def is_running(self):
        return subprocess.run(["pgrep", "-x", "OBS"], capture_output=True).returncode == 0

    def cleanup(self):
        """맥은 남기는 것 없음."""


# ---------------- 윈도우 포터블 ----------------
class WinPortableHost:
    def __init__(self, root):
        self.root = root
        self.bin_dir = root / "bin" / "64bit"
        self.obs_dir = root / "config" / "obs-studio"
        self.work = root.parent

    def prepare(self):
        """처음 켤 때 뜨는 창(자동 구성 마법사·종료 확인)을 끄고 websocket 을 인증 없이 켠다."""
        (self.root / "portable_mode.txt").write_text("", encoding="ascii")
        self.obs_dir.mkdir(parents=True, exist_ok=True)
        user_ini = self.obs_dir / "user.ini"
        if not user_ini.exists():
            user_ini.write_text("[General]\nFirstRun=true\nConfirmOnExit=false\n", encoding="utf-8")
        ws_dir = self.obs_dir / "plugin_config" / "obs-websocket"
        ws_dir.mkdir(parents=True, exist_ok=True)
        (ws_dir / "config.json").write_text(json.dumps({
            "alerts_enabled": False, "auth_required": False, "first_load": False,
            "server_enabled": True, "server_password": "", "server_port": WS_PORT}, indent=2), encoding="utf-8")

    def _run_in_desktop(self, task, lines):
        """로그인된 화면(대화형 세션)에서 명령을 돌린다 — SSH 세션(세션 0)에서 띄운 창은 화면에 안 뜬다."""
        cmd_file = self.work / f"{task}.cmd"
        cmd_file.write_text("\r\n".join(lines) + "\r\n", encoding="mbcs")
        subprocess.run(["schtasks", "/Create", "/TN", task, "/TR", str(cmd_file), "/SC", "ONCE", "/ST", "23:59",
                        "/IT", "/F"], check=True, capture_output=True)
        subprocess.run(["schtasks", "/Run", "/TN", task], check=True, capture_output=True)

    def start(self, args):
        quoted = " ".join(f'"{a}"' for a in args)
        self._run_in_desktop(START_TASK, [
            f'cd /d "{self.bin_dir}"',
            f'start "" obs64.exe --portable --disable-updater --disable-missing-files-check {quoted}'])

    def _pids(self):
        """이 포터블 폴더의 obs64.exe 만 — 설치된 OBS 는 끄지 않는다."""
        script = ("Get-CimInstance Win32_Process -Filter \"Name='obs64.exe'\" | "
                  "ForEach-Object { [string]$_.ProcessId + '|' + $_.ExecutablePath }")
        out = subprocess.run(["powershell", "-NoProfile", "-Command", script], capture_output=True, text=True, **WIN_CONSOLE).stdout
        mine = str(self.bin_dir).lower()
        return [line.split("|", 1)[0] for line in out.splitlines()
                if "|" in line and line.split("|", 1)[1].lower().startswith(mine)]

    def quit(self):
        # /F 없이 = 창 닫기 신호 → OBS 가 정상 종료(장면 저장·script_unload).
        # 신호는 창 하나에만 가므로 프로젝터 창이 열려 있으면 그 창만 닫힌다 → 꺼질 때까지 몇 번 보낸다
        for _ in range(QUIT_TRIES):
            pids = self._pids()
            if not pids:
                return True
            self._run_in_desktop(QUIT_TASK, [f"taskkill /PID {pid}" for pid in pids])
            if _wait_until(lambda: not self._pids(), QUIT_WAIT_S // QUIT_TRIES):
                return True
        return not self._pids()

    def is_running(self):
        out = subprocess.run(["tasklist", "/FI", "IMAGENAME eq obs64.exe", "/NH"], capture_output=True, text=True,
                             **WIN_CONSOLE).stdout
        return "obs64.exe" in out.lower()

    def cleanup(self):
        """시험용 작업 예약을 지운다."""
        for task in (START_TASK, QUIT_TASK):
            subprocess.run(["schtasks", "/Delete", "/TN", task, "/F"], capture_output=True)


def _wait_until(done, timeout_s):
    for _ in range(timeout_s):
        if done():
            return True
        time.sleep(1)
    return done()


_check_platform()
HOST = WinPortableHost(PORTABLE_ROOT) if PORTABLE_ROOT is not None else MacHost()
