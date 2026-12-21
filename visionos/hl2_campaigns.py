"""Stage only the three local HL2Quest campaign overlays for the HL2 app."""
import hashlib
import json
from pathlib import Path
import shutil
import tarfile
import tempfile
import zipfile


def stage(here):
    here = Path(here)
    assets = here.parent / "hl2/assets/hl2quest_pcvr_payload"
    target = here / "build/HL2Campaigns"
    target.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(dir=target.parent) as tmp:
        work = Path(tmp)
        if not assets.is_dir():
            with zipfile.ZipFile(here.parent / "hl2.apk") as apk:
                for entry in apk.namelist():
                    if entry.startswith("assets/hl2quest_pcvr_payload/"):
                        apk.extract(entry, work)
            assets = work / "assets/hl2quest_pcvr_payload"
        profiles = json.loads((assets / "metadata.json").read_text())["profiles"]
        output = work / "HL2Campaigns"
        for game in ("hl2", "episodic", "ep2"):
            profile = profiles[game]
            archive = assets / (game + ".tar.xz")
            version = profile["archiveSha256"]
            folder = target / game
            if (folder / "version").is_file() and (folder / "version").read_text() == version:
                if (folder / "scenes/scenes.image").is_file() and (folder / "maps").is_dir():
                    continue
            if hashlib.sha256(archive.read_bytes()).hexdigest() != version:
                raise ValueError(f"HL2Quest archive checksum failed: {game}")
            prefix = game + "/custom/hl2quest_pcvr_campaign/"
            dest = output / game
            count = 0
            with tarfile.open(archive, "r|xz") as tar:
                for member in tar:
                    if not member.isfile() or not member.name.startswith(prefix):
                        continue
                    path = Path(member.name[len(prefix):])
                    if path.is_absolute() or ".." in path.parts:
                        raise ValueError(member.name)
                    file = dest / path
                    file.parent.mkdir(parents=True, exist_ok=True)
                    with tar.extractfile(member) as src, file.open("wb") as dst:
                        shutil.copyfileobj(src, dst)
                    count += 1
            if not (dest / "scenes/scenes.image").is_file() or not list((dest / "maps").glob("*.bsp")):
                raise ValueError(f"Incomplete HL2Quest campaign: {game}")
            (dest / "version").write_text(version)
            target.mkdir(exist_ok=True)
            if folder.exists():
                folder.rename(work / game)
            dest.rename(folder)
            print(f"HL2Quest {game}: staged {count} campaign files")
