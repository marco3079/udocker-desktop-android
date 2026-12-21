#!/data/data/com.termux/files/usr/bin/bash
# SSH permanente no Termux: porta 8022, só chave (sem senha), sobe no boot e se cair volta sozinho.
BASE="$(cd "$(dirname "$0")" && pwd)"
H=/data/data/com.termux/files/home
exec > >(tee "$BASE/ssh-setup.log") 2>&1
set -e
command -v sshd >/dev/null || pkg install -y openssh

mkdir -p "$H/.ssh" "$H/bin" "$H/.termux/boot"
chmod 700 "$H/.ssh"
tr -d '\r' < "$BASE/pc.pub" > "$H/.ssh/pc.pub"
touch "$H/.ssh/authorized_keys"
grep -qF "$(cat "$H/.ssh/pc.pub")" "$H/.ssh/authorized_keys" || cat "$H/.ssh/pc.pub" >> "$H/.ssh/authorized_keys"
chmod 600 "$H/.ssh/authorized_keys"

CFG="$PREFIX/etc/ssh/sshd_config"
sed -i -E '/^#?(PasswordAuthentication|PubkeyAuthentication|KbdInteractiveAuthentication|ClientAliveInterval|ClientAliveCountMax|Port) /d' "$CFG"
cat >> "$CFG" <<'EOF'
Port 8022
PubkeyAuthentication yes
PasswordAuthentication no
KbdInteractiveAuthentication no
ClientAliveInterval 30
ClientAliveCountMax 4
EOF

# guardião: mantém o sshd sempre de pé
cat > "$H/bin/ssh-guardiao.sh" <<'EOF'
#!/data/data/com.termux/files/usr/bin/sh
[ -f ~/.ssh-guardiao.pid ] && kill -0 "$(cat ~/.ssh-guardiao.pid)" 2>/dev/null && exit 0
echo $$ > ~/.ssh-guardiao.pid
while true; do
  pgrep -x sshd >/dev/null || sshd
  sleep 60
done
EOF
chmod 755 "$H/bin/ssh-guardiao.sh"

cat > "$H/.termux/boot/00-ssh.sh" <<'EOF'
#!/data/data/com.termux/files/usr/bin/sh
termux-wake-lock
nohup ~/bin/ssh-guardiao.sh >/dev/null 2>&1 &
EOF
chmod 755 "$H/.termux/boot/00-ssh.sh"

termux-wake-lock
pkill -x sshd 2>/dev/null || true
sshd
nohup "$H/bin/ssh-guardiao.sh" >/dev/null 2>&1 &
echo "usuario: $(whoami)"
echo SSH-OK
