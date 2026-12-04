# ReadyToCue — https://github.com/studiodandance/readytocue
# Copyright (c) 2026 studio dandance (studiodandance@gmail.com). All rights reserved.
# License: ReadyToCue License (LICENSE) — 무료 사용만 허락, 수정·재배포·판매 금지. 이 표기를 지우지 말 것.
"""업데이트 시험용 로컬 서버 — 폴더를 127.0.0.1 에만 내주고 받은 요청을 한 줄 JSON 으로 남긴다.

auto-chroma tools/e2e/upd_mac_server.py 와 같은 방식(밖으로 열지 않음).
사용: update_server.py --port <포트> --dir <내줄 폴더> --log <요청 기록 파일>
"""
import argparse
import json
import sys
import time
from functools import partial
from http.server import SimpleHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path

LOOPBACK = "127.0.0.1"


class LoggingHandler(SimpleHTTPRequestHandler):
    log_path: Path

    def log_message(self, format: str, *args: object) -> None:  # noqa: A002 - 표준 시그니처, 화면 출력 없음
        return

    def send_response(self, code: int, message: str | None = None) -> None:
        record = {"t": round(time.time(), 2), "method": self.command, "path": self.path, "status": code}
        with self.log_path.open("a", encoding="utf-8") as handle:
            handle.write(json.dumps(record, ensure_ascii=False) + "\n")
        super().send_response(code, message)


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--port", type=int, required=True)
    parser.add_argument("--dir", type=Path, required=True)
    parser.add_argument("--log", type=Path, required=True)
    args = parser.parse_args()
    args.log.touch()
    handler = type("Handler", (LoggingHandler,), {"log_path": args.log})
    server = ThreadingHTTPServer((LOOPBACK, args.port), partial(handler, directory=str(args.dir)))
    server.serve_forever()
    return 0


if __name__ == "__main__":
    sys.exit(main())
