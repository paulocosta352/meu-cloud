#!/bin/sh
# Before uninstall: stops the service. Files, settings (/etc/meu-cloud) and
# storage are NEVER deleted.
if command -v systemctl >/dev/null 2>&1 && [ -d /run/systemd/system ]; then
  systemctl stop meu-cloud.service 2>/dev/null || true
  # In the .deb, $1 = "upgrade" on upgrade: the service is restarted right after.
  if [ "$1" != "upgrade" ]; then
    systemctl disable meu-cloud.service 2>/dev/null || true
  fi
fi
exit 0
