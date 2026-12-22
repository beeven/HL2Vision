SteamLauncherKit and CSteamSupport are vendored from the MIT-licensed
https://github.com/glovebox-vr/glovebox/tree/521e6a68d496768624c4fff17ba3be7d738fc7ef/launcher
(library targets only). LZMA SDK is public domain. Zstd license is in
Sources/CSteamSupport/zstd/LICENSE. Local additions include SteamCell and
the bundled region list. No Steam credentials are bundled.

Run python3 update_cells.py to retrieve the last SteamTracking snapshot
before ClientExtracted/steam/cached/CellMap.vdf was removed. Pass a newer
local VDF path as the first argument to replace it. The list is a geographic
preference, not a live CDN inventory. Automatic uses the logon cell.

## HL2Quest resources

The HL2 launcher downloads the regular 1.03.5 APK from the upstream GitHub
release or accepts that same file through Import APK. It verifies the entire
APK and extracts only indexed data files into Application Support. An external
game directory remains user-managed. The system download session is independent
of Steam. A completed APK stays on disk until foreground extraction. Interrupted
extraction restarts from that APK.

QuestIndex.deflate is a raw DEFLATE-compressed JSON allowlist of byte ranges,
output paths and SHA-256 digests. Normal builds use the checked-in index.
For a new engine release, update the pinned URL, size, session identifier,
digest and labels, put the matching hl2.apk at the repository root, and run
`python3 visionos/hl2_index.py` with Python 3.11 or later. Use matching unpacked
assets if hl2/assets exists. Review the index tests and run the full local
extraction and provision check from the repository root with
`KL_QUEST_APK="$PWD/hl2.apk" swift test --package-path visionos/SteamSupport --filter QuestTests`.
