<div align="center">

<img src="docs/img/icone.png" width="96" alt="ícone do app udocker">

# udocker Desktop para Android

**Rode containers num tablet Android sem root — com um painel no estilo Docker Desktop,
início automático no boot e um app próprio com botão de desligar.**

![Android](https://img.shields.io/badge/Android-12%2B-3DDC84?logo=android&logoColor=white)
![Termux](https://img.shields.io/badge/Termux-0.118-000000?logo=gnometerminal&logoColor=white)
![Debian](https://img.shields.io/badge/Debian-proot--distro-A81D33?logo=debian&logoColor=white)
![udocker](https://img.shields.io/badge/udocker-1.3-2496ED)
![Python](https://img.shields.io/badge/Python-stdlib%20only-3776AB?logo=python&logoColor=white)
![Sem root](https://img.shields.io/badge/root-n%C3%A3o%20precisa-success)
![Licença MIT](https://img.shields.io/badge/licen%C3%A7a-MIT-blue)

<img src="docs/img/containers.png" width="720" alt="Painel com a lista de containers">

</div>

---

## Sumário

- [O que é](#o-que-é)
- [Funcionalidades](#funcionalidades)
- [Capturas de tela](#capturas-de-tela)
- [Como funciona](#como-funciona)
- [Requisitos](#requisitos)
- [Instalação](#instalação)
- [Uso no dia a dia](#uso-no-dia-a-dia)
- [Estrutura do repositório](#estrutura-do-repositório)
- [Segurança](#segurança)
- [Limitações conhecidas](#limitações-conhecidas)
- [Solução de problemas](docs/SOLUCAO-DE-PROBLEMAS.md)
- [Licença](#licença)

## O que é

Um conjunto de scripts e um app que transformam um tablet Android comum em um pequeno
servidor de containers:

| Camada | O que faz |
|---|---|
| **Termux** | ambiente Linux do Android, sem root |
| **Debian** (`proot-distro`) | distribuição completa com `apt`, `python3` etc. |
| **udocker** | roda imagens do Docker Hub sem daemon e sem privilégios |
| **Painel** (`painel.py` + `index.html`) | interface web no estilo Docker Desktop, servida em `127.0.0.1:8090` |
| **App "udocker"** | APK de 25 KB que abre o painel em tela cheia e liga/desliga o Debian |
| **Termux:Boot + supervisor** | sobe tudo no boot e religa se cair |
| **SSH** | acesso permanente do PC ao tablet (porta 8022, só chave) |

O comportamento pedido era simples: **liga sozinho quando o tablet liga e só desliga quando
alguém abre o app e toca em Desligar** — e é exatamente isso que acontece.

## Funcionalidades

**Containers**
- Lista com status, imagem, portas, CPU %, último início e ações (▶ ■ ⋮ 🗑)
- Cartões de uso total de CPU e memória com gráfico ao vivo
- Busca, filtro "só rodando", seleção múltipla (iniciar/parar/excluir em lote)
- Detalhe com abas **Logs** (ao vivo), **Inspect**, **Bind mounts**, **Exec** (comandos dentro do container) e **Stats**
- Política de reinício (`não` · `se der erro` · `sempre`) e **iniciar junto com o tablet**
- Troca do modo de execução do udocker (P1, P2, F1, F3)

**Images e Hub**
- Imagens locais com tag, ID, data, tamanho e indicação de "em uso"
- Busca no Docker Hub, lista de imagens populares, **Pull** com progresso e **Run** direto
- Diálogo *Rodar um novo container* com portas, volumes, variáveis de ambiente, comando e entrypoint

**Sistema**
- Barra de status com engine, RAM, CPU, disco e versão do udocker
- Página de volumes (bind mounts usados por cada container)
- Funciona em pé e deitado (o menu lateral vira ícones em telas estreitas)

**App Android**
- Ícone adaptativo próprio, tela cheia, respeita barras do sistema e teclado
- Botão **⏻ Desligar** no topo e tela **Engine stopped → Ligar Debian**
- Reconecta sozinho quando o Debian volta

## Capturas de tela

| Detalhe do container (logs ao vivo) | Rodar um novo container |
|:---:|:---:|
| <img src="docs/img/logs.png" width="360"> | <img src="docs/img/run.png" width="360"> |
| **Hub (pull e run)** | **Images** |
| <img src="docs/img/hub.png" width="360"> | <img src="docs/img/images.png" width="360"> |
| **Desligar pelo app** | **Debian desligado** |
| <img src="docs/img/desligar.png" width="360"> | <img src="docs/img/engine-stopped.png" width="360"> |

## Como funciona

```mermaid
flowchart LR
    subgraph Android
        BOOT[Termux:Boot] -->|no boot| LIGAR[debian-ligar.sh]
        APP[App udocker] -->|RUN_COMMAND| LIGAR
        APP -->|RUN_COMMAND| DESL[debian-desligar.sh]
        NOTIF[Notificação / Widget] --> DESL
        LIGAR --> SERV[debian-servico.sh<br/>laço que religa]
        subgraph Debian [Debian · proot-distro]
            SERV --> INI[iniciar.sh]
            INI --> PAINEL[painel.py :8090]
            PAINEL -->|udocker run| C1[(container 1)]
            PAINEL -->|udocker run| C2[(container 2)]
        end
        APP -. WebView .-> PAINEL
        BOOT --> SSHD[sshd :8022<br/>+ vigia]
    end
    PC[PC] -->|ssh tablet| SSHD
```

- **Ligar** grava o estado, trava a suspensão (`termux-wake-lock`), sobe o supervisor e mostra
  uma notificação fixa com botão *Desligar*.
- O **supervisor** (`debian-servico.sh`) mantém o Debian rodando; se o processo morrer, ele volta em 5 s.
- O **painel** é um servidor HTTP só com a biblioteca padrão do Python. Ele chama o `udocker`,
  guarda a configuração de cada container em `~/.painel/estado.json`, captura os logs e mede
  CPU/memória lendo `/proc`. Containers marcados sobem sozinhos quando o painel inicia.
- **Desligar** cria a marca `~/.debian-desligado` (o supervisor não religa) e encerra o proot.
  O SSH continua ativo.

## Requisitos

| No tablet | No PC (Windows) |
|---|---|
| Android 12 ou mais novo (testado no Android 17) | Windows 10/11 com PowerShell 5.1+ |
| ARM64 (a maioria dos tablets atuais) | [Android SDK Platform-Tools](https://developer.android.com/tools/releases/platform-tools) (`adb`) |
| ~2 GB livres | OpenSSH Client (já vem no Windows) |
| Wi-Fi na mesma rede do PC | Para compilar o app: Android Studio (JBR + build-tools) |

> Testado em um Samsung Galaxy Tab S10 Lite (Android 17, One UI) com Termux 0.118.3 e udocker 1.3.17.

## Instalação

> Em aparelhos Samsung, desligue antes o **Bloqueador automático**
> (Configurações → Segurança e privacidade). Ele impede a depuração USB/sem fio.
> Pode religar quando terminar.

**1. Ative a depuração sem fio no tablet**

Configurações → Sobre o tablet → toque 7× em *Número da versão* → volte em
**Opções do desenvolvedor** → ligue **Depuração sem fio**.

**2. Pareie o PC (uma vez só)**

```powershell
.\scripts\parear.ps1
```
No tablet, toque em *Parear dispositivo com código de pareamento* e digite o código no PC.

**3. Instale tudo**

```powershell
.\scripts\instalar.ps1
```
Baixa e instala os apps do Termux, aplica os ajustes de bateria/processos, instala Debian +
udocker + painel e o app **udocker** (se `android\udocker.apk` existir — baixe da página
[Releases](../../releases) ou compile, veja abaixo). Leva de 5 a 20 minutos.

**4. Configure o SSH permanente (recomendado)**

```powershell
.\scripts\configurar-ssh.ps1 -Alvo 192.168.0.10:37123
```
A partir daqui `ssh tablet` funciona sem ADB. Pode desligar a depuração sem fio.

**Compilar o app (opcional)**

```powershell
.\android\compilar.ps1          # gera android\udocker.apk (sem Gradle)
.\scripts\instalar-apk.ps1      # instala pelo ADB
```

> Instalar o APK tocando no arquivo pode ser barrado pela verificação de desenvolvedor do
> Android. **Pelo ADB a instalação funciona normalmente.**

## Uso no dia a dia

| Quero… | Como |
|---|---|
| Ver os containers | Ícone **udocker** na tela inicial |
| Desligar tudo | App → **⏻** (ou notificação *Debian ligado* → *Desligar*) |
| Ligar de novo | App → **Ligar Debian** (ou reiniciar o tablet) |
| Entrar no tablet pelo PC | `ssh tablet` |
| Entrar no Debian | `ssh tablet` e depois `debian` |
| Usar o udocker na mão | dentro do Debian: `udocker ps`, `udocker images`… |
| Ver o painel no PC | `ssh -N -L 8090:127.0.0.1:8090 tablet` → http://127.0.0.1:8090 |
| Atualizar scripts/painel após editar | `.\scripts\atualizar.ps1` |

**Redes e portas:** o udocker não cria rede isolada. Um serviço na porta 8080 dentro do
container responde em `127.0.0.1:8080` do tablet (e na rede, se escutar em `0.0.0.0`).

## Estrutura do repositório

```
├── android/                 App Android (WebView) — sem Gradle
│   ├── AndroidManifest.xml
│   ├── compilar.ps1         aapt2 + javac + d8 + apksigner
│   ├── res/                 ícone adaptativo
│   └── src/…/MainActivity.java
├── tablet/                  Tudo que vai para o tablet
│   ├── setup.sh             instala Debian, udocker, painel, boot e atalhos
│   ├── ssh-setup.sh         sshd na 8022 só com chave + vigia
│   ├── debian-ligar.sh      liga (wake-lock, supervisor, notificação)
│   ├── debian-desligar.sh   desliga de verdade
│   ├── debian-servico.sh    supervisor que religa o Debian
│   ├── iniciar-debian.sh    roda dentro do Debian: sobe o painel
│   ├── painel-reiniciar.sh  reinicia só o painel
│   └── painel/              painel.py, index.html, manifest, service worker, ícones
├── scripts/                 Scripts do PC (PowerShell)
│   ├── parear.ps1  instalar.ps1  configurar-ssh.ps1
│   └── atualizar.ps1  instalar-apk.ps1  gerar-icones.ps1
├── apps/financas/           exemplo: sistema financeiro (PostgreSQL + API + site)
└── docs/                    imagens e solução de problemas
```

## Segurança

- O painel escuta só em **127.0.0.1** — não fica exposto na rede. Para liberar, defina
  `PAINEL_HOST=0.0.0.0` (não há autenticação; use só em rede confiável).
- O SSH aceita **apenas chave** (`PasswordAuthentication no`). A chave privada fica no seu PC.
- O app usa o recurso `allow-external-apps` do Termux para rodar **apenas** `debian-ligar.sh` e
  `debian-desligar.sh`. Qualquer app só consegue usar esse recurso se você conceder a ele a
  permissão *Executar comandos no ambiente Termux*.
- Para manter o SSH e os containers vivos, o Termux fica com **wake-lock** ativo — consome um
  pouco mais de bateria.
- O keystore de assinatura do app **não** é versionado (`.gitignore`). Cada um gera o seu.

## Limitações conhecidas

- **Não é Docker.** O udocker executa imagens via proot/fakechroot: sem rede isolada, sem
  `docker-compose`, sem build de imagens, sem limites de CPU/memória.
- O **Exec** roda um comando por vez (não é um terminal interativo completo). Para isso, use
  `ssh tablet` → `debian` → `udocker run -it …`.
- Imagens que dependem de recursos do kernel (systemd, iptables, FUSE) podem não funcionar.
- Desempenho de I/O menor que o nativo por causa do proot.

## Créditos

- [Termux](https://github.com/termux) · [proot-distro](https://github.com/termux/proot-distro)
- [udocker](https://github.com/indigo-dc/udocker) — INDIGO-DataCloud
- Layout inspirado no Docker Desktop.

> Projeto independente. **Não** é afiliado à Docker, Inc., ao projeto udocker nem ao Termux.
> "Docker" é marca registrada da Docker, Inc.

## Licença

[MIT](LICENSE)
