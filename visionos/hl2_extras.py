"""Stage the HL2Quest APK's extra VR resources as one srceng overlay.

Steam ships the stock game. HL2Quest's APK adds the VR layer on top:

  * hl2quest_steam_overlay.zip  models, materials, menu assets (about 500 MB)
  * ui_fonts / new_game_ui / vr_body / weapon_selector bundles
  * anniversary (or legacy) shader compatibility bundles
  * modern weapons (versioned bundle under hl2quest_modern_weapons/)
  * Episode One VR materials and the water shaders in platform/shaders
  * the HL2Quest-APK's own Steam-readable extras

On Android the launcher merges all of that into the game tree on first play.
The visionOS app has no launcher, so stage the merged srceng-relative tree
here; the app provisions it into the container on scan.
"""
import hashlib
import lzma
import shutil
import tarfile
import tempfile
import zipfile
from pathlib import Path

ASSETS = "assets/"
BLOB_DIR = "assets/hl2quest_asset_blobs/"
OVERLAY = "assets/hl2quest_steam_overlay.zip"
GAME_BUNDLES = ("ui_fonts", "new_game_ui", "vr_body", "weapon_selector")
COMPAT_BUNDLES = ("anniversary_demo1", "legacy_sprite")
EPISODE_ONE = "hl2quest_episode_one"
EPISODE_ONE_DIR = "episodic/custom/hl2q3vr_ep1"
WATER = "hl2quest_runtime"
MODERN = "hl2quest_modern_weapons"
SKIPPED_OVERLAY = ("portal", "portal2", "questvr", "lostcoast")


def _chunks(stream):
    while True:
        block = stream.read(1 << 20)
        if not block:
            return
        yield block


def _xz_chunks(raw):
    with lzma.LZMAFile(raw) as stream:
        yield from _chunks(stream)


def _write(path, chunks, size, digest):
    path.parent.mkdir(parents=True, exist_ok=True)
    actual = hashlib.sha256()
    count = 0
    with path.open("wb") as out:
        for block in chunks:
            count += len(block)
            if count > size:
                raise ValueError(f"Oversized HL2Quest resource: {path}")
            actual.update(block)
            out.write(block)
    if count != size or actual.hexdigest() != digest:
        raise ValueError(f"HL2Quest resource checksum failed: {path}")


def _blob(apk, digest):
    return _xz_chunks(apk.open(BLOB_DIR + digest + ".xz"))


def _bundle(apk, names, group, tree, dest):
    manifest = ASSETS + "hl2quest_" + group + "/manifest.tsv"
    for line in apk.read(manifest).decode("utf-8").splitlines():
        if not line or line.startswith("#"):
            continue
        path, size, digest = line.split("\t")
        if path.startswith("/") or ".." in path.split("/"):
            raise ValueError("Unsafe HL2Quest bundle path: " + path)
        out = tree / dest / path
        member = ASSETS + "hl2quest_" + group + "/files/" + path
        if member in names:
            _write(out, _chunks(apk.open(member)), int(size), digest)
        else:
            _write(out, _blob(apk, digest), int(size), digest)


def _modern_weapons(apk, tree):
    manifest = apk.read(ASSETS + MODERN + "/manifest.tsv")
    expected = {}
    for line in manifest.decode("utf-8").splitlines():
        if not line or line.startswith("#"):
            continue
        path, size, digest = line.split("\t")
        expected[path] = (int(size), digest)
    ident = hashlib.sha256(manifest).hexdigest()
    dest = tree / MODERN / ident / "files"
    with tempfile.TemporaryDirectory() as tmp:
        archive = Path(tmp) / "payload.tar.xz"
        with apk.open(ASSETS + MODERN + "/payload.tar.xz") as src, archive.open("wb") as out:
            shutil.copyfileobj(src, out)
        seen = 0
        with tarfile.open(archive, "r|xz") as tar:
            for member in tar:
                if not member.isfile():
                    continue
                if member.name not in expected:
                    raise ValueError("Unexpected modern weapon file: " + member.name)
                size, digest = expected[member.name]
                _write(dest / member.name, _chunks(tar.extractfile(member)), size, digest)
                seen += 1
    if seen != len(expected):
        raise ValueError("HL2Quest modern weapons are incomplete")
    return ident


def _episode_one(apk, names, tree):
    blobs = {}
    for line in apk.read(BLOB_DIR + "manifest.tsv").decode("utf-8").splitlines():
        if not line or line.startswith("#"):
            continue
        path, size, digest = line.split("\t")
        prefix = ASSETS + EPISODE_ONE + "/"
        if path.startswith(prefix):
            blobs[path[len(prefix):]] = (int(size), digest)
    direct = {}
    prefix = ASSETS + EPISODE_ONE + "/"
    for info in apk.infolist():
        if info.filename.startswith(prefix) and not info.is_dir():
            direct[info.filename[len(prefix):]] = info
    for path in sorted(set(blobs) | set(direct)):
        if path.startswith("shaders/"):
            dest = tree / "platform" / path
        else:
            dest = tree / EPISODE_ONE_DIR / path
        if path in direct:
            info = direct[path]
            digest = hashlib.sha256(apk.read(info.filename)).hexdigest()
            _write(dest, _chunks(apk.open(info.filename)), info.file_size, digest)
        else:
            size, digest = blobs[path]
            _write(dest, _blob(apk, digest), size, digest)


def _water(apk, names, tree):
    prefix = ASSETS + WATER + "/shaders/fxc/"
    for name in sorted(names):
        if not name.startswith(prefix) or name.endswith("/"):
            continue
        info = apk.getinfo(name)
        digest = hashlib.sha256(apk.read(name)).hexdigest()
        _write(tree / "platform/shaders/fxc" / name[len(prefix):],
               _chunks(apk.open(name)), info.file_size, digest)


def _overlay(apk, names, tree, work):
    archive = work / "steam_overlay.zip"
    with apk.open(OVERLAY) as src, archive.open("wb") as out:
        shutil.copyfileobj(src, out)
    try:
        with zipfile.ZipFile(archive) as ov:
            for line in ov.read("manifest.tsv").decode("utf-8").splitlines():
                if not line:
                    continue
                target, size, digest, origin = line.split("\t")
                if target.startswith("/") or ".." in target.split("/"):
                    raise ValueError("Unsafe overlay target: " + target)
                if target.split("/")[0] in SKIPPED_OVERLAY:
                    continue
                size = int(size)
                if origin.startswith("xz/"):
                    chunks = _xz_chunks(ov.open(origin))
                elif origin.startswith("asset/"):
                    member = ASSETS + origin[6:]
                    if member in names:
                        chunks = _chunks(apk.open(member))
                    else:
                        chunks = _blob(apk, digest)
                elif origin.startswith("blob/"):
                    chunks = _blob(apk, origin[5:])
                else:
                    raise ValueError("Unknown overlay origin: " + origin)
                _write(tree / target, chunks, size, digest)
    finally:
        archive.unlink(missing_ok=True)


def stage(here):
    """Build visionos/build/HL2Extras unless the APK and script are unchanged."""
    here = Path(here)
    apk_path = here.parent / "hl2.apk"
    target = here / "build/HL2Extras"
    script = Path(__file__).resolve().read_bytes()
    stamp = "-".join((f"{apk_path.stat().st_size:x}", str(apk_path.stat().st_mtime_ns),
                      hashlib.sha256(script).hexdigest()[:16]))
    if (target / "version").is_file() and (target / "version").read_text().strip() == stamp:
        return
    target.parent.mkdir(parents=True, exist_ok=True)
    work = Path(tempfile.mkdtemp(dir=target.parent, prefix=".hl2extras-"))
    try:
        tree = work / "tree"
        tree.mkdir()
        with zipfile.ZipFile(apk_path) as apk:
            names = set(apk.namelist())
            for group in GAME_BUNDLES:
                _bundle(apk, names, group, tree, "hl2")
            for group in COMPAT_BUNDLES:
                _bundle(apk, names, group, tree, "hl2quest_" + group)
            ident = _modern_weapons(apk, tree)
            _episode_one(apk, names, tree)
            _water(apk, names, tree)
            _overlay(apk, names, tree, work)
        mounts = "\n".join((
            "|gameinfo_path|../hl2quest_anniversary_demo1",
            f"|gameinfo_path|../{MODERN}/{ident}/files",
        )) + "\n"
        (work / "mounts.txt").write_text(mounts)
        (work / "version").write_text(stamp + "\n")
        files = sum(len(files) for _, _, files in __import__("os").walk(tree))
        size = sum(p.stat().st_size for p in tree.rglob("*") if p.is_file())
        if target.exists():
            shutil.rmtree(target)
        work.rename(target)
    except BaseException:
        shutil.rmtree(work, ignore_errors=True)
        raise
    print(f"HL2Quest extras: staged {files} files, {size / 1e6:.0f} MB")
