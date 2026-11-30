#!/bin/sh
# Depois de instalar (pacote .deb ou install.sh): liga o serviço e mostra o código do assistente.
set -e
mkdir -p /etc/meu-cloud
chmod 700 /etc/meu-cloud
# Primeira instalação = o servidor ainda nunca arrancou (não há settings.json).
FIRST=0
[ -f /etc/meu-cloud/settings.json ] || FIRST=1
if command -v systemctl >/dev/null 2>&1 && [ -d /run/systemd/system ]; then
  systemctl daemon-reload
  systemctl enable meu-cloud.service >/dev/null 2>&1 || true
  systemctl restart meu-cloud.service
else
  echo "Sem systemd: arranca à mão com /opt/meu-cloud/bin/meu-cloud (com CONFIG_DIR=/etc/meu-cloud)."
  exit 0
fi

# Primeira instalação: espera pelo código do assistente. Num PC lento o 1.º arranque pode
# demorar mais de 30 s, por isso até 2 minutos; numa atualização não há código para esperar.
WAIT=5
[ "$FIRST" = 1 ] && WAIT=120
i=0
while [ ! -f /etc/meu-cloud/setup-code.txt ] && [ $i -lt $WAIT ]; do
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
elif systemctl is-active --quiet meu-cloud.service; then
  echo "  meu-cloud atualizado e a correr (http://<este-computador>:3000)."
else
  echo ""
  echo "  ATENÇÃO: o meu-cloud foi instalado mas não está a arrancar."
  echo "  Para ver o erro: sudo journalctl -u meu-cloud -n 50 --no-pager"
  echo ""
fi
