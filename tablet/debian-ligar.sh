#!/data/data/com.termux/files/usr/bin/sh
# Liga o Debian em segundo plano (chamado no boot e pelo atalho "Ligar Debian").
H=/data/data/com.termux/files/home
rm -f "$H/.debian-desligado"
if [ -f "$H/.debian.pid" ] && kill -0 "$(cat "$H/.debian.pid")" 2>/dev/null; then
  echo "Debian já está ligado."; exit 0
fi
termux-wake-lock
nohup "$H/bin/debian-servico.sh" >> "$H/debian.log" 2>&1 &
echo $! > "$H/.debian.pid"

# Notificação fixa com botão Desligar (precisa do app Termux:API)
termux-notification --id debian --ongoing --priority low \
  --title "Debian ligado" --content "Toque para abrir o painel dos containers" \
  --action "termux-open-url http://127.0.0.1:8090" \
  --button1 "Desligar" --button1-action "$H/bin/debian-desligar.sh" 2>/dev/null || true
echo "Debian ligado."
