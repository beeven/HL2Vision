#!/usr/bin/env python3
"""Extract SourceVR's Java-staged VR/overlay trees from the APK's blob store.

What the Android app does on first launch in ProfileAssetStage (Java) is:
  * for every row "<sha256>  <relpath>" of assets/sourcevr/v1/vr/<layer>.manifest,
    copy assets/sourcevr/v1/blobs/sha256/<sha> to <dataRoot>/vr/<layer>/<relpath>
  * likewise overlay/<game>.manifest -> <dataRoot>/overlay/<game>/<relpath>
with <dataRoot> = getExternalFilesDir(null)/sourcevr_runtime_data/v1, i.e.
<files>/sourcevr_runtime_data/v1 on Klepton.  Klepton has no ART, so that
copy is done here, once, host-side; the runtime only points VR_CONTENT_PATH /
EXTRAS_VPK_PATH at the result (runtime/guest/kl_native.c).

usage: sourcevr_stage.py <decoded-apk-dir> <out-data-root> [layers...]
  default layers: hl2bodyhla hl2bodyvr hl2vr  and overlay hl2
"""
import os, sys, shutil

def stage_manifest(src_root, blob_root, dst_root, manifest_rel):
    man = os.path.join(src_root, 'assets/sourcevr/v1', manifest_rel)
    n = miss = 0
    with open(man) as f:
        for line in f:
            line = line.rstrip('\n')
            if not line.strip(): continue
            sha, rel = line.split(None, 1)
            rel = rel.strip()
            src = os.path.join(blob_root, sha)
            dst = os.path.join(dst_root, rel)
            if not os.path.isfile(src):
                miss += 1; continue
            os.makedirs(os.path.dirname(dst), exist_ok=True)
            if not (os.path.exists(dst) and os.path.getsize(dst) == os.path.getsize(src)):
                shutil.copyfile(src, dst)
            n += 1
    print(f"{manifest_rel}: {n} files ({miss} missing blobs)")

def main():
    if len(sys.argv) < 3:
        print(__doc__); return 2
    src, out = sys.argv[1], sys.argv[2]
    layers = sys.argv[3:] or ['hl2bodyhla', 'hl2bodyvr', 'hl2vr']
    blob = os.path.join(src, 'assets/sourcevr/v1/blobs/sha256')
    for l in layers:
        stage_manifest(src, blob, os.path.join(out, 'vr', l), f'vr/{l}.manifest')
    stage_manifest(src, blob, os.path.join(out, 'overlay', 'hl2'), 'overlay/hl2.manifest')
    return 0

if __name__ == '__main__':
    sys.exit(main())
