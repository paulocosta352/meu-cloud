#!/bin/sh
# Faz o pacote .deb (Ubuntu, Debian, Raspberry Pi OS, ...) a partir do pacote montado.
#
#   packaging/linux/build-deb.sh <pasta-do-pacote> <versão> <amd64|arm64> <saída.deb>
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
Description: meu-cloud, a tua cloud pessoal
 Servidor de ficheiros pessoal (fotos, partilhas, cofre, backup para fora)
 com a app web incluída. Configura-se todo pelo browser.
EOF

dpkg-deb --build --root-owner-group "$STAGE" "$OUT"
echo "Pronto: $OUT"
