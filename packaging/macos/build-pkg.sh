#!/bin/sh
# Faz o instalador .pkg do macOS a partir do pacote montado.
#
#   packaging/macos/build-pkg.sh <pasta-do-pacote> <versão> <saída.pkg>
#
# Sem assinatura da Apple, o macOS avisa ao abrir (clicar com o botão direito → Abrir).
# Para assinar e notarizar é preciso uma conta Apple Developer (ver docs/install.md).
set -eu
BUNDLE=$1
VERSION=$2
OUT=$3
HERE=$(cd "$(dirname "$0")" && pwd)

ROOT=$(mktemp -d)
trap 'rm -rf "$ROOT"' EXIT
mkdir -p "$ROOT/usr/local" "$ROOT/Library/LaunchDaemons"
cp -a "$BUNDLE" "$ROOT/usr/local/meu-cloud"
cp "$HERE/uninstall.sh" "$ROOT/usr/local/meu-cloud/uninstall.sh"
chmod 755 "$ROOT/usr/local/meu-cloud/uninstall.sh"
cp "$HERE/pt.meucloud.server.plist" "$ROOT/Library/LaunchDaemons/pt.meucloud.server.plist"
chmod 755 "$HERE/scripts/preinstall" "$HERE/scripts/postinstall"

pkgbuild \
  --root "$ROOT" \
  --scripts "$HERE/scripts" \
  --identifier pt.meucloud.server \
  --version "$VERSION" \
  --install-location / \
  "$OUT"
echo "Pronto: $OUT"
