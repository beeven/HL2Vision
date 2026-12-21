SteamLauncherKit and CSteamSupport are vendored from the MIT-licensed
https://github.com/glovebox-vr/glovebox/tree/521e6a68d496768624c4fff17ba3be7d738fc7ef/launcher
(library targets only). LZMA SDK is public domain. Zstd license is in
Sources/CSteamSupport/zstd/LICENSE. Local additions include SteamCell and
the bundled region list. No Steam credentials are bundled.

Run python3 update_cells.py to retrieve the last SteamTracking snapshot
before ClientExtracted/steam/cached/CellMap.vdf was removed. Pass a newer
local VDF path as the first argument to replace it. The list is a geographic
preference, not a live CDN inventory. Automatic uses the logon cell.
