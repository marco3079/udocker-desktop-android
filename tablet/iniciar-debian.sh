#!/bin/bash
# Roda DENTRO do Debian a cada vez que ele liga.
# 1) Painel udocker (http://127.0.0.1:8090) — ele sobe os containers marcados "iniciar com o tablet".
#    Fica num laço: se o painel cair, volta em 3 s (e religa os containers que tiverem caído junto).
# 2) Scripts extras em /root/autostart.d/*.sh (opcional).
export HOME=/root
(
  cd /root/painel || exit 1
  while true; do
    python3 painel.py >> /root/painel.log 2>&1
    echo "$(date '+%F %T') painel saiu (código $?); religando em 3 s" >> /root/painel.log
    sleep 3
  done
) &
for s in /root/autostart.d/*.sh; do
  [ -f "$s" ] || continue
  echo "autostart: $s"
  bash "$s" &
done
# mantém o Debian vivo
exec sleep infinity
