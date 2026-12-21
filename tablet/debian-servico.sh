#!/data/data/com.termux/files/usr/bin/bash
# Mantém o Debian rodando: se cair, sobe de novo, até alguém clicar em Desligar.
H=/data/data/com.termux/files/home
while [ ! -f "$H/.debian-desligado" ]; do
  echo "$(date '+%F %T') iniciando Debian"
  proot-distro login debian -- bash /root/iniciar.sh
  [ -f "$H/.debian-desligado" ] && break
  echo "$(date '+%F %T') Debian saiu; reiniciando em 5 s"
  sleep 5
done
echo "$(date '+%F %T') desligado"
