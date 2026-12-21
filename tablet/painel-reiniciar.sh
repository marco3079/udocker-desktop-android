#!/data/data/com.termux/files/usr/bin/sh
# Reinicia só o painel (sem derrubar o Debian nem os containers).
# Quem sobe de novo é o laço do iniciar-debian.sh: assim o painel nunca fica fora do supervisor.
pkill -f "^python3 painel.py"
