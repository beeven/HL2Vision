#!/bin/bash
# Run after committing the intended installer version on main.
set -euo pipefail
cd "$(dirname "$0")/../.."
repo=beeven/Klepton
remote=fork
version=$(plutil -extract CFBundleShortVersionString raw installer/App/Info.plist)
tag="installer-v$version"
commit=$(git rev-parse HEAD)
[[ "$(git branch --show-current)" == main && -z "$(git status --porcelain)" ]] || {
  echo "Commit changes on main before releasing." >&2; exit 1;
}
case "$(git remote get-url --push "$remote")" in
  "git@github.com:$repo.git"|"https://github.com/$repo.git"|"https://github.com/$repo") ;;
  *) echo "Expected $remote to point to $repo" >&2; exit 1 ;;
esac
gh repo view "$repo" --json nameWithOwner >/dev/null
remote_tag=$(git ls-remote --tags "$remote" "refs/tags/$tag")
if [[ -n "$remote_tag" ]]; then
  echo "$tag already exists. Bump CFBundleShortVersionString." >&2; exit 1
fi
[[ "$(uname -m)" == arm64 ]] || { echo "Build on an Apple silicon Mac." >&2; exit 1; }
HL2_SKIP_BUILD=0 HL2_RELEASE=1 bash installer/scripts/package.sh
bash installer/scripts/check-payload.sh
app="installer/build/Half-Life 2 Vision Installer.app"
codesign -dv --verbose=4 "$app" 2>&1 | grep '^Authority=Developer ID Application:'
[[ "$commit" == "$(git rev-parse HEAD)" && -z "$(git status --porcelain)" ]] || {
  echo "Checkout changed during packaging. Aborting." >&2; exit 1;
}
cd installer/build
shasum -a 256 -c HL2VisionInstaller.dmg.sha256
notes="Developer ID signed. This preview has not been notarized by Apple. macOS may block first launch."
if [[ -n "${HL2_NOTARY_PROFILE:-}" ]]; then
  xcrun stapler validate "Half-Life 2 Vision Installer.app"
  notes="Developer ID signed. The installer app is notarized by Apple."
fi
cat > release-notes.md <<EOF
在 Apple Vision Pro 上玩 Half-Life 2、Episode One 和 Episode Two。基于 Klepton 和 HL2Quest。

下载 **HL2VisionInstaller.dmg**，把安装器拖入「应用程序」。安装器会检查环境并在本机构建、签名和安装 visionOS 应用。游戏数据需另行准备。

**Apple silicon Mac · Xcode 26+ · visionOS SDK · Apple Vision Pro**

$notes

[安装说明与截图 / Setup guide and screenshots](https://github.com/$repo/blob/$tag/README.md)

SHA-256 · $(cut -d ' ' -f 1 HL2VisionInstaller.dmg.sha256)
EOF
git push "$remote" "$commit:refs/heads/main"
gh release create "$tag" --repo "$repo" --target "$commit" --prerelease \
  --title "Half-Life 2 Vision Installer $version · Preview" --notes-file release-notes.md \
  HL2VisionInstaller.dmg HL2VisionInstaller.dmg.sha256
gh release view "$tag" --repo "$repo" --json url,assets,isPrerelease
