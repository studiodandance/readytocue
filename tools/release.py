# ReadyToCue — https://github.com/studiodandance/readytocue
# Copyright (c) 2026 studio dandance (studiodandance@gmail.com). All rights reserved.
# License: ReadyToCue License (LICENSE) — 무료 사용만 허락, 수정·재배포·판매 금지. 이 표기를 지우지 말 것.
"""배포 파일 만들기: 설치 zip + 업데이트 팩 + manifest.txt (형식 SSOT = tools/pack_manifest.py).

사용:
  python3 tools/release.py                      # dist/v<판>/ 에 세 파일을 만든다
  python3 tools/release.py --out 폴더 --url-base http://127.0.0.1:18474   # 로컬 시험 서버용(매니페스트의 팩 주소만 바뀜)

배치(zip): readytocue/readytocue.lua(스텁) + readytocue/core/<코드 전부> + README.md(docs/install.md) + README.ko.md(docs/install.ko.md) + LICENSE + LICENSE.ko.md
판 SSOT = obs/rtc_version.lua. CHANGELOG.md 맨 위 판이 같아야 한다(다르면 중단).
"""
from __future__ import annotations

import argparse
import re
import sys
import zipfile
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import pack_manifest  # noqa: E402

ROOT = Path(__file__).resolve().parents[1]
OBS_DIR = ROOT / "obs"
STUB_SOURCE = OBS_DIR / "stub" / "readytocue.lua"
VERSION_FILE = OBS_DIR / "rtc_version.lua"
CHANGELOG = ROOT / "CHANGELOG.md"
# zip 에 넣는 문서: (원본, zip 안 이름). zip 안 한글 이름은 일부 해제 도구에서 깨진다
ZIP_DOCS = ((ROOT / "docs" / "install.md", "README.md"), (ROOT / "docs" / "install.ko.md", "README.ko.md"), (ROOT / "LICENSE", "LICENSE"), (ROOT / "LICENSE.ko.md", "LICENSE.ko.md"))
ZIP_ROOT = "readytocue"
ZIP_NAME_FMT = "readytocue-v{version}.zip"
MANIFEST_NAME = "manifest.txt"
VERSION_RE = re.compile(r'VERSION\s*=\s*"(\d+\.\d+\.\d+)"')


def code_version() -> str:
    match = VERSION_RE.search(VERSION_FILE.read_text(encoding="utf-8"))
    if match is None:
        raise SystemExit(f"{VERSION_FILE.name} 에서 VERSION 을 읽지 못했습니다")
    return match.group(1)


def core_files() -> dict[str, bytes]:
    """팩·zip 의 core/ 파일 = obs/ 바로 아래 .lua 전부(스텁 폴더 제외), 이름순."""
    return {f"{pack_manifest.CORE_PREFIX}{p.name}": p.read_bytes() for p in sorted(OBS_DIR.glob("*.lua"))}


def write_zip(path: Path, files: dict[str, bytes]) -> None:
    with zipfile.ZipFile(path, "w", zipfile.ZIP_DEFLATED) as zf:
        zf.writestr(f"{ZIP_ROOT}/{STUB_SOURCE.name}", STUB_SOURCE.read_bytes())
        for source, name in ZIP_DOCS:
            zf.writestr(f"{ZIP_ROOT}/{name}", source.read_bytes())
        for name, data in files.items():
            zf.writestr(f"{ZIP_ROOT}/{name}", data)


def build(out_dir: Path, url_base: str | None) -> list[Path]:
    version = code_version()
    top_version, released, notes = pack_manifest.parse_changelog_top(CHANGELOG.read_text(encoding="utf-8"))
    if top_version != version:
        raise SystemExit(f"CHANGELOG 맨 위 판 {top_version} 이 rtc_version.lua 판 {version} 과 다릅니다")
    files = core_files()
    pack = pack_manifest.build_pack(files)
    pack_name = pack_manifest.pack_name(version)
    url = f"{url_base.rstrip('/')}/{pack_name}" if url_base else None
    stubs = {STUB_SOURCE.name: STUB_SOURCE.read_bytes()}
    manifest = pack_manifest.build_manifest(version, released, notes, files, stubs=stubs, pack=pack, url=url)
    pack_manifest.verify_pack(pack_manifest.parse_manifest(manifest), pack)   # 만든 것을 엄격한 읽기로 다시 검사
    out_dir.mkdir(parents=True, exist_ok=True)
    outputs = [out_dir / MANIFEST_NAME, out_dir / pack_name, out_dir / ZIP_NAME_FMT.format(version=version)]
    outputs[0].write_text(manifest, encoding="utf-8")
    outputs[1].write_bytes(pack)
    write_zip(outputs[2], files)
    return outputs


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--out", type=Path, default=None, help="출력 폴더(기본 dist/v<판>)")
    parser.add_argument("--url-base", default=None, help="팩 주소 앞부분(로컬 시험 서버). 없으면 GitHub 릴리스 주소")
    args = parser.parse_args()
    out_dir = args.out or ROOT / "dist" / f"v{code_version()}"
    for path in build(out_dir, args.url_base):
        print(f"{path}  {path.stat().st_size} bytes")


if __name__ == "__main__":
    main()
