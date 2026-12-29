"""mitmproxy addon: the only way out of the workshops.

Runs in the VM, outside every workshop, as its own user. Each project has a
password and a list of sites, each "leggi" (GET and HEAD) or "invia" (any
method). Anything else waits for the user's answer while the app is listening,
and is refused when it is not. Nothing is contacted before that.
"""
import asyncio, json, os, re, secrets, time
from base64 import b64decode, b64encode
from hmac import compare_digest

from mitmproxy import ctx, http

HOME = os.environ.get("DS4_STATE", "/var/lib/ds4-proxy")
SOCKET = os.environ.get("DS4_SOCKET", "/run/ds4-proxy/controllo.sock")
RANK = {"leggi": 1, "invia": 2}
DEFAULT = ["ports.ubuntu.com", "archive.ubuntu.com", "security.ubuntu.com",
           "pypi.org", "files.pythonhosted.org", "registry.npmjs.org"]
PROJECT = re.compile(r"[a-z0-9][a-z0-9-]{0,39}")
HOST = re.compile(r"(?=.{4,253}$)([a-z0-9_]([a-z0-9_-]{0,61}[a-z0-9])?\.)+[a-z][a-z0-9-]*[a-z0-9]")
LOCAL = (".local", ".localhost", ".internal", ".lan", ".home", ".wp", ".arpa", ".test", ".onion")
READ_LIMIT = 4096   # address and headers together, so that a GET cannot carry much out
WAIT = 300
KEY_HEADER = re.compile(r"auth|key|token|secret", re.I)
QUESTIONS = 5      # for one command, so that it cannot tire the user into a yes


def clean(host):
    """A public host name, or None."""
    h = (host or "").lower().rstrip(".")
    return h if HOST.fullmatch(h) and not h.endswith(LOCAL) else None


class Guardian:
    def __init__(self):
        self.path = os.path.join(HOME, "progetti.json")
        try:
            with open(self.path) as f: self.projects = json.load(f)
        except FileNotFoundError: self.projects = {}
        self.who, self.passed = {}, {}
        self.once, self.no, self.waiting, self.listeners, self.asked, self.commands, self.keys = {}, {}, {}, {}, {}, {}, {}

    def save(self):
        t = self.path + ".new"
        with open(os.open(t, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600), "w") as f:
            json.dump(self.projects, f); f.flush(); os.fsync(f.fileno())
        os.replace(t, self.path)

    # Who is asking

    def project(self, flow):
        c = flow.client_conn.id
        if c not in self.who:
            try: name, word = b64decode(flow.request.headers["proxy-authorization"].split()[1]).decode().split(":", 1)
            except Exception: return None
            p = self.projects.get(name)
            if not p or not compare_digest(p["word"].encode(), word.encode()): return None
            self.who[c] = name
        return self.who[c]

    def http_connect(self, flow):
        if not self.project(flow):
            flow.response = http.Response.make(407, b"", {"Proxy-Authenticate": 'Basic realm="ds4"'})

    def client_disconnected(self, client):
        self.who.pop(client.id, None); self.passed.pop(client.id, None)

    # What it may do

    def allowed(self, project, host, level):
        have = max(RANK.get(self.projects[project]["siti"].get(host), 0), RANK.get(self.once.get(project, {}).get(host), 0))
        return have >= RANK[level]

    async def permission(self, project, host, level, method, path):
        if self.allowed(project, host, level): return "consentito"
        if (host, level) in self.no.get(project, ()): return "negato"
        if project not in self.listeners: return "nessuna risposta"
        key = (project, host, level)
        if key not in self.waiting:
            if self.asked.get(project, 0) >= QUESTIONS: return "troppe domande"
            self.asked[project] = self.asked.get(project, 0) + 1
            self.waiting[key] = asyncio.get_running_loop().create_future()
            self.tell(project, {"host": host, "level": level, "method": method, "path": path[:500]})
        try: await asyncio.wait_for(asyncio.shield(self.waiting[key]), WAIT)
        except asyncio.TimeoutError:
            self.settle(key)
            self.tell(project, {"expired": host, "level": level})
        return "consentito" if self.allowed(project, host, level) else "negato" if (host, level) in self.no.get(project, ()) else "nessuna risposta"

    def settle(self, key):
        f = self.waiting.pop(key, None)
        if f and not f.done(): f.set_result(None)

    def tell(self, project, o):
        w = self.listeners.get(project)
        if w: w.write(json.dumps(o).encode() + b"\n")

    async def requestheaders(self, flow):
        r = flow.request
        project = self.project(flow)
        if not project:
            flow.response = http.Response.make(407, b"", {"Proxy-Authenticate": 'Basic realm="ds4"'}); return
        r.headers.pop("proxy-authorization", None); r.headers.pop("proxy-connection", None)
        host, level = clean(r.host), "leggi" if r.method in ("GET", "HEAD") else "invia"
        flow.metadata.update(project=project, comando=self.commands.get(project), host=host or r.host, level=level, path=r.path)
        named = [clean(h.rsplit(":", 1)[0] if re.search(r":\d+$", h) else h) for h in r.headers.get_all("host")]
        why = None
        if not host: why = "indirizzo non pubblico"
        elif (r.scheme, r.port) not in (("https", 443), ("http", 80)): why = "porta non consentita"
        elif any(n != host for n in named) or len(named) > 1 or (r.scheme == "https" and clean(flow.client_conn.sni) != host): why = "nomi del sito diversi"
        elif "upgrade" in r.headers or any("method" in k.lower() and "override" in k.lower() for k in r.headers): why = "richiesta non consentita"
        elif level == "leggi" and ("transfer-encoding" in r.headers or r.headers.get("content-length", "0").strip() != "0"): why = "lettura con dati da inviare"
        if not why:
            answer = await self.permission(project, host, level, r.method, r.path)
            if answer != "consentito": why = answer
            # Sending is a wider permission, so the size matters only without it.
            elif not self.allowed(project, host, "invia") and len(r.path) + sum(len(k) + len(v) for k, v in r.headers.fields) > READ_LIMIT:
                why = "indirizzo troppo lungo per una lettura"
        if why:
            flow.metadata["why"] = why
            flow.response = http.Response.make(403, (
                f"Blocked by DS4 Chat ({why}): {r.method} {host or 'this address'}. Only the user can allow a site"
                f"{' to receive data' if level == 'invia' else ''}, in the app. Do not look for a way around it.\n").encode(),
                {"Content-Type": "text/plain; charset=utf-8", "Connection": "close"})
            self.log(flow)
            return
        self.fill(flow)
        self.passed.setdefault(flow.client_conn.id, set()).add((host, r.port))
        r.stream = level == "invia"

    def fill(self, flow):
        """Puts the real keys in place of what stands for them: only in the
        headers made for that, encrypted, and to the site of each key."""
        m, r, used = flow.metadata, flow.request, []
        for k in self.keys.get(m["project"], []) if r.scheme == "https" else []:
            if k["host"] != m["host"]: continue
            fake, real = k["segnaposto"].encode(), k["valore"].encode()
            fields = []
            for name, value in r.headers.fields:
                if KEY_HEADER.search(name.decode("latin1")):
                    if fake in value: value = value.replace(fake, real); used.append(real)
                    elif value[:6].lower() == b"basic ":
                        try: plain = b64decode(value[6:])
                        except ValueError: plain = b""
                        if fake in plain:
                            coded = b64encode(plain.replace(fake, real))
                            value = b"Basic " + coded; used += [real, coded]
                fields.append((name, value))
            r.headers.fields = tuple(fields)
        if used:
            # A compressed or partial answer could carry the key unrecognized.
            r.headers["accept-encoding"] = "identity"
            for h in ("range", "if-range"): r.headers.pop(h, None)
            m["used"] = sorted(set(used), key=len, reverse=True)

    def mask(self, used):
        """Hides keys that a site repeats in its answer. Same length, so that
        the declared size stays true."""
        keep, tail = max(map(len, used)) - 1, b""
        def f(chunk):
            nonlocal tail
            d = tail + chunk
            for s in used: d = d.replace(s, b"*" * len(s))
            cut = len(d) if not chunk else max(0, len(d) - keep)
            tail = d[cut:]
            return [d[:cut]] if cut else []
        return f

    def server_connect(self, data):
        """A second lock: no connection without a request that has passed."""
        a = data.server.address
        if not a or (clean(a[0]), a[1]) not in self.passed.get(data.client.id, ()): data.server.error = "non consentito"

    def responseheaders(self, flow):
        if "why" in flow.metadata: return
        used = flow.metadata.get("used")
        if used:
            def hide(v):
                for s in used: v = v.replace(s, b"*" * len(s))
                return v
            coding = flow.response.headers.get("content-encoding", "identity").strip().lower()
            if coding not in ("", "identity"):
                text = b"DS4: risposta compressa, non mostrata per proteggere la chiave\n"
                flow.response.status_code, flow.response.reason = 502, "Bad Gateway"
                flow.response.headers = http.Headers(content_type="text/plain; charset=utf-8")
                flow.response.stream = lambda chunk: [] if chunk else [text]
                return
            flow.response.headers.fields = tuple((hide(k), hide(v)) for k, v in flow.response.headers.fields)
        flow.response.stream = self.mask(used) if used else True

    def tcp_start(self, flow): flow.kill()

    # What happened

    def response(self, flow):
        if "why" not in flow.metadata: self.log(flow, flow.response.status_code)

    def error(self, flow):
        if "why" not in flow.metadata: self.log(flow, 0)

    def log(self, flow, status=None):
        m = flow.metadata
        if "project" not in m: return
        p = os.path.join(HOME, "registro", m["project"] + ".jsonl")
        os.makedirs(os.path.dirname(p), mode=0o700, exist_ok=True)
        if os.path.exists(p) and os.path.getsize(p) > 5 << 20: os.replace(p, p + ".1")
        with open(p, "a") as f:
            f.write(json.dumps({"t": round(time.time(), 1), "host": m["host"], "method": flow.request.method, "path": m["path"][:500],
                                "esito": m.get("why", "consentito"), "status": status, "comando": m["comando"]}) + "\n")

    def recent(self, name, most=400):
        try:
            with open(os.path.join(HOME, "registro", name + ".jsonl"), "rb") as f:
                f.seek(max(0, os.path.getsize(f.name) - (1 << 20)))
                rows = f.read().split(b"\n")
        except FileNotFoundError: return []
        out = []
        for r in rows[-most - 1:]:
            try: out.append(json.loads(r))
            except ValueError: pass
        return out

    # The app, through a socket that only root can open

    async def running(self):
        if os.path.exists(SOCKET): os.unlink(SOCKET)
        self.server = await asyncio.start_unix_server(self.control, SOCKET)
        os.chmod(SOCKET, 0o600)

    async def control(self, reader, writer):
        try:
            o = json.loads(await reader.readline())
            name = o["project"]
            if not PROJECT.fullmatch(name): raise ValueError("project")
            if o["op"] == "parola":
                p = self.projects.setdefault(name, {"word": secrets.token_hex(24), "siti": {h: "leggi" for h in DEFAULT}})
                self.save(); out = {"word": p["word"]}
            elif name not in self.projects: raise ValueError("unknown project")
            elif o["op"] == "ascolta": await self.listen(name, reader, writer, o); return
            elif o["op"] == "registro": out = {"voci": self.recent(name)}
            else: out = self.command(name, o)
            writer.write(json.dumps(out).encode() + b"\n"); await writer.drain()
        except (ValueError, KeyError, TypeError) as e:
            writer.write(json.dumps({"error": str(e)}).encode() + b"\n")
        except ConnectionError: pass
        finally: writer.close()

    def command(self, name, o):
        sites = self.projects[name]["siti"]
        if o["op"] == "imposta":
            host, level = clean(o["host"]), o["level"]
            if not host or level not in (None, *RANK): raise ValueError("host")
            if level: sites[host] = level
            else: sites.pop(host, None); self.once.get(name, {}).pop(host, None)
            self.save()
        elif o["op"] == "rispondi":
            host, level, choice = clean(o["host"]), o["level"], o["choice"]
            if not host or level not in RANK or choice not in ("no", "ora", "sempre"): raise ValueError("choice")
            if choice == "no": self.no.setdefault(name, set()).add((host, level))
            elif choice == "ora": self.once.setdefault(name, {})[host] = level
            else: sites[host] = level; self.save()
            for l in RANK:
                if self.allowed(name, host, l) or l == level: self.settle((name, host, l))
        elif o["op"] != "elenco": raise ValueError("op")
        return {"siti": sites}

    async def listen(self, name, reader, writer, o):
        """One command: "once" and "no" last until the app stops listening."""
        self.listeners[name] = writer
        self.asked[name] = 0
        self.commands[name] = str(o.get("comando", ""))[:64]
        self.keys[name] = [k for k in o.get("chiavi", []) if clean(k["host"]) == k["host"] and len(k["segnaposto"]) > 30 and re.fullmatch(r"[!-~]{8,4096}", k["valore"])]
        self.once.pop(name, None); self.no.pop(name, None)
        writer.write(b'{"pronto": true}\n')
        try: await reader.read()
        finally:
            if self.listeners.get(name) is writer:
                del self.listeners[name], self.commands[name], self.keys[name]
                self.once.pop(name, None); self.no.pop(name, None)
                for k in [k for k in self.waiting if k[0] == name]: self.settle(k)


addons = [Guardian()]
