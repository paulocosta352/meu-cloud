#!/bin/sh
# Depois de instalar (pacote .deb ou install.sh): liga o serviço e mostra o código do assistente.
set -e
mkdir -p /etc/meu-cloud
chmod 700 /etc/meu-cloud
if command -v systemctl >/dev/null 2>&1 && [ -d /run/systemd/system ]; then
  systemctl daemon-reload
  systemctl enable meu-cloud.service >/dev/null 2>&1 || true
  systemctl restart meu-cloud.service
else
  echo "Sem systemd: arranca à mão com /opt/meu-cloud/bin/meu-cloud (com CONFIG_DIR=/etc/meu-cloud)."
  exit 0
fi

# Primeira instalação: espera pelo código do assistente (até 30 s).
i=0
while [ ! -f /etc/meu-cloud/setup-code.txt ] && [ $i -lt 30 ]; do
  sleep 1
  i=$((i + 1))
done
if [ -f /etc/meu-cloud/setup-code.txt ]; then
  CODE=$(head -n 1 /etc/meu-cloud/setup-code.txt)
  echo ""
  echo "  meu-cloud instalado e a correr."
  echo "  Abre http://<este-computador>:3000 e usa o código: $CODE"
  echo "  (para o ver outra vez: sudo cat /etc/meu-cloud/setup-code.txt)"
  echo ""
else
  echo "  meu-cloud atualizado e a correr (http://<este-computador>:3000)."
fi
