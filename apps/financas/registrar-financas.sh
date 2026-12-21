#!/bin/bash
# Registra os contêineres do sistema financeiro no painel do udocker (roda DENTRO do Debian, depois do
# instalar-financas.sh). Cada um fica com "iniciar junto com o tablet" e "reiniciar sempre".
# Os segredos não vão para a configuração do painel: os comandos leem o /financas/.env na hora.
set -euo pipefail
U="udocker --allow-root"
D=/root/apps/financas
SRC=/root/apps/sistema-financeiro-pessoal

# Atualizador: node:20-slim + git (o vigia-udocker.js fica fora do repositório, então um git pull não o troca).
cp /root/apps/vigia-udocker.js "$D/vigia-udocker.js"
cp /root/apps/iniciar-api.sh "$D/iniciar-api.sh"
if ! $U inspect -p financas-atualizador >/dev/null 2>&1; then
  $U create --name=financas-atualizador node:20-slim >/dev/null
  $U setup --execmode=P2 financas-atualizador >/dev/null
fi
# PULAR_GIT=1: registra sem esperar o git (a instalação do git pelo apt é lenta no proot e pode correr à parte).
if [ "${PULAR_GIT:-0}" != 1 ]; then
  $U run --nobanner financas-atualizador /bin/sh -c \
    'command -v git >/dev/null || (apt-get update -qq && apt-get install -y -qq --no-install-recommends git ca-certificates >/dev/null)'
fi

python3 - "$D" "$SRC" <<'PY'
import json, sys, urllib.request
D, SRC = sys.argv[1], sys.argv[2]

def api(metodo, rota, corpo=None):
    req = urllib.request.Request("http://127.0.0.1:8090/api/" + rota, method=metodo,
                                 data=json.dumps(corpo).encode() if corpo is not None else None,
                                 headers={"Content-Type": "application/json"})
    return json.load(urllib.request.urlopen(req, timeout=60))

env = "set -a; . /financas/.env; set +a; "
conf = {
    "db": {
        "volumes": [f"{D}:/financas"],
        "comando": "/bin/sh -c 'LD_PRELOAD=/financas/libshm-emulado.so exec postgres -D /financas/pgdata'",
    },
    "api": {
        "volumes": [f"{SRC}/server:/app", f"{D}:/financas", f"{D}/atualizacao:/atualizacao",
                    f"{D}/backups:/backups", f"{D}/drive:/drive"],
        "workdir": "/app",
        "comando": "/bin/sh /financas/iniciar-api.sh",
    },
    "web": {
        "volumes": [f"{SRC}/client/dist:/usr/share/nginx/html",
                    f"{D}/nginx/default.conf:/etc/nginx/conf.d/default.conf",
                    f"{D}/nginx/nginx.conf:/etc/nginx/nginx.conf"],
        "comando": "nginx -g 'daemon off;'",
    },
    "atualizador": {
        "volumes": [f"{SRC}:/projeto", f"{D}:/financas"],
        "comando": "/bin/sh -c " + json.dumps(env + "exec node /financas/vigia-udocker.js"),
    },
}
lista = api("GET", "containers")
for servico, cfg in conf.items():
    nome = "financas-" + servico
    c = next((x for x in lista if nome in x["nomes"]), None)
    if not c:
        sys.exit(f"contêiner {nome} não encontrado")
    cfg = {"env": [], "portas": [], **cfg}
    api("POST", "config", {"id": c["id"], "config": cfg, "autostart": True, "restart": "always"})
    print(f"registrado {nome} ({c['id'][:12]})")
PY
