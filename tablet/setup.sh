#!/data/data/com.termux/files/usr/bin/bash
# Instala Debian (proot-distro) + udocker + painel no Termux e configura início automático.
# Rodar DENTRO do Termux:  bash /sdcard/Download/termux-debian/setup.sh
# Pode rodar de novo quantas vezes quiser (só refaz o que falta).
BASE="$(cd "$(dirname "$0")" && pwd)"
H=/data/data/com.termux/files/home
LOG="$BASE/setup.log"
exec > >(tee "$LOG") 2>&1
set -e

echo ">> Pacotes do Termux"
if ! command -v proot-distro >/dev/null || ! command -v termux-notification >/dev/null; then
  yes | pkg update -y || true
  yes | pkg upgrade -y -o Dpkg::Options::=--force-confnew || true
  pkg install -y proot-distro termux-api
fi

echo ">> Debian"
proot-distro login debian -- true 2>/dev/null || proot-distro install debian

deb() { proot-distro login debian -- "$@"; }

echo ">> udocker dentro do Debian"
deb bash -c '
set -e
export DEBIAN_FRONTEND=noninteractive
command -v python3 >/dev/null && command -v pip3 >/dev/null || { apt-get update; apt-get install -y python3 python3-pip curl ca-certificates tar; }
command -v udocker >/dev/null || pip3 install --break-system-packages --root-user-action=ignore -U udocker
udocker --allow-root install
grep -q "allow-root" /root/.bashrc 2>/dev/null || echo "alias udocker=\"udocker --allow-root\"" >> /root/.bashrc
mkdir -p /root/autostart.d /root/painel
'

# copia um arquivo do pendrive-virtual (/sdcard) para dentro do Debian, sem \r
para_debian() { tr -d '\r' < "$BASE/$1" | deb sh -c "cat > '$2' && chmod 755 '$2'"; }

echo ">> Scripts do Termux"
mkdir -p "$H/bin" "$H/.termux/boot" "$H/.shortcuts"
for f in debian-servico.sh debian-ligar.sh debian-desligar.sh painel-reiniciar.sh; do
  tr -d '\r' < "$BASE/$f" > "$H/bin/$f"; chmod 755 "$H/bin/$f"
done

echo ">> Scripts e painel dentro do Debian"
para_debian iniciar-debian.sh /root/iniciar.sh
for f in painel.py index.html manifest.json sw.js; do para_debian "painel/$f" "/root/painel/$f"; done
for f in "$BASE"/painel/*.png; do deb sh -c "cat > /root/painel/$(basename "$f")" < "$f"; done

# Boot automático (Termux:Boot)
cat > "$H/.termux/boot/01-debian.sh" <<'EOF'
#!/data/data/com.termux/files/usr/bin/sh
sleep 10
~/bin/debian-ligar.sh
EOF
chmod 755 "$H/.termux/boot/01-debian.sh"

# Atalhos na tela inicial (Termux:Widget)
printf '#!/data/data/com.termux/files/usr/bin/sh\n~/bin/debian-ligar.sh\n'    > "$H/.shortcuts/Ligar Debian"
printf '#!/data/data/com.termux/files/usr/bin/sh\n~/bin/debian-desligar.sh\n' > "$H/.shortcuts/Desligar Debian"
printf '#!/data/data/com.termux/files/usr/bin/sh\ntermux-open-url http://127.0.0.1:8090\n' > "$H/.shortcuts/Painel Docker"
chmod 755 "$H/.shortcuts/"*

# Permite que o app Android "udocker" ligue/desligue o Debian (RUN_COMMAND do Termux).
# Só apps com a permissão com.termux.permission.RUN_COMMAND, concedida pelo usuário, conseguem usar.
mkdir -p "$H/.termux"
grep -q '^allow-external-apps' "$H/.termux/termux.properties" 2>/dev/null || echo 'allow-external-apps = true' >> "$H/.termux/termux.properties"
termux-reload-settings 2>/dev/null || true

grep -q debian-desligar "$H/.bashrc" 2>/dev/null || cat >> "$H/.bashrc" <<'EOF'
alias ligar='~/bin/debian-ligar.sh'
alias desligar='~/bin/debian-desligar.sh'
alias debian='proot-distro login debian'
alias painel='termux-open-url http://127.0.0.1:8090'
EOF

echo ">> Ligando"
"$H/bin/debian-desligar.sh" >/dev/null 2>&1 || true
"$H/bin/debian-ligar.sh"
echo ">> PRONTO. Debian + udocker + painel instalados e rodando."
echo FIM-OK
