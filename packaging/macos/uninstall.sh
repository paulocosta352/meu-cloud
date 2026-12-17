#!/bin/sh
# Uninstalls meu-cloud on macOS. Does NOT delete your files, settings
# (/Library/Application Support/MeuCloud) or storage.
#
#   sudo /usr/local/meu-cloud/uninstall.sh
set -eu
if [ "$(id -u)" -ne 0 ]; then
  echo "Corre com sudo: sudo /usr/local/meu-cloud/uninstall.sh"
  exit 1
fi
launchctl bootout system/pt.meucloud.server 2>/dev/null || true
rm -f /Library/LaunchDaemons/pt.meucloud.server.plist
rm -rf /usr/local/meu-cloud
pkgutil --forget pt.meucloud.server >/dev/null 2>&1 || true
echo "meu-cloud desinstalado. As definições ficaram em /Library/Application Support/MeuCloud."
