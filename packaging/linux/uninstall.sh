#!/bin/sh
# Desinstala o meu-cloud instalado com install.sh. NÃO apaga os teus ficheiros, nem as
# definições (/etc/meu-cloud), nem o armazenamento.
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
