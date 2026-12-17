#!/bin/sh
# Installs meu-cloud on any Linux with systemd (for non-.deb systems):
#
#   tar -xzf meu-cloud-<version>-linux-<arch>.tar.gz
#   cd meu-cloud && sudo ./install.sh
#
# To uninstall: sudo /opt/meu-cloud/uninstall.sh (your files are kept).
set -eu
if [ "$(id -u)" -ne 0 ]; then
  echo "Corre com sudo: sudo ./install.sh"
  exit 1
fi
HERE=$(cd "$(dirname "$0")" && pwd)

if [ -f /lib/systemd/system/meu-cloud.service ] && command -v systemctl >/dev/null 2>&1; then
  systemctl stop meu-cloud.service 2>/dev/null || true
fi
rm -rf /opt/meu-cloud.new
cp -a "$HERE" /opt/meu-cloud.new
rm -rf /opt/meu-cloud
mv /opt/meu-cloud.new /opt/meu-cloud
install -m 644 /opt/meu-cloud/packaging/meu-cloud.service /lib/systemd/system/meu-cloud.service
sh /opt/meu-cloud/packaging/after-install.sh
