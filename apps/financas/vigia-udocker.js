// Atualizador do sistema-financeiro-pessoal para o udocker do tablet.
//
// Substitui o contêiner "atualizador" original (atualizador/vigia.js), que depende do Docker de verdade
// (docker.sock + docker compose). Aqui não há Docker: quem liga, desliga e executa comandos nos contêineres é o
// painel do udocker (http://127.0.0.1:8090), alcançável porque o udocker não isola a rede.
//
// Conversa com a API exatamente pelo mesmo protocolo de arquivos (pasta atualizacao/):
//   versao.json  estado.json  pedido.json  medidas.json  conteineres.json  reinicio.json  reinicio-estado.json
// e guarda as cópias do banco em backups/ (financas-AAAAMMDD-HHMMSS.sql, ficam as 5 mais recentes).
//
// Este arquivo NÃO fica dentro do repositório do sistema: um "git pull" da versão nova nunca o substitui.
// Roda num contêiner node:20-slim (financas-atualizador) com:
//   /projeto   -> /root/apps/sistema-financeiro-pessoal   (o clone do GitHub)
//   /financas  -> /root/apps/financas                     (.env, atualizacao/, backups/, nginx/, este arquivo)
// Sem dependências npm: só módulos do Node.

'use strict';

const fs = require('fs');
const path = require('path');
const { spawn } = require('child_process');

const PROJETO = '/projeto';
const DADOS = '/financas';
const PASTA = path.join(DADOS, 'atualizacao');
const PASTA_BACKUPS = path.join(DADOS, 'backups');
const ARQ = (n) => path.join(PASTA, n);
const COPIA_VALIDA = /^financas-\d{8}-\d{6}\.sql$/;
const COPIAS_GUARDADAS = 5;
const INTERVALO_MS = 5000;
const PAINEL = process.env.PAINEL_URL || 'http://127.0.0.1:8090';
const PREFIXO = 'financas-';
const SERVICOS = ['db', 'api', 'web', 'atualizador'];
const RECONSTRUCAO_PADRAO_MS = 12 * 60 * 1000; // tablet: npm install + build demoram mais que num PC

let estadoAtual = { situacao: 'PARADO', mensagem: '', em: null };
let ocupado = false;

// ---------------------------------------------------------------- utilidades
const agora = () => new Date().toISOString().replace(/\.\d{3}Z$/, 'Z');
const dormir = (ms) => new Promise((r) => setTimeout(r, ms));
const registrar = (t) => console.log(`[${new Date().toLocaleString('pt-BR')}] ${t}`);
const erroTexto = (e) => String(e instanceof Error ? e.message : e);

function lerEnv() {
  const env = {};
  try {
    for (const linha of fs.readFileSync(path.join(DADOS, '.env'), 'utf8').split(/\r?\n/)) {
      const m = /^\s*([A-Z0-9_]+)\s*=\s*(.*?)\s*$/.exec(linha);
      if (m) env[m[1]] = m[2].replace(/^["']|["']$/g, '');
    }
  } catch {
    // sem .env: valores padrão
  }
  return env;
}

function gravarJson(arquivo, objeto) {
  const tmp = `${arquivo}.tmp`;
  fs.writeFileSync(tmp, JSON.stringify(objeto, null, 2));
  fs.renameSync(tmp, arquivo);
}

function lerJson(arquivo) {
  try {
    return JSON.parse(fs.readFileSync(arquivo, 'utf8').replace(/^\uFEFF/, ''));
  } catch {
    return null;
  }
}

function rodar(programa, argumentos, opcoes = {}) {
  return new Promise((resolve) => {
    const filho = spawn(programa, argumentos, { cwd: opcoes.cwd, env: { ...process.env, ...(opcoes.env || {}) } });
    let saida = '';
    filho.stdout.on('data', (d) => (saida = (saida + d).slice(-20000)));
    filho.stderr.on('data', (d) => (saida = (saida + d).slice(-20000)));
    filho.on('error', (e) => resolve({ codigo: 1, saida: String(e) }));
    filho.on('close', (codigo) => resolve({ codigo, saida }));
  });
}

async function exigir(programa, argumentos, opcoes) {
  const r = await rodar(programa, argumentos, opcoes);
  if (r.codigo !== 0) {
    const fim = r.saida.trim().split('\n').slice(-6).join(' | ');
    throw new Error(`${programa} ${argumentos.slice(0, 4).join(' ')} falhou: ${fim}`);
  }
  return r.saida.trim();
}

const git = (args) => exigir('git', ['-C', PROJETO, '-c', 'safe.directory=*', '-c', 'core.fileMode=false', ...args]);

// ---------------------------------------------------------------- painel do udocker
async function painel(metodo, rota, corpo, limiteMs = 30000) {
  const r = await fetch(PAINEL + '/api/' + rota, {
    method: metodo,
    headers: corpo ? { 'Content-Type': 'application/json' } : {},
    body: corpo ? JSON.stringify(corpo) : undefined,
    signal: AbortSignal.timeout(limiteMs),
  });
  if (!r.ok) throw new Error(`painel respondeu ${r.status} em ${rota}`);
  return r.json();
}

async function conteineres() {
  const lista = await painel('GET', 'containers');
  return lista.filter((c) => (c.nomes || []).some((n) => n.startsWith(PREFIXO)));
}

async function idDe(servico) {
  const c = (await conteineres()).find((x) => (x.nomes || []).includes(PREFIXO + servico));
  if (!c) throw new Error(`contêiner ${PREFIXO}${servico} não existe no udocker`);
  return c.id;
}

const parar = async (s) => painel('POST', 'parar', { id: await idDe(s) });
const ligar = async (s) => painel('POST', 'iniciar', { id: await idDe(s) });
const reiniciar = async (s) => painel('POST', 'reiniciar', { id: await idDe(s) });

// Comando avulso dentro de um contêiner (o painel usa o mesmo sistema de arquivos e volumes dele).
async function executar(servico, comando) {
  const r = await painel('POST', 'exec', { id: await idDe(servico), comando }, 130000);
  if (!r.ok) throw new Error(`comando em ${servico} falhou: ${String(r.saida || '').trim().split('\n').slice(-4).join(' | ')}`);
  return r.saida || '';
}

async function esperarApi(limiteMs = 6 * 60 * 1000) {
  const porta = lerEnv().API_PORT || '3092';
  const fim = Date.now() + limiteMs;
  while (Date.now() < fim) {
    try {
      const r = await fetch(`http://127.0.0.1:${porta}/api/saude`, { signal: AbortSignal.timeout(5000) });
      if (r.ok) return;
    } catch {
      // ainda subindo
    }
    await dormir(3000);
  }
  throw new Error('a API não respondeu a tempo depois de ligar');
}

// ---------------------------------------------------------------- estado para a tela
function gravarEstado(situacao, mensagem, progresso = null) {
  estadoAtual = {
    situacao, mensagem, em: agora(), progresso,
    inicio: situacao === 'ATUALIZANDO' ? estadoAtual.inicio ?? agora() : null,
  };
  gravarJson(ARQ('estado.json'), { ...estadoAtual, vigiaVistoEm: agora() });
  registrar(`${situacao}${mensagem ? ': ' + mensagem : ''}${progresso !== null ? ` (${progresso}%)` : ''}`);
}

function bater() {
  try {
    gravarJson(ARQ('estado.json'), { ...estadoAtual, vigiaVistoEm: agora() });
  } catch {
    // tenta no próximo batimento
  }
}

function andarComOTempo(de, ate, estimadoMs) {
  const inicio = Date.now();
  const relogio = setInterval(() => {
    const fracao = Math.min(0.97, (Date.now() - inicio) / estimadoMs);
    estadoAtual = { ...estadoAtual, progresso: Math.round(de + (ate - de) * fracao) };
  }, 2000);
  return () => {
    clearInterval(relogio);
    return Date.now() - inicio;
  };
}

function duracaoEstimada() {
  const m = lerJson(ARQ('medidas.json'));
  return m && Number(m.reconstrucaoMs) > 10000 ? Number(m.reconstrucaoMs) : RECONSTRUCAO_PADRAO_MS;
}

async function gravarVersao() {
  const commit = await git(['rev-parse', 'HEAD']);
  const data = await git(['log', '-1', '--format=%cI']);
  const mensagem = await git(['log', '-1', '--format=%s']);
  const ramo = await git(['rev-parse', '--abbrev-ref', 'HEAD']);
  const origem = await git(['remote', 'get-url', 'origin']);
  const m = /github\.com[:/]+([^/]+\/[^/]+?)(\.git)?\/?$/.exec(origem);
  gravarJson(ARQ('versao.json'), { commit, data, mensagem, ramo, repositorio: m ? m[1] : '', gravadoEm: agora() });
}

// Tela "Status do servidor": mesmo formato do conteineres.json do atualizador original.
async function medirConteineres() {
  try {
    const lista = await conteineres();
    const mb = (bytes) => (bytes ? `${(bytes / 1048576).toFixed(1)}MiB` : null); // o painel mede em bytes
    const itens = lista.map((c) => {
      const servico = (c.nomes.find((n) => n.startsWith(PREFIXO)) || '').slice(PREFIXO.length);
      return {
        servico,
        estado: c.rodando ? 'running' : 'exited',
        saude: '',
        detalhe: c.rodando ? `Up (udocker ${c.modo})` : `Exited (${c.saida ?? '-'})`,
        criadoEm: c.ultimo_inicio ? new Date(c.ultimo_inicio * 1000).toISOString() : '',
        codigoDeSaida: typeof c.saida === 'number' ? c.saida : null,
        cpu: c.rodando ? `${Number(c.cpu || 0).toFixed(2)}%` : null,
        memoria: c.rodando ? mb(c.mem) : null,
        registro: null,
      };
    });
    gravarJson(ARQ('conteineres.json'), { medidoEm: agora(), servicos: SERVICOS, conteineres: itens });
  } catch (e) {
    registrar(`Contêineres não medidos: ${erroTexto(e)}`);
  }
}

// ---------------------------------------------------------------- cópias do banco
function nomeDaCopia() {
  const d = new Date();
  const p = (n) => String(n).padStart(2, '0');
  return `financas-${d.getFullYear()}${p(d.getMonth() + 1)}${p(d.getDate())}-${p(d.getHours())}${p(d.getMinutes())}${p(d.getSeconds())}.sql`;
}

function conexao() {
  const env = lerEnv();
  // A senha vai pelo ambiente do comando, nunca para o log.
  return {
    senha: `PGPASSWORD='${String(env.POSTGRES_PASSWORD || 'financas').replace(/'/g, '')}'`,
    destino: `-h 127.0.0.1 -p ${env.DB_PORT || '5434'} -U financas -d financas`,
  };
}

async function copiarBanco(podar) {
  fs.mkdirSync(PASTA_BACKUPS, { recursive: true });
  const nome = nomeDaCopia();
  const { senha, destino } = conexao();
  try {
    await executar('db', `${senha} pg_dump ${destino} -f /financas/backups/${nome}`);
  } catch (e) {
    fs.rmSync(path.join(PASTA_BACKUPS, nome), { force: true });
    throw e;
  }
  const info = fs.statSync(path.join(PASTA_BACKUPS, nome), { throwIfNoEntry: false });
  if (!info || info.size === 0) throw new Error('a cópia do banco saiu vazia');
  if (podar) {
    fs.readdirSync(PASTA_BACKUPS).filter((n) => COPIA_VALIDA.test(n)).sort().reverse()
      .slice(COPIAS_GUARDADAS).forEach((n) => fs.rmSync(path.join(PASTA_BACKUPS, n), { force: true }));
  }
  return nome;
}

// ---------------------------------------------------------------- reconstruir (sem Docker build)
function configNginx() {
  const env = lerEnv();
  const web = env.WEB_PORT || '8092';
  const api = env.API_PORT || '3092';
  const original = fs.readFileSync(path.join(PROJETO, 'client', 'nginx.conf'), 'utf8');
  const novo = original
    .replace(/listen 80;/, `listen ${web};`)
    .replace(/proxy_pass http:\/\/api:3000;/, `proxy_pass http://127.0.0.1:${api};`);
  fs.mkdirSync(path.join(DADOS, 'nginx'), { recursive: true });
  fs.writeFileSync(path.join(DADOS, 'nginx', 'default.conf'), novo);
}

async function reconstruir() {
  const pararRelogio = andarComOTempo(15, 75, duracaoEstimada());
  try {
    gravarEstado('ATUALIZANDO', 'Instalando as dependências da API...', 15);
    await exigir('npm', ['install', '--no-audit', '--no-fund', '--loglevel=error'], { cwd: path.join(PROJETO, 'server') });
    gravarEstado('ATUALIZANDO', 'Montando o site (pode levar alguns minutos)...', estadoAtual.progresso);
    await exigir('npm', ['install', '--no-audit', '--no-fund', '--loglevel=error'], { cwd: path.join(PROJETO, 'client') });
    await exigir('npm', ['run', 'build'], { cwd: path.join(PROJETO, 'client') });
    configNginx();
  } finally {
    const levou = pararRelogio();
    try {
      gravarJson(ARQ('medidas.json'), { reconstrucaoMs: levou, medidoEm: agora() });
    } catch {
      // a próxima usa o tempo padrão
    }
  }
  gravarEstado('ATUALIZANDO', 'Ligando a API (espera ela responder)...', 82);
  await reiniciar('api');
  await esperarApi();
  gravarEstado('ATUALIZANDO', 'Ligando o site...', 95);
  await reiniciar('web');
}

// ---------------------------------------------------------------- pedidos da tela
async function atualizar() {
  estadoAtual = { ...estadoAtual, inicio: null };
  gravarEstado('ATUALIZANDO', 'Guardando uma cópia do banco de dados...', 3);
  const copia = await copiarBanco(true);
  gravarEstado('ATUALIZANDO', 'Baixando a versão nova do GitHub...', 10);
  const ramo = await git(['rev-parse', '--abbrev-ref', 'HEAD']);
  const antes = await git(['rev-parse', 'HEAD']);
  await git(['pull', '--ff-only', 'origin', ramo]); // só avança; conflito local para sem apagar nada
  const depois = await git(['rev-parse', 'HEAD']);
  await reconstruir();
  await gravarVersao();
  gravarEstado('OK', antes === depois
    ? `O sistema já estava na última versão. Cópia do banco: ${copia}`
    : `Atualizado de ${antes.slice(0, 7)} para ${depois.slice(0, 7)}. Cópia do banco: ${copia}`, 100);
}

async function restaurar(nome) {
  if (!COPIA_VALIDA.test(nome) || !fs.statSync(path.join(PASTA_BACKUPS, nome), { throwIfNoEntry: false })?.isFile()) {
    throw new Error('Pedido de restauração com cópia inválida.');
  }
  estadoAtual = { ...estadoAtual, inicio: null };
  gravarEstado('ATUALIZANDO', 'Guardando uma cópia do banco como está agora...', 10);
  const anterior = await copiarBanco(false);
  gravarEstado('ATUALIZANDO', `Restaurando a cópia ${nome}...`, 40);
  await parar('web');
  await parar('api');
  const { senha, destino } = conexao();
  // Uma transação só: se falhar no meio, o banco continua como estava.
  await executar('db', `${senha} psql -v ON_ERROR_STOP=1 --single-transaction -q ${destino} `
    + `-c 'DROP SCHEMA public CASCADE' -c 'CREATE SCHEMA public' -f /financas/backups/${nome}`);
  // Drive: o banco restaurado conta como alteração deste aparelho.
  await executar('db', `${senha} psql -q ${destino} -c 'INSERT INTO "EstadoDrive" (id, sujo, "alteradoEm") VALUES (1, true, now()) `
    + `ON CONFLICT (id) DO UPDATE SET sujo = true, "alteradoEm" = now()'`).catch(() => undefined);
  // A cópia pode ser de um schema antigo: a API precisa rodar o "prisma db push" de novo.
  fs.rmSync(path.join(DADOS, '.schema-aplicado'), { force: true });
  gravarEstado('ATUALIZANDO', 'Ligando o sistema de novo...', 85);
  await ligar('api');
  await esperarApi();
  await ligar('web');
  gravarEstado('OK', `Banco restaurado da cópia ${nome}. O banco de antes ficou em ${anterior}.`, 100);
}

async function copiarAgora() {
  gravarEstado('ATUALIZANDO', 'Criando uma cópia do banco de dados...', 30);
  const nome = await copiarBanco(true);
  gravarEstado('OK', `Cópia do banco criada: ${nome}`, 100);
}

async function atenderPedido() {
  const pedido = lerJson(ARQ('pedido.json')) || {};
  const tipo = String(pedido.tipo ?? '');
  const arquivo = String(pedido.arquivo ?? '');
  fs.rmSync(ARQ('pedido.json'), { force: true });
  try {
    if (tipo === 'RESTAURAR') await restaurar(arquivo);
    else if (tipo === 'COPIAR') await copiarAgora();
    else await atualizar();
  } catch (e) {
    const msg = erroTexto(e).slice(0, 400);
    if (tipo === 'RESTAURAR') {
      await ligar('api').catch(() => undefined);
      await ligar('web').catch(() => undefined);
      gravarEstado('ERRO', `A restauração falhou: ${msg}`);
    } else if (tipo === 'COPIAR') {
      gravarEstado('ERRO', `A cópia do banco falhou: ${msg}`);
    } else {
      // A API pode ter ficado parada no meio: tenta deixá-la no ar com o que tiver.
      await ligar('api').catch(() => undefined);
      await ligar('web').catch(() => undefined);
      gravarEstado('ERRO', msg);
    }
  }
}

function gravarReinicio(situacao, servico, mensagem) {
  try {
    gravarJson(ARQ('reinicio-estado.json'), { situacao, servico, mensagem, em: agora() });
  } catch {
    // a tela só fica sem o recado
  }
}

async function atenderReinicio() {
  const servico = String((lerJson(ARQ('reinicio.json')) || {}).servico ?? '');
  fs.rmSync(ARQ('reinicio.json'), { force: true });
  if (estadoAtual.situacao === 'ATUALIZANDO') {
    return gravarReinicio('ERRO', servico, 'Há uma atualização em andamento. Tente de novo quando ela terminar.');
  }
  const todos = servico === 'TODOS';
  if (!todos && (!['db', 'api', 'web'].includes(servico))) {
    return gravarReinicio('ERRO', servico, 'Serviço desconhecido ou que não pode ser reiniciado por aqui.');
  }
  try {
    for (const s of todos ? ['db', 'api', 'web'] : [servico]) {
      gravarReinicio('REINICIANDO', servico, `Reiniciando ${s}...`);
      await reiniciar(s);
      if (s === 'db') await dormir(4000);
      if (s === 'api') await esperarApi();
    }
    gravarReinicio('OK', servico, todos ? 'Todos os contêineres foram reiniciados.' : 'Contêiner reiniciado.');
  } catch (e) {
    gravarReinicio('ERRO', servico, erroTexto(e).slice(0, 300));
  }
  void medirConteineres();
}

// ---------------------------------------------------------------- principal
async function principal() {
  fs.mkdirSync(PASTA, { recursive: true });
  const lido = lerJson(ARQ('estado.json'));
  if (lido) estadoAtual = { situacao: lido.situacao ?? 'PARADO', mensagem: lido.mensagem ?? '', em: lido.em ?? null };
  if (estadoAtual.situacao === 'ATUALIZANDO') {
    estadoAtual = { situacao: 'ERRO', mensagem: 'A atualização foi interrompida. Tente de novo.', em: agora() };
  }
  bater();
  setInterval(bater, INTERVALO_MS);
  try {
    await gravarVersao();
  } catch (e) {
    registrar(`Versão não gravada: ${erroTexto(e)}`);
  }
  void medirConteineres();
  setInterval(() => { if (!ocupado) void medirConteineres(); }, 15000);
  registrar('Atualizador do udocker no ar.');

  for (;;) {
    try {
      if (fs.existsSync(ARQ('pedido.json'))) { ocupado = true; await atenderPedido(); }
      if (fs.existsSync(ARQ('reinicio.json'))) { ocupado = true; await atenderReinicio(); }
    } catch (e) {
      registrar(`Erro inesperado: ${erroTexto(e)}`);
    } finally {
      ocupado = false;
    }
    await dormir(INTERVALO_MS);
  }
}

principal();
