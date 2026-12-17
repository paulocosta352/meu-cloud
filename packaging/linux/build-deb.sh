#!/bin/sh
# Builds the .deb package (Ubuntu, Debian, Raspberry Pi OS, ...) from the assembled bundle.
#
#   packaging/linux/build-deb.sh <bundle-dir> <version> <amd64|arm64> <output.deb>
set -eu
BUNDLE=$1
VERSION=$2
ARCH=$3
OUT=$4
HERE=$(cd "$(dirname "$0")" && pwd)

STAGE=$(mktemp -d)
trap 'rm -rf "$STAGE"' EXIT
mkdir -p "$STAGE/opt" "$STAGE/lib/systemd/system" "$STAGE/DEBIAN"
cp -a "$BUNDLE" "$STAGE/opt/meu-cloud"
cp "$HERE/meu-cloud.service" "$STAGE/lib/systemd/system/meu-cloud.service"
cp "$HERE/after-install.sh" "$STAGE/DEBIAN/postinst"
cp "$HERE/before-remove.sh" "$STAGE/DEBIAN/prerm"
chmod 755 "$STAGE/DEBIAN/postinst" "$STAGE/DEBIAN/prerm"

SIZE=$(du -sk "$STAGE/opt" | cut -f1)
cat > "$STAGE/DEBIAN/control" <<EOF
Package: meu-cloud
Version: $VERSION
Architecture: $ARCH
Maintainer: meu-cloud
Installed-Size: $SIZE
Section: net
Priority: optional
Recommends: zfsutils-linux, smartmontools
Description: meu-cloud, your personal cloud
 Personal file server (photos, sharing, vault, off-site backup) with the
 web app included. Everything is set up from the browser.
EOF

dpkg-deb --build --root-owner-group "$STAGE" "$OUT"
echo "Pronto: $OUT"
