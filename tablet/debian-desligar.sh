#!/data/data/com.termux/files/usr/bin/sh
# Desliga o Debian de verdade (não volta sozinho até o próximo boot ou "Ligar Debian").
H=/data/data/com.termux/files/home
touch "$H/.debian-desligado"
[ -f "$H/.debian.pid" ] && kill "$(cat "$H/.debian.pid")" 2>/dev/null
rm -f "$H/.debian.pid"
# só o binário do proot (linha de comando começa pelo caminho dele); não pega sessões SSH nem shells
P='^/data/data/com.termux/files/usr/bin/proot '
pkill -f "$P" 2>/dev/null
sleep 2
pkill -9 -f "$P" 2>/dev/null
termux-notification-remove debian 2>/dev/null
# o wake-lock continua ativo para o SSH seguir acessível
termux-toast "Debian desligado" 2>/dev/null
echo "Debian desligado."
