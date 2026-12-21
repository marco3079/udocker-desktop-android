# Changelog

Formato baseado em [Keep a Changelog](https://keepachangelog.com/pt-BR/1.1.0/).

## [Não lançado]

### Adicionado
- `apps/financas`: sistema-financeiro-pessoal no udocker (PostgreSQL, API, site e atualizador próprio).

### Corrigido
- O painel agora religa sozinho se cair; antes, só o Debian era supervisionado.
- `/api/sistema` media o disco a cada consulta e travava o tablet (27 s → 0,3 s). A medição passou a ser
  feita em segundo plano, uma vez por hora.
- A tela não acumula mais consultas quando o painel demora a responder.
- Containers que já rodavam quando o painel reinicia voltam a seguir a política de reinício.

## [1.0.0] — 2026-12-20

### Adicionado
- Instalação automática via ADB: Termux, Termux:Boot, Termux:API e Termux:Widget (builds oficiais do GitHub).
- Debian (proot-distro) com **udocker** e início automático no boot do tablet.
- Serviço supervisionado: se o Debian cair, volta sozinho; só para quando o usuário manda desligar.
- **Painel web** no estilo Docker Desktop (Containers, Images, Volumes, Hub, Downloads), com
  logs ao vivo, exec, inspect, bind mounts, gráficos de CPU/memória, ações em lote e diálogo *Run*.
- Políticas de reinício (`no` / `on-failure` / `always`) e "iniciar junto com o tablet" por container.
- **App Android "udocker"** (WebView, 25 KB) com ícone adaptativo, botão ⏻ Desligar e tela
  *Engine stopped* com **Ligar Debian**.
- PWA (manifest + service worker) para quem preferir instalar pelo navegador.
- **SSH permanente** (porta 8022, só chave) com vigia que religa o `sshd`.
- Ajustes do Android 12+: *phantom process killer* desativado, Termux fora da otimização de bateria.
- Scripts do PC: `parear`, `instalar`, `configurar-ssh`, `atualizar`, `instalar-apk`, `gerar-icones`.
