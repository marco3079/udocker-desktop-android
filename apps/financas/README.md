# Sistema financeiro pessoal no udocker

Roda o [sistema-financeiro-pessoal](https://github.com/marco3079/sistema-financeiro-pessoal) no tablet,
sem Docker de verdade: os serviços do `docker-compose.yml` viram containers do udocker, registrados no painel
com início automático.

| Container | Imagem | Endereço |
|---|---|---|
| `financas-db` | `postgres:16-alpine` | `127.0.0.1:5434` |
| `financas-api` | `node:20-slim` | porta `3092` |
| `financas-web` | `nginx:1.27-alpine` | `0.0.0.0:8092` (abre pela rede: `http://<IP-do-tablet>:8092`) |
| `financas-atualizador` | `node:20-slim` + git | — |

Ficam de fora: `https` (Tailscale), `suno` (Chromium) e `calculadora` (Java).

## Arquivos

| Arquivo | Para quê |
|---|---|
| `instalar-financas.sh` | gera o `.env`, cria o banco, instala a API e compila o site |
| `concluir-financas.sh` | configura o nginx, registra no painel e liga tudo |
| `registrar-financas.sh` | registra os containers no painel (chamado pelo anterior) |
| `iniciar-api.sh` | partida da API: espera o banco e só aplica o schema quando ele muda |
| `vigia-udocker.js` | atualizador que usa o painel no lugar do `docker.sock` |
| `proot-uidmap` | roda o PostgreSQL com o uid 70, porque ele se recusa a rodar como root |
| `shm-emulado.c` | emula a memória compartilhada System V, bloqueada no Android |

## Instalar

Dentro do Debian do tablet, com todos os arquivos desta pasta em `/root/apps`:

```bash
apt-get install -y git
cd /root/apps
git clone https://github.com/marco3079/sistema-financeiro-pessoal.git
for i in postgres:16-alpine node:20-slim nginx:1.27-alpine; do udocker --allow-root pull $i; done

# biblioteca de memória compartilhada (container temporário)
udocker --allow-root create --name=compilar-shm postgres:16-alpine
udocker --allow-root setup --execmode=P2 compilar-shm
udocker --allow-root run --entrypoint= --volume=/root/apps:/apps compilar-shm /bin/sh -c \
  "apk add gcc musl-dev && gcc -shared -fPIC -O2 -o /apps/libshm-emulado.so /apps/shm-emulado.c"
udocker --allow-root rm compilar-shm

bash instalar-financas.sh && bash concluir-financas.sh
```

A primeira instalação leva mais de uma hora: `npm install` e o build são lentos dentro do proot.
O login inicial é o padrão do sistema, que pede uma senha nova no primeiro acesso.

## Estado

- Os scripts foram ajustados durante a instalação em um tablet; ainda não foram rodados do zero, de uma vez só.
- Do atualizador, só a cópia do banco foi testada. Atualizar e restaurar pela tela ainda não foram.
- Depois de ligar o tablet, a API leva alguns minutos para responder.
- O acesso pela rede é HTTP, sem criptografia: use só em rede confiável.
