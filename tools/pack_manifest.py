# ReadyToCue — https://github.com/studiodandance/readytocue
# Copyright (c) 2026 studio dandance (studiodandance@gmail.com). All rights reserved.
# License: ReadyToCue License (LICENSE) — 무료 사용만 허락, 수정·재배포·판매 금지. 이 표기를 지우지 말 것.
"""매니페스트·팩 형식 SSOT (PLAN [53][54], 설계 §6.4·W19). 만드는 쪽(release.py)과 읽는 쪽(release_pc_rules.py)이 모두 여기를 쓴다.
# (auto-chroma tools/pack_manifest.py 에서 이식, 2026-12-03. 형식 동일 — 머리글·팩 이름·저장소 주소만 mm)

매니페스트(manifest.txt) 줄 형식 — 한 줄 한 항목, 순서 고정, 맨 끝 `end`:
    rtc-manifest 1
    channel stable
    version 1.2.0
    released 2026-11-20
    note <요약 한 줄>            (0~3줄, 각 80자 이하)
    min_obs 30.0.0
    min_stub 1
    pack <팩 이름> <크기> <sha256>
    url <팩 주소>
    file core/<이름>.(lua|effect) <크기> <sha256>   (1~64줄, 팩 안 순서 그대로)
    stub <진입 이름>.lua <크기> <sha256>            (0~3줄, 스텁 — 팩 밖, zip 루트에 있는 진입 스크립트. 출시 관문 PC 필수 계산용)
    end
팩 = `RTCPK1\\n` + file 줄 순서대로 파일 바이트. Lua 쪽 읽기는 obs/rtc_upd_manifest.lua(상수는 tests/test_pack_manifest.py 가 이 파일과 같은지 고정).
"""
from __future__ import annotations

import hashlib
import re
from collections.abc import Mapping
from dataclasses import dataclass, field

PACK_MAGIC = b"RTCPK1\n"
MANIFEST_HEADER = "rtc-manifest 1"
CHANNEL_STABLE = "stable"
CORE_PREFIX = "core/"
PACK_SUFFIX = ".pack"
PACK_NAME_FMT = "readytocue-v{version}.pack"
PUBLIC_REPO_URL = "https://github.com/studiodandance/readytocue"
PACK_URL_FMT = PUBLIC_REPO_URL + "/releases/download/v{version}/{pack}"
MIN_OBS_VERSION = "30.0.0"
MIN_STUB_VERSION = 1
MAX_FILES = 64
MAX_STUBS = 3
MAX_PACK_BYTES = 2 * 1024 * 1024
MAX_NOTES = 3
MAX_NOTE_CHARS = 80
END_LINE = "end"

VERSION_RE = re.compile(r"^\d+\.\d+\.\d+$")
DATE_RE = re.compile(r"^\d{4}-\d{2}-\d{2}$")
SHA_RE = re.compile(r"^[0-9a-f]{64}$")
CORE_NAME_RE = re.compile(r"^core/[a-z0-9_]+\.(lua|effect)$")
STUB_NAME_RE = re.compile(r"^[a-z0-9_]+\.lua$")
# 파일·스텁 줄(키, 이름, 크기, sha) — 출시 관문의 느슨한 읽기(entry_shas)도 같은 형태를 쓴다
ENTRY_KEYS = ("file", "stub")
ENTRY_FIELDS = 4
CHANGELOG_HEAD_RE = re.compile(r"^## (\d+\.\d+\.\d+) — (\d{4}-\d{2}-\d{2})\s*$")
CHANGELOG_NOTE_PREFIX = "- "


class ManifestError(ValueError):
    """매니페스트·변경 기록 형식 오류."""


@dataclass(frozen=True)
class Entry:
    name: str
    size: int
    sha256: str


@dataclass(frozen=True)
class Manifest:
    version: str
    released: str
    notes: tuple[str, ...]
    pack: Entry
    url: str
    files: tuple[Entry, ...]
    stubs: tuple[Entry, ...] = ()
    channel: str = CHANNEL_STABLE
    min_obs: str = MIN_OBS_VERSION
    min_stub: int = MIN_STUB_VERSION
    extra: dict[str, str] = field(default_factory=dict)


def sha256_hex(data: bytes) -> str:
    return hashlib.sha256(data).hexdigest()


def pack_name(version: str) -> str:
    return PACK_NAME_FMT.format(version=version)


def build_pack(files: Mapping[str, bytes]) -> bytes:
    """팩 바이트: 매직 + 이름순 파일 바이트(결정적)."""
    return PACK_MAGIC + b"".join(files[name] for name in sorted(files))


def _entry_line(key: str, name: str, data: bytes) -> str:
    return f"{key} {name} {len(data)} {sha256_hex(data)}"


def _check_notes(notes: list[str]) -> None:
    if len(notes) > MAX_NOTES:
        raise ManifestError(f"note 는 {MAX_NOTES}줄까지입니다")
    for note in notes:
        if not note or len(note) > MAX_NOTE_CHARS or "\n" in note:
            raise ManifestError(f"note 는 1~{MAX_NOTE_CHARS}자 한 줄이어야 합니다: {note!r}")


def build_manifest(version: str, released: str, notes: list[str], files: Mapping[str, bytes],
                   stubs: Mapping[str, bytes] | None = None, pack: bytes | None = None, url: str | None = None) -> str:
    """매니페스트 본문. files 이름은 `core/…` 형식. 같은 입력이면 같은 글자(결정적)."""
    if not VERSION_RE.match(version) or not DATE_RE.match(released):
        raise ManifestError("판 또는 게시 날짜 형식이 맞지 않습니다")
    _check_notes(notes)
    bad = sorted(n for n in files if not CORE_NAME_RE.match(n))
    if bad or not files or len(files) > MAX_FILES:
        raise ManifestError(f"파일 이름·수가 맞지 않습니다: {bad or len(files)}")
    stubs = stubs or {}
    if len(stubs) > MAX_STUBS or not all(STUB_NAME_RE.match(n) for n in stubs):
        raise ManifestError("스텁 이름·수가 맞지 않습니다")
    pack = build_pack(files) if pack is None else pack
    if len(pack) > MAX_PACK_BYTES:
        raise ManifestError("팩이 너무 큽니다")
    name = pack_name(version)
    lines = [MANIFEST_HEADER, f"channel {CHANNEL_STABLE}", f"version {version}", f"released {released}"]
    lines += [f"note {n}" for n in notes]
    lines += [f"min_obs {MIN_OBS_VERSION}", f"min_stub {MIN_STUB_VERSION}", _entry_line("pack", name, pack),
              f"url {url or PACK_URL_FMT.format(version=version, pack=name)}"]
    lines += [_entry_line("file", n, files[n]) for n in sorted(files)]
    lines += [_entry_line("stub", n, stubs[n]) for n in sorted(stubs)]
    return "\n".join([*lines, END_LINE]) + "\n"


def entry_shas(text: str) -> dict[str, str]:
    """`file`·`stub` 줄 → {이름: sha}. 머리·끝 검사 없는 느슨한 읽기(출시 관문의 PC 필수 계산용)."""
    parsed: dict[str, str] = {}
    for line in text.splitlines():
        parts = line.split()
        if len(parts) == ENTRY_FIELDS and parts[0] in ENTRY_KEYS:
            parsed[parts[1]] = parts[3]
    return parsed


def _entry(parts: list[str], name_re: re.Pattern[str]) -> Entry:
    if len(parts) != ENTRY_FIELDS or not name_re.match(parts[1]) or not parts[2].isdigit() or not SHA_RE.match(parts[3]):
        raise ManifestError(f"항목 줄 형식 오류: {' '.join(parts)}")
    return Entry(parts[1], int(parts[2]), parts[3])


def parse_manifest(text: str) -> Manifest:
    """엄격한 읽기(참조 구현). 머리·끝·중복·이름·크기 합계를 모두 검사하고 어긋나면 ManifestError."""
    lines = [ln.rstrip("\r") for ln in text.split("\n") if ln.strip()]
    if not lines or lines[0] != MANIFEST_HEADER:
        raise ManifestError("머리 줄이 없습니다")
    if lines[-1] != END_LINE:
        raise ManifestError("end 줄이 없습니다(잘림)")
    single: dict[str, str] = {}
    notes: list[str] = []
    files: list[Entry] = []
    stubs: list[Entry] = []
    pack: Entry | None = None
    for line in lines[1:-1]:
        key, _, rest = line.partition(" ")
        if key == "note":
            notes.append(rest)
        elif key == "file":
            files.append(_entry(line.split(), CORE_NAME_RE))
        elif key == "stub":
            stubs.append(_entry(line.split(), STUB_NAME_RE))
        elif key == "pack":
            if pack is not None:
                raise ManifestError("pack 줄 중복")
            pack = _entry(line.split(), re.compile(r"^readytocue-v[\d.]+\.pack$"))
        elif key in ("channel", "version", "released", "min_obs", "min_stub", "url"):
            if key in single:
                raise ManifestError(f"{key} 줄 중복")
            single[key] = rest
    _check_notes(notes)
    missing = [k for k in ("channel", "version", "released", "min_obs", "min_stub", "url") if k not in single]
    if missing or pack is None or not files:
        raise ManifestError(f"필수 줄 없음: {missing or 'pack/file'}")
    if len(files) > MAX_FILES or len(stubs) > MAX_STUBS or len({e.name for e in files}) != len(files):
        raise ManifestError("파일 수 초과 또는 이름 중복")
    version = single["version"]
    if not VERSION_RE.match(version) or not DATE_RE.match(single["released"]) or not single["min_stub"].isdigit():
        raise ManifestError("판·날짜·min_stub 형식 오류")
    if pack.name != pack_name(version) or pack.size > MAX_PACK_BYTES:
        raise ManifestError("팩 이름·크기 오류")
    if pack.size != len(PACK_MAGIC) + sum(e.size for e in files):
        raise ManifestError("팩 크기가 파일 크기 합계와 다릅니다")
    return Manifest(version, single["released"], tuple(notes), pack, single["url"], tuple(files), tuple(stubs),
                    single["channel"], single["min_obs"], int(single["min_stub"]))


def verify_pack(manifest: Manifest, pack: bytes) -> None:
    """팩 바이트가 매니페스트와 맞는지(매직·크기·SHA·파일별 구간 SHA). 어긋나면 ManifestError."""
    if not pack.startswith(PACK_MAGIC):
        raise ManifestError("팩 머리(RTCPK1)가 없습니다")
    if len(pack) != manifest.pack.size or sha256_hex(pack) != manifest.pack.sha256:
        raise ManifestError("팩 크기 또는 SHA 가 다릅니다")
    pos = len(PACK_MAGIC)
    for entry in manifest.files:
        chunk = pack[pos:pos + entry.size]
        if sha256_hex(chunk) != entry.sha256:
            raise ManifestError(f"파일 SHA 가 다릅니다: {entry.name}")
        pos += entry.size


def parse_changelog_top(text: str) -> tuple[str, str, list[str]]:
    """변경 기록 맨 위 판 → (판, 게시 날짜, note 줄들). `## <판> — <날짜>` 아래 `- ` 줄이 note."""
    lines = text.splitlines()
    start = next((i for i, ln in enumerate(lines) if CHANGELOG_HEAD_RE.match(ln)), None)
    if start is None:
        raise ManifestError("변경 기록에 `## <판> — <날짜>` 줄이 없습니다")
    match = CHANGELOG_HEAD_RE.match(lines[start])
    assert match is not None
    notes: list[str] = []
    for line in lines[start + 1:]:
        if line.startswith("## "):
            break
        if line.startswith(CHANGELOG_NOTE_PREFIX):
            notes.append(line[len(CHANGELOG_NOTE_PREFIX):].strip())
    _check_notes(notes)
    return match.group(1), match.group(2), notes
