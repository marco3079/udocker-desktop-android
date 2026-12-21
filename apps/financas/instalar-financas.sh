#!/bin/bash
# Instala o sistema-financeiro-pessoal (github.com/marco3079/sistema-financeiro-pessoal) no udocker.
# Roda DENTRO do Debian. Sobe 3 containers na rede do tablet (o udocker não isola a rede):
#   financas-db   postgres:16-alpine   127.0.0.1:5434
#   financas-api  node:20-slim         127.0.0.1:3092   (código montado de /root/apps/sistema-financeiro-pessoal/server)
#   financas-web  nginx:1.27-alpine    0.0.0.0:8092     (site gerado + proxy /api -> 3092)
# Os containers são registrados no painel com "iniciar junto com o tablet" e "reiniciar sempre".
set -euo pipefail
U="udocker --allow-root"
SRC=/root/apps/sistema-financeiro-pessoal
D=/root/apps/financas
mkdir -p "$D/pgdata" "$D/nginx" "$D/drive" "$D/atualizacao" "$D/backups"

passo() { printf '\n\033[1;36m== %s\033[0m\n' "$*"; }

# ------------------------------------------------------------------ segredos (.env, nunca impresso)
if [ ! -f "$D/.env" ]; then
  passo "Gerando .env com segredos aleatórios"
  umask 077
  cat > "$D/.env" <<EOF
POSTGRES_PASSWORD=$(head -c 24 /dev/urandom | base64 | tr -dc 'A-Za-z0-9' | head -c 28)
JWT_SECRET=$(head -c 48 /dev/urandom | base64 | tr -dc 'A-Za-z0-9' | head -c 56)
ADMIN_NOME=Demo
ADMIN_EMAIL=demo@financas.local
ADMIN_SENHA=demo1234
TZ=America/Sao_Paulo
WEB_PORT=8092
API_PORT=3092
DB_PORT=5434
EOF
fi
set -a; . "$D/.env"; set +a

criar() {  # nome imagem
  $U inspect -p "$1" >/dev/null 2>&1 || { $U create --name="$1" "$2" >/dev/null; $U setup --execmode=P2 "$1" >/dev/null; }
}
rodar() { $U run --nobanner "$@"; }

# ------------------------------------------------------------------ banco
passo "Banco (PostgreSQL 16)"
criar financas-db postgres:16-alpine
# O PostgreSQL não roda como root: o wrapper proot-uidmap faz este contêiner rodar como postgres (70:70).
install -m 755 /root/apps/proot-uidmap /root/.udocker/bin/proot-uidmap
grep -q proot-uidmap /root/.udocker/udocker.conf 2>/dev/null || \
  printf '[DEFAULT]\nuse_proot_executable = /root/.udocker/bin/proot-uidmap\n' > /root/.udocker/udocker.conf
mkdir -p /root/.udocker/uidmap
ID_DB=$($U inspect -p financas-db | sed -n 's#.*/containers/\([^/]*\)/ROOT.*#\1#p')
echo 70:70 > "/root/.udocker/uidmap/$ID_DB"
# O Android barra a memória compartilhada System V (shmget): libshm-emulado.so (shm-emulado.c) a emula com mmap.
cp /root/apps/libshm-emulado.so "$D/libshm-emulado.so"
chmod 700 "$D/pgdata"
if [ ! -f "$D/pgdata/PG_VERSION" ]; then
  echo "$POSTGRES_PASSWORD" > "$D/.pgpass_init"; chmod 600 "$D/.pgpass_init"
  rodar --volume="$D:/financas" financas-db \
    /bin/sh -c 'LD_PRELOAD=/financas/libshm-emulado.so initdb -D /financas/pgdata -U financas --pwfile=/financas/.pgpass_init --auth-host=scram-sha-256 --auth-local=trust -E UTF8 --locale=C >/dev/null'
  rm -f "$D/.pgpass_init"
fi
if ! grep -q '# udocker-tablet' "$D/pgdata/postgresql.conf"; then
  cat >> "$D/pgdata/postgresql.conf" <<EOF
# udocker-tablet
listen_addresses = '127.0.0.1'
port = $DB_PORT
shared_memory_type = mmap
dynamic_shared_memory_type = mmap
unix_socket_directories = '/tmp'
max_connections = 40
shared_buffers = 64MB
timezone = '$TZ'
EOF
fi

# ------------------------------------------------------------------ API
passo "API (Node 20 + Prisma) — npm install"
criar financas-api node:20-slim
rodar --volume="$SRC/server:/app" --workdir=/app financas-api /bin/sh -c '
  command -v openssl >/dev/null || (apt-get update -qq && apt-get install -y -qq --no-install-recommends openssl ca-certificates >/dev/null)
  npm install --no-audit --no-fund --loglevel=error'

# ------------------------------------------------------------------ site
passo "Site (React/Vite) — npm run build"
rodar --volume="$SRC/client:/app" --workdir=/app financas-api /bin/sh -c 'npm install --no-audit --no-fund --loglevel=error && npm run build'
sed -e "s/listen 80;/listen ${WEB_PORT};/" -e "s#proxy_pass http://api:3000;#proxy_pass http://127.0.0.1:${API_PORT};#" \
  "$SRC/client/nginx.conf" > "$D/nginx/default.conf"
cat > "$D/nginx/nginx.conf" <<'EOF'
worker_processes 2;
pid /tmp/nginx.pid;
error_log /dev/stderr warn;
events { worker_connections 256; }
http {
  include /etc/nginx/mime.types;
  default_type application/octet-stream;
  access_log off;
  sendfile on;
  client_body_temp_path /tmp/nginx-body;
  proxy_temp_path /tmp/nginx-proxy;
  fastcgi_temp_path /tmp/nginx-fastcgi;
  uwsgi_temp_path /tmp/nginx-uwsgi;
  scgi_temp_path /tmp/nginx-scgi;
  include /etc/nginx/conf.d/*.conf;
}
EOF
criar financas-web nginx:1.27-alpine
echo ok
