#!/bin/bash
# Roda DENTRO do Debian a cada vez que ele liga.
# 1) Painel udocker (http://127.0.0.1:8090) — ele sobe os containers marcados "iniciar com o tablet".
# 2) Scripts extras em /root/autostart.d/*.sh (opcional).
export HOME=/root
cd /root/painel && nohup python3 painel.py >> /root/painel.log 2>&1 &
for s in /root/autostart.d/*.sh; do
  [ -f "$s" ] || continue
  echo "autostart: $s"
  bash "$s" &
done
# mantém o Debian vivo
exec sleep infinity
