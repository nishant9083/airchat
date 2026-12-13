#!/usr/bin/env bash
# Packages the Linux release build as an AppImage and a tarball.
#
#   flutter build linux --release
#   linux/packaging/build-appimage.sh <version>
#
# Needs appimagetool on PATH (CI downloads it). Output: dist/.
# See docs/platforms/linux.md.
set -euo pipefail

version="${1:?usage: build-appimage.sh <version>}"
root="$(cd "$(dirname "$0")/../.." && pwd)"
bundle="$root/build/linux/x64/release/bundle"
dist="$root/dist"
appdir="$root/build/AirChat.AppDir"

[[ -x "$bundle/airchat" ]] || { echo "no release build at $bundle" >&2; exit 1; }
rm -rf "$appdir"
mkdir -p "$dist" "$appdir/usr/bin" \
  "$appdir/usr/share/applications" \
  "$appdir/usr/share/icons/hicolor/256x256/apps"

# Tarball: the bundle as Flutter builds it (run ./airchat).
tar -C "$bundle/.." -czf "$dist/AirChat-$version-linux-x64.tar.gz" \
  --transform "s,^bundle,AirChat-$version," bundle

# AppDir: the bundle (binary next to lib/ and data/, as Flutter expects).
cp -a "$bundle/." "$appdir/usr/bin/"
cp "$root/linux/packaging/com.airchat.app.desktop" \
  "$appdir/usr/share/applications/"
cp "$root/linux/packaging/com.airchat.app.desktop" "$appdir/"
icon="$appdir/usr/share/icons/hicolor/256x256/apps/com.airchat.app.png"
if command -v convert >/dev/null; then
  convert "$root/assets/icon/icon.png" -resize 256x256 "$icon"
else
  cp "$root/assets/icon/icon.png" "$icon"
fi
cp "$icon" "$appdir/com.airchat.app.png"
cat > "$appdir/AppRun" <<'RUN'
#!/bin/sh
here="$(dirname "$(readlink -f "$0")")"
exec "$here/usr/bin/airchat" "$@"
RUN
chmod +x "$appdir/AppRun"

ARCH=x86_64 appimagetool --no-appstream "$appdir" \
  "$dist/AirChat-$version-x86_64.AppImage"
echo "Built: $(ls "$dist")"
