#!/bin/sh
# Partida da API (roda no contêiner financas-api, em /app).
# - espera o banco abrir a porta (sem isso o Prisma leva minutos para desistir quando tudo liga junto);
# - só roda "prisma db push" se o schema mudou desde a última vez (a marca é apagada ao restaurar uma cópia).
set -a; . /financas/.env; set +a
export DATABASE_URL="postgresql://financas:$POSTGRES_PASSWORD@127.0.0.1:$DB_PORT/financas?schema=public"
export PORT="$API_PORT" NOME_DA_MAQUINA=tablet
MARCA=/financas/.schema-aplicado

echo "esperando o banco na porta $DB_PORT..."
node -e '
const net = require("net"), fim = Date.now() + 300000;
(function tentar() {
  const s = net.connect(+process.env.DB_PORT, "127.0.0.1");
  s.on("connect", () => process.exit(0));
  s.on("error", () => Date.now() > fim ? process.exit(1) : setTimeout(tentar, 1000));
})();' || { echo "o banco não abriu a porta"; exit 1; }

ATUAL=$(sha256sum prisma/schema.prisma | cut -d" " -f1)
if [ "$(cat "$MARCA" 2>/dev/null)" != "$ATUAL" ]; then
  ./node_modules/.bin/prisma db push --skip-generate || exit 1
  echo "$ATUAL" > "$MARCA"
fi
./node_modules/.bin/tsx prisma/seed.ts || exit 1
exec ./node_modules/.bin/tsx src/server.ts
