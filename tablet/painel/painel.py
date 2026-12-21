#!/usr/bin/env python3
"""Painel udocker: interface web tipo Docker Desktop para o udocker.

Roda dentro do Debian (proot) no tablet. Só usa a biblioteca padrão do Python.
Abre em http://127.0.0.1:8090  (PAINEL_HOST=0.0.0.0 para liberar na rede).
"""
import json, os, re, shlex, signal, subprocess, threading, time, shutil, uuid
from http.server import ThreadingHTTPServer, BaseHTTPRequestHandler
from urllib.parse import urlparse, parse_qs

HOST = os.environ.get("PAINEL_HOST", "127.0.0.1")
PORT = int(os.environ.get("PAINEL_PORT", "8090"))
UD = os.environ.get("UDOCKER_BIN", "udocker")
FAKE = os.environ.get("PAINEL_FAKE") == "1"          # modo demonstração (sem udocker)
DADOS = os.path.expanduser(os.environ.get("PAINEL_DADOS", "~/.painel"))
LOGS = os.path.join(DADOS, "logs")
ESTADO = os.path.join(DADOS, "estado.json")
AQUI = os.path.dirname(os.path.abspath(__file__))
os.makedirs(LOGS, exist_ok=True)

trava = threading.RLock()
estado = {"containers": {}}      # id -> {pid, inicio, config{...}, autostart, restart}
stats = {}                        # id -> {cpu, mem}
jobs = {}                         # id -> {tipo, alvo, log, fim, ok}


# ---------------------------------------------------------------- estado
def carregar():
    global estado
    try:
        with open(ESTADO) as f:
            estado = json.load(f)
    except Exception:
        estado = {"containers": {}}
    estado.setdefault("containers", {})


def salvar():
    with trava:
        tmp = ESTADO + ".tmp"
        with open(tmp, "w") as f:
            json.dump(estado, f, indent=1)
        os.replace(tmp, ESTADO)


def meta(cid):
    with trava:
        return estado["containers"].setdefault(cid, {"pid": None, "inicio": None, "config": {},
                                                     "autostart": False, "restart": "no",
                                                     "parado_pelo_usuario": False})


# ---------------------------------------------------------------- udocker
def ud(*args, timeout=600, entrada=None):
    if FAKE:
        return fake_ud(list(args))
    cmd = [UD, "--allow-root", *args]
    try:
        p = subprocess.run(cmd, capture_output=True, text=True, timeout=timeout, input=entrada)
        return p.returncode, (p.stdout or "") + (p.stderr or "")
    except FileNotFoundError:
        return 127, "udocker não encontrado"
    except subprocess.TimeoutExpired:
        return 124, "tempo esgotado"


def listar_imagens():
    rc, out = ud("images", "-l")
    imgs = []
    for linha in out.splitlines():
        linha = linha.strip()
        if not linha or linha.startswith("REPOSITORIES") or linha.startswith("Error") or linha.startswith("Warning"):
            continue
        if linha.startswith("/"):            # linhas de layer com -l
            continue
        nome = linha.split()[0]
        if ":" in nome:
            repo, _, tag = nome.rpartition(":")
            imgs.append({"nome": nome, "repo": repo, "tag": tag, "tamanho": tamanho_imagem(nome),
                         **id_imagem(repo, tag)})
    return imgs


def id_imagem(repo, tag):
    import hashlib
    d = os.path.join(raiz_udocker(), "repos", repo, tag)
    iid, criado = hashlib.sha256(f"{repo}:{tag}".encode()).hexdigest()[:12], None
    try:
        criado = os.stat(d).st_mtime
        for a in ("manifest", "v2"):
            p = os.path.join(d, a)
            if os.path.isfile(p):
                with open(p, "rb") as f:
                    iid = hashlib.sha256(f.read()).hexdigest()[:12]
                break
    except OSError:
        pass
    if FAKE:
        criado = time.time() - 86400 * (3 + len(repo))
    return {"iid": iid, "criado": criado}


def raiz_udocker():
    return os.path.expanduser(os.environ.get("UDOCKER_DIR", "~/.udocker"))


def tamanho_dir(p):
    total = 0
    for base, _, arqs in os.walk(p):
        for a in arqs:
            try:
                total += os.lstat(os.path.join(base, a)).st_size
            except OSError:
                pass
    return total


def tamanho_imagem(nome):
    repo, _, tag = nome.rpartition(":")
    d = os.path.join(raiz_udocker(), "repos", repo, tag)
    total = 0
    if os.path.isdir(d):
        for a in os.listdir(d):
            try:
                total += os.stat(os.path.join(d, a)).st_size
            except OSError:
                pass
    return total


def listar_containers():
    rc, out = ud("ps", "-m")
    lista = []
    for linha in out.splitlines():
        if not linha.strip() or linha.startswith("CONTAINER ID"):
            continue
        # formato: ID P M [MOD] ['nome', ...] IMAGEM   (colunas variam conforme a versão)
        m = re.match(r"^(\S+)\s+(.*?)\s*\[(.*?)\]\s+(\S+)\s*$", linha.strip())
        if not m or len(m.group(1)) < 30:
            continue
        cid, meio, nomes, imagem = m.groups()
        cols = meio.split()
        prot = cols[0] if cols else "."
        modo = next((x for x in reversed(cols) if re.match(r"^[PFRS]\d$", x)), "P1")
        nomes = [n.strip().strip("'\"") for n in nomes.split(",") if n.strip().strip("'\"")]
        c = meta(cid)
        rodando = vivo(c.get("pid"))
        s = stats.get(cid, {})
        lista.append({"id": cid, "nomes": nomes, "nome": nomes[0] if nomes else cid[:12],
                      "imagem": imagem, "modo": modo, "protegido": prot == "P",
                      "rodando": rodando, "pid": c.get("pid") if rodando else None,
                      "inicio": c.get("inicio") if rodando else None,
                      "ultimo_inicio": c.get("inicio"),
                      "autostart": c.get("autostart", False), "restart": c.get("restart", "no"),
                      "config": c.get("config", {}), "cpu": s.get("cpu", 0), "mem": s.get("mem", 0),
                      "saida": c.get("saida")})
    return lista


def vivo(pid):
    if not pid:
        return False
    try:
        os.kill(pid, 0)
    except OSError:
        return False
    try:
        with open(f"/proc/{pid}/stat") as f:
            return f.read().split(")")[-1].split()[0] != "Z"
    except OSError:
        return True


def montar_run(cid, cfg):
    a = ["run", "--nobanner"]
    for e in cfg.get("env", []):
        if e.strip():
            a.append("--env=" + e.strip())
    for v in cfg.get("volumes", []):
        if v.strip():
            a.append("--volume=" + v.strip())
    for p in cfg.get("portas", []):
        if p.strip():
            a.append("--publish=" + p.strip())
    if cfg.get("workdir"):
        a.append("--workdir=" + cfg["workdir"])
    if cfg.get("user"):
        a.append("--user=" + cfg["user"])
    if cfg.get("entrypoint"):
        a.append("--entrypoint=" + cfg["entrypoint"])
    if cfg.get("hostenv"):
        a.append("--hostenv")
    a.append(cid)
    if cfg.get("comando"):
        a += shlex.split(cfg["comando"])
    return a


def iniciar(cid, pelo_usuario=True):
    c = meta(cid)
    if vivo(c.get("pid")):
        return True, "já está rodando"
    args = montar_run(cid, c.get("config", {}))
    log = open(os.path.join(LOGS, cid + ".log"), "ab")
    log.write(f"\n===== {time.strftime('%Y-%m-%d %H:%M:%S')} iniciando =====\n".encode())
    log.flush()
    if FAKE:
        cmd = ["sh", "-c", "while true; do date; echo 'container de demonstração'; sleep 2; done"]
    else:
        cmd = [UD, "--allow-root", *args]
    p = subprocess.Popen(cmd, stdout=log, stderr=subprocess.STDOUT, stdin=subprocess.DEVNULL,
                         start_new_session=True)
    with trava:
        c["pid"], c["inicio"], c["saida"] = p.pid, time.time(), None
        if pelo_usuario:
            c["parado_pelo_usuario"] = False
    salvar()
    threading.Thread(target=esperar, args=(cid, p), daemon=True).start()
    return True, "iniciado"


def esperar(cid, p):
    rc = p.wait()
    c = meta(cid)
    with trava:
        if c.get("pid") != p.pid:
            return
        c["pid"], c["saida"] = None, rc
        c["fim"] = time.time()
    with open(os.path.join(LOGS, cid + ".log"), "ab") as log:
        log.write(f"===== {time.strftime('%Y-%m-%d %H:%M:%S')} saiu com código {rc} =====\n".encode())
    salvar()
    pol = c.get("restart", "no")
    if not c.get("parado_pelo_usuario") and (pol == "always" or (pol == "on-failure" and rc != 0)):
        time.sleep(3)
        if not meta(cid).get("parado_pelo_usuario"):
            iniciar(cid, pelo_usuario=False)


def parar(cid):
    c = meta(cid)
    with trava:
        c["parado_pelo_usuario"] = True
    pid = c.get("pid")
    if not vivo(pid):
        with trava:
            c["pid"] = None
        salvar()
        return True, "já estava parado"
    for sig, espera in ((signal.SIGTERM, 8), (signal.SIGKILL, 3)):
        try:
            os.killpg(pid, sig)
        except OSError:
            pass
        for _ in range(espera * 10):
            if not vivo(pid):
                break
            time.sleep(0.1)
        if not vivo(pid):
            break
    salvar()
    return True, "parado"


def ler_log(cid, linhas=400):
    p = os.path.join(LOGS, cid + ".log")
    if not os.path.exists(p):
        return ""
    with open(p, "rb") as f:
        f.seek(0, 2)
        tam = f.tell()
        f.seek(max(0, tam - 200_000))
        txt = f.read().decode("utf-8", "replace")
    return "\n".join(txt.splitlines()[-linhas:])


# ---------------------------------------------------------------- stats (cpu/mem)
def coletor():
    anterior = {}
    hz = os.sysconf("SC_CLK_TCK") if hasattr(os, "sysconf") else 100
    pag = os.sysconf("SC_PAGE_SIZE") if hasattr(os, "sysconf") else 4096
    while True:
        try:
            grupos = {}
            with trava:
                for cid, c in estado["containers"].items():
                    if vivo(c.get("pid")):
                        grupos[c["pid"]] = cid
            soma = {cid: [0, 0] for cid in grupos.values()}
            if grupos and os.path.isdir("/proc"):
                for d in os.listdir("/proc"):
                    if not d.isdigit():
                        continue
                    try:
                        with open(f"/proc/{d}/stat") as f:
                            campos = f.read().rsplit(")", 1)[1].split()
                        sess = int(campos[3])          # sid
                        pgrp = int(campos[2])
                        cid = grupos.get(sess) or grupos.get(pgrp)
                        if cid:
                            soma[cid][0] += int(campos[11]) + int(campos[12])
                            soma[cid][1] += int(campos[21]) * pag
                    except (OSError, IndexError, ValueError):
                        pass
            agora = time.time()
            for cid, (ticks, rss) in soma.items():
                t0, a0 = anterior.get(cid, (ticks, agora))
                dt = max(agora - a0, 0.001)
                cpu = max(0.0, (ticks - t0) / hz / dt * 100)
                stats[cid] = {"cpu": round(cpu, 1), "mem": rss}
                anterior[cid] = (ticks, agora)
            for cid in list(stats):
                if cid not in soma:
                    stats.pop(cid, None)
        except Exception:
            pass
        time.sleep(2)


# ---------------------------------------------------------------- jobs (pull etc.)
def job(tipo, alvo, args):
    jid = uuid.uuid4().hex[:8]
    j = {"id": jid, "tipo": tipo, "alvo": alvo, "log": "", "fim": False, "ok": None, "inicio": time.time()}
    jobs[jid] = j

    def rodar():
        if FAKE:
            for i in range(5):
                j["log"] += f"baixando camada {i+1}/5...\n"
                time.sleep(0.6)
            FAKE_IMGS.add(alvo if ":" in alvo else alvo + ":latest")
            j["fim"], j["ok"] = True, True
            return
        p = subprocess.Popen([UD, "--allow-root", *args], stdout=subprocess.PIPE,
                             stderr=subprocess.STDOUT, text=True)
        for linha in p.stdout:
            j["log"] += linha
            if len(j["log"]) > 50_000:
                j["log"] = j["log"][-40_000:]
        j["fim"], j["ok"] = True, p.wait() == 0
    threading.Thread(target=rodar, daemon=True).start()
    return jid


# ---------------------------------------------------------------- sistema
# Tamanho do udocker em disco: percorrer tudo leva dezenas de segundos no proot e trava os containers,
# então é medido em segundo plano, uma vez por hora, e a tela lê o último valor.
tamanho_udocker = 0


def medir_disco():
    global tamanho_udocker
    time.sleep(300)       # deixa os containers subirem primeiro
    while True:
        try:
            d = raiz_udocker()
            tamanho_udocker = tamanho_dir(d) if os.path.isdir(d) else 0
        except Exception:
            pass
        time.sleep(3600)


def info_sistema():
    d = raiz_udocker()
    uso = shutil.disk_usage(d if os.path.isdir(d) else "/")
    rc, ver = ud("version")
    mem_total = mem_livre = 0
    try:
        with open("/proc/meminfo") as f:
            for l in f:
                if l.startswith("MemTotal"):
                    mem_total = int(l.split()[1]) * 1024
                elif l.startswith("MemAvailable"):
                    mem_livre = int(l.split()[1]) * 1024
    except OSError:
        pass
    try:
        carga = os.getloadavg()
    except OSError:
        carga = (0, 0, 0)
    return {"versao": ver.strip().splitlines()[0] if ver.strip() else "?",
            "disco_total": uso.total, "disco_livre": uso.free,
            "udocker_tam": tamanho_udocker,
            "mem_total": mem_total, "mem_livre": mem_livre, "carga": carga,
            "cpus": os.cpu_count(), "host": HOST, "porta": PORT}


# ---------------------------------------------------------------- modo demonstração
FAKE_IMGS = {"alpine:latest", "nginx:alpine", "python:3.12-slim"}
FAKE_CTS = {"9f1c2b7e-1111-4a2b-9c3d-000000000001": ("web", "nginx:alpine"),
            "9f1c2b7e-2222-4a2b-9c3d-000000000002": ("teste", "alpine:latest")}


def fake_ud(a):
    if a[0] == "images":
        return 0, "REPOSITORIES\n" + "\n".join(f"{i}    ." for i in sorted(FAKE_IMGS))
    if a[0] == "ps":
        linhas = ["CONTAINER ID                         P M NAMES              IMAGE"]
        for cid, (n, im) in FAKE_CTS.items():
            linhas.append(f"{cid} . P2 ['{n}']       {im}")
        return 0, "\n".join(linhas)
    if a[0] == "create":
        nome = next((x.split("=", 1)[1] for x in a if x.startswith("--name=")), "novo")
        cid = str(uuid.uuid4())
        FAKE_CTS[cid] = (nome, a[-1])
        return 0, cid
    if a[0] == "rm":
        FAKE_CTS.pop(a[-1], None)
        return 0, ""
    if a[0] == "rmi":
        FAKE_IMGS.discard(a[-1])
        return 0, ""
    if a[0] == "search":
        return 0, "NAME  OFFICIAL  DESCRIPTION\nalpine  [OK]  A minimal Docker image\nnginx  [OK]  Official build of Nginx\nredis  [OK]  Redis key-value store"
    if a[0] == "version":
        return 0, "version: 1.3.17 (demonstração)"
    if a[0] == "inspect":
        return 0, json.dumps({"config": {"Cmd": ["/bin/sh"], "Env": ["PATH=/usr/bin"]}}, indent=1)
    return 0, "ok"


# ---------------------------------------------------------------- HTTP
class H(BaseHTTPRequestHandler):
    server_version = "PainelUdocker/1.0"

    def log_message(self, *a):
        pass

    def resp(self, obj, cod=200, tipo="application/json"):
        corpo = obj if isinstance(obj, bytes) else json.dumps(obj).encode()
        self.send_response(cod)
        self.send_header("Content-Type", tipo + "; charset=utf-8")
        self.send_header("Content-Length", str(len(corpo)))
        self.send_header("Cache-Control", "no-store")
        self.end_headers()
        self.wfile.write(corpo)

    def corpo(self):
        n = int(self.headers.get("Content-Length") or 0)
        if not n:
            return {}
        return json.loads(self.rfile.read(n) or b"{}")

    def do_GET(self):
        u = urlparse(self.path)
        q = parse_qs(u.query)
        if u.path in ("/", "/index.html"):
            with open(os.path.join(AQUI, "index.html"), "rb") as f:
                return self.resp(f.read(), tipo="text/html")
        estaticos = {"/manifest.json": "application/manifest+json", "/sw.js": "text/javascript",
                     "/icon-192.png": "image/png", "/icon-512.png": "image/png",
                     "/icon-maskable.png": "image/png", "/apple-touch-icon.png": "image/png",
                     "/favicon.ico": "image/png"}
        if u.path in estaticos:
            arq = "icon-192.png" if u.path == "/favicon.ico" else u.path.lstrip("/")
            with open(os.path.join(AQUI, arq), "rb") as f:
                dados = f.read()
            self.send_response(200)
            self.send_header("Content-Type", estaticos[u.path])
            self.send_header("Content-Length", str(len(dados)))
            self.send_header("Cache-Control", "no-cache")
            if u.path == "/sw.js":
                self.send_header("Service-Worker-Allowed", "/")
            self.end_headers()
            return self.wfile.write(dados)
        if u.path == "/api/containers":
            return self.resp(listar_containers())
        if u.path == "/api/imagens":
            return self.resp(listar_imagens())
        if u.path == "/api/sistema":
            return self.resp(info_sistema())
        if u.path == "/api/logs":
            return self.resp({"log": ler_log(q["id"][0], int(q.get("n", ["400"])[0]))})
        if u.path == "/api/inspect":
            rc, out = ud("inspect", q["alvo"][0])
            return self.resp({"ok": rc == 0, "saida": out})
        if u.path == "/api/busca":
            rc, out = ud("search", "-a", q["q"][0], timeout=60)
            res = []
            for l in out.splitlines():
                p = l.split(None, 2)
                if not p or p[0] in ("NAME", "Error:") or "/" in p[0] and p[0].startswith("http"):
                    continue
                res.append({"nome": p[0], "oficial": len(p) > 1 and "OK" in p[1],
                            "descricao": (p[2] if len(p) > 2 else (p[1] if len(p) > 1 and "OK" not in p[1] else ""))})
            return self.resp({"ok": rc == 0, "itens": res[:60], "bruto": out[-2000:]})
        if u.path == "/api/jobs":
            return self.resp(sorted(jobs.values(), key=lambda j: -j["inicio"])[:20])
        return self.resp({"erro": "não encontrado"}, 404)

    def do_POST(self):
        u = urlparse(self.path)
        try:
            d = self.corpo()
        except Exception:
            return self.resp({"erro": "json inválido"}, 400)
        a = u.path.removeprefix("/api/")

        if a == "pull":
            img = d["imagem"].strip()
            return self.resp({"job": job("pull", img, ["pull", img])})
        if a == "rmi":
            rc, out = ud("rmi", d["imagem"])
            return self.resp({"ok": rc == 0, "saida": out})
        if a == "criar":
            cfg = d.get("config", {})
            args = ["create"]
            if d.get("nome"):
                args.append("--name=" + d["nome"].strip())
            args.append(d["imagem"])
            rc, out = ud(*args, timeout=900)
            cid = out.strip().splitlines()[-1].strip() if out.strip() else ""
            if rc != 0 or not re.match(r"^[0-9a-f-]{20,}$", cid):
                return self.resp({"ok": False, "saida": out})
            if d.get("modo"):
                ud("setup", "--execmode=" + d["modo"], cid)
            c = meta(cid)
            with trava:
                c["config"] = cfg
                c["autostart"] = bool(d.get("autostart"))
                c["restart"] = d.get("restart", "no")
            salvar()
            if d.get("iniciar"):
                iniciar(cid)
            return self.resp({"ok": True, "id": cid, "saida": out})
        if a in ("iniciar", "parar", "reiniciar"):
            cid = d["id"]
            if a in ("parar", "reiniciar"):
                parar(cid)
            if a in ("iniciar", "reiniciar"):
                ok, msg = iniciar(cid)
                return self.resp({"ok": ok, "saida": msg})
            return self.resp({"ok": True})
        if a == "remover":
            cid = d["id"]
            parar(cid)
            rc, out = ud("rm", cid)
            if rc == 0:
                with trava:
                    estado["containers"].pop(cid, None)
                salvar()
                try:
                    os.remove(os.path.join(LOGS, cid + ".log"))
                except OSError:
                    pass
            return self.resp({"ok": rc == 0, "saida": out})
        if a == "config":
            c = meta(d["id"])
            with trava:
                for k in ("autostart", "restart", "config"):
                    if k in d:
                        c[k] = d[k]
            salvar()
            return self.resp({"ok": True})
        if a == "renomear":
            cid, novo = d["id"], d["nome"].strip()
            for velho in d.get("antigos", []):
                ud("rmname", velho)
            rc, out = ud("name", cid, novo)
            return self.resp({"ok": rc == 0, "saida": out})
        if a == "modo":
            rc, out = ud("setup", "--execmode=" + d["modo"], d["id"])
            return self.resp({"ok": rc == 0, "saida": out})
        if a == "exec":
            # roda um comando avulso no mesmo sistema de arquivos do container
            cfg = dict(meta(d["id"]).get("config", {}))
            cfg["comando"] = "/bin/sh -c " + shlex.quote(d["comando"] + " 2>&1")
            cfg["entrypoint"] = ""
            if FAKE:
                return self.resp({"ok": True, "saida": f"$ {d['comando']}\n(demonstração)"})
            args = montar_run(d["id"], cfg)
            args.insert(2, "--entrypoint=")
            rc, out = ud(*args, timeout=120)
            return self.resp({"ok": rc == 0, "saida": out})
        if a == "limpar_logs":
            open(os.path.join(LOGS, d["id"] + ".log"), "w").close()
            return self.resp({"ok": True})
        return self.resp({"erro": "ação desconhecida"}, 404)


class Adotado:
    """Container que já rodava quando o painel (re)iniciou: não é filho dele, então espera olhando o PID."""
    def __init__(self, pid):
        self.pid = pid

    def wait(self):
        while vivo(self.pid):
            time.sleep(3)
        return -1


def autostart():
    time.sleep(2)
    with trava:
        adotados = [(cid, c["pid"]) for cid, c in estado["containers"].items() if vivo(c.get("pid"))]
    for cid, pid in adotados:
        threading.Thread(target=esperar, args=(cid, Adotado(pid)), daemon=True).start()
    for c in listar_containers():
        m = meta(c["id"])
        if m.get("autostart") and not c["rodando"]:
            iniciar(c["id"], pelo_usuario=False)


if __name__ == "__main__":
    carregar()
    with trava:          # PIDs de antes do reboot não valem mais
        for c in estado["containers"].values():
            if not vivo(c.get("pid")):
                c["pid"] = None
    threading.Thread(target=coletor, daemon=True).start()
    threading.Thread(target=medir_disco, daemon=True).start()
    threading.Thread(target=autostart, daemon=True).start()
    srv = ThreadingHTTPServer((HOST, PORT), H)
    print(f"Painel udocker em http://{HOST}:{PORT}", flush=True)
    srv.serve_forever()
