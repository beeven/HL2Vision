"""Regenerate the pinned, data-only APK extraction index when updating HL2Quest.

Run manually with python3 visionos/hl2_index.py. The legacy stagers serve as
the reference layout, not as app resources. ZIP and tar offsets apply only to
the exact APK verified by both this tool and the device.
"""
import hashlib
import io
import json
from pathlib import Path
import struct
import tarfile
import zipfile
import zlib
import hl2_campaigns
import hl2_extras

HERE = Path(__file__).resolve().parent
APK = HERE.parent / "hl2.apk"
EXPECTED = "acb6a847f86cd326c672d1fc119b20341cfafbc15880d7b7460469680110bdf9"
OUTPUT = HERE / "SteamSupport/Sources/SteamLauncherKit/QuestIndex.deflate"


def digest(data):
    return hashlib.sha256(data).hexdigest()


def extent(z, info, base=0):
    z.fp.seek(info.header_offset + 26)
    name, extra = struct.unpack("<HH", z.fp.read(4))
    return base + info.header_offset + 30 + name + extra, info.compress_size


def index(apk):
    sources = {}
    overlay = apk.getinfo(hl2_extras.OVERLAY)
    assert overlay.compress_type == 0
    base, _ = extent(apk, overlay)
    with zipfile.ZipFile(io.BytesIO(apk.read(overlay))) as nested:
        for entry in nested.infolist():
            if entry.filename.startswith("xz/"):
                assert entry.compress_type == 0
                sources[entry.filename[3:]] = (*extent(nested, entry, base), "xz", 0)

    for entry in apk.infolist():
        name = entry.filename
        if not name.startswith("assets/") or entry.is_dir():
            continue
        span = extent(apk, entry)
        if name.startswith(hl2_extras.BLOB_DIR) and name.endswith(".xz"):
            assert entry.compress_type == 0
            sources[Path(name).stem] = (*span, "xz", 0)
        elif name.endswith(".tar.xz"):
            if Path(name).name not in ("hl2.tar.xz", "ep2.tar.xz", "episodic.tar.xz") and name != "assets/hl2quest_modern_weapons/payload.tar.xz":
                continue
            assert entry.compress_type == 0
            with apk.open(entry) as raw, tarfile.open(fileobj=raw, mode="r|xz") as tar:
                for item in tar:
                    if item.isfile():
                        sources[digest(tar.extractfile(item).read())] = (*span, "xz", item.offset_data)
        elif name != overlay.filename and not name.endswith((".so", ".dex")):
            assert entry.compress_type in (0, 8)
            sources[digest(apk.read(entry))] = (*span, "raw" if not entry.compress_type else "zip", 0)
    return sources


def main():
    with APK.open("rb") as f:
        if hashlib.file_digest(f, "sha256").hexdigest() != EXPECTED:
            raise ValueError("Unsupported APK")
    hl2_campaigns.stage(HERE)
    hl2_extras.stage(HERE)
    with zipfile.ZipFile(APK) as apk:
        sources = index(apk)
    groups, metadata = {}, {}
    for folder in ("HL2Campaigns", "HL2Extras"):
        for file in sorted((HERE / "build" / folder).rglob("*")):
            if not file.is_file():
                continue
            path = file.relative_to(HERE / "build").as_posix()
            if path in ("HL2Extras/mounts.txt", "HL2Extras/version") or path in [
                    f"HL2Campaigns/{game}/version" for game in ("hl2", "ep2", "episodic")]:
                metadata[path] = EXPECTED if path == "HL2Extras/version" else file.read_text()
                continue
            sha = digest(file.read_bytes())
            offset, length, codec, start = sources[sha]
            files = groups.setdefault((offset, length, codec), [])
            files.append(dict(path=path, start=start, size=file.stat().st_size, sha=sha))
    blocks = [dict(offset=o, length=n, codec=c, files=sorted(files, key=lambda x: x["start"]))
              for (o, n, c), files in sorted(groups.items())]
    data = json.dumps(dict(sha=EXPECTED, blocks=blocks, metadata=metadata), separators=(",", ":"))
    OUTPUT.write_bytes(zlib.compress(data.encode(), 9)[2:-4])
    print(len(blocks), "blocks,", sum(len(b["files"]) for b in blocks), "files")


if __name__ == "__main__":
    main()
