#!/bin/sh
# Antes de desinstalar: pára o serviço. Os ficheiros, as definições (/etc/meu-cloud) e o
# armazenamento NUNCA são apagados.
if command -v systemctl >/dev/null 2>&1 && [ -d /run/systemd/system ]; then
  systemctl stop meu-cloud.service 2>/dev/null || true
  # No .deb, $1 = "upgrade" ao atualizar: aí o serviço volta a ligar-se a seguir.
  if [ "$1" != "upgrade" ]; then
    systemctl disable meu-cloud.service 2>/dev/null || true
  fi
fi
exit 0
