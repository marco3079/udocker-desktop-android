#!/data/data/com.termux/files/usr/bin/sh
# Reinicia só o painel (sem derrubar o Debian nem os containers).
pkill -f "python3 painel.py"
sleep 1
nohup proot-distro login debian -- sh -c "cd /root/painel && exec python3 painel.py >> /root/painel.log 2>&1" >/dev/null 2>&1 </dev/null &
