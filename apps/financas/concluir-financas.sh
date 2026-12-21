#!/bin/bash
# Última parte da instalação (roda DENTRO do Debian): nginx do site, registro no painel e primeira subida.
# Usado depois do instalar-financas.sh (ou quando o build do site foi feito à parte).
set -euo pipefail
U="udocker --allow-root"
SRC=/root/apps/sistema-financeiro-pessoal
D=/root/apps/financas
set -a; . "$D/.env"; set +a

[ -f "$SRC/client/dist/index.html" ] || { echo "site não compilado (falta client/dist)"; exit 1; }

mkdir -p "$D/nginx"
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
if ! $U inspect -p financas-web >/dev/null 2>&1; then
  $U create --name=financas-web nginx:1.27-alpine >/dev/null
  $U setup --execmode=P2 financas-web >/dev/null
fi

bash /root/apps/registrar-financas.sh

# Primeira subida, na ordem de dependência.
python3 - "$API_PORT" "$WEB_PORT" <<'PY'
import json, sys, time, urllib.request
api_port, web_port = sys.argv[1], sys.argv[2]

def api(metodo, rota, corpo=None):
    req = urllib.request.Request("http://127.0.0.1:8090/api/" + rota, method=metodo,
                                 data=json.dumps(corpo).encode() if corpo is not None else None,
                                 headers={"Content-Type": "application/json"})
    return json.load(urllib.request.urlopen(req, timeout=60))

def esperar(url, segundos):
    fim = time.time() + segundos
    while time.time() < fim:
        try:
            if urllib.request.urlopen(url, timeout=5).status == 200:
                return True
        except Exception:
            pass
        time.sleep(3)
    return False

ids = {n: c["id"] for c in api("GET", "containers") for n in c["nomes"] if n.startswith("financas-")}
api("POST", "iniciar", {"id": ids["financas-db"]}); print("db ligado"); time.sleep(8)
api("POST", "iniciar", {"id": ids["financas-api"]}); print("api ligando (prisma db push + seed)...")
print("api ok" if esperar(f"http://127.0.0.1:{api_port}/api/saude", 600) else "API NAO RESPONDEU")
api("POST", "iniciar", {"id": ids["financas-web"]}); print("web ligado")
print("site ok" if esperar(f"http://127.0.0.1:{web_port}/", 60) else "SITE NAO RESPONDEU")
api("POST", "iniciar", {"id": ids["financas-atualizador"]}); print("atualizador ligado")
PY
echo CONCLUIDO
