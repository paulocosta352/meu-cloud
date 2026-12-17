#!/bin/sh
# Uninstalls meu-cloud installed via install.sh. Does NOT delete your files,
# settings (/etc/meu-cloud) or storage.
set -eu
if [ "$(id -u)" -ne 0 ]; then
  echo "Corre com sudo: sudo /opt/meu-cloud/uninstall.sh"
  exit 1
fi
sh /opt/meu-cloud/packaging/before-remove.sh
rm -f /lib/systemd/system/meu-cloud.service
systemctl daemon-reload 2>/dev/null || true
rm -rf /opt/meu-cloud
echo "meu-cloud desinstalado. As definições ficaram em /etc/meu-cloud e os ficheiros no armazenamento."
