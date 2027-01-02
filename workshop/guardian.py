"""mitmproxy addon: the only way out of the workshops.

Runs in the VM, outside every workshop, as its own user. Each project has a
password and a list of sites, each "read" (GET and HEAD) or "send" (any
method). The subsites of a site can be read too, unless the user says no. Anything else waits for the user's answer while the app is listening,
and is refused when it is not. Nothing is contacted before that.

The user can widen the web of one project: "read" lets it read every public
site, "open" also send to every one. Even then only public sites, on the ordinary
ports of the web, can be reached, and everything is logged.

The agent's browser says that it is one, by adding "+browser" to the name of the
project. It can reach nothing that the other commands cannot, so there is nothing to
gain by lying. Only a page that opens in it can ask the user, never the parts of a page.

Two lists hold for every project and every choice: the sites the user has blocked, and a
public list of dangerous sites, downloaded here so that nobody learns what is visited.
"""
import asyncio, json, os, re, secrets, time, urllib.request
from base64 import b64decode, b64encode
from hmac import compare_digest

from mitmproxy import ctx, http
try: from publicsuffix2 import get_sld   # comes with mitmproxy
except ImportError: get_sld = None

HOME = os.environ.get("DS4_STATE", "/var/lib/ds4-proxy")
SOCKET = os.environ.get("DS4_SOCKET", "/run/ds4-proxy/control.sock")
RANK = {"read": 1, "send": 2}
WEB = ("chosen", "read", "open")
DEFAULT = ["ports.ubuntu.com", "archive.ubuntu.com", "security.ubuntu.com",
           "pypi.org", "files.pythonhosted.org", "registry.npmjs.org"]
PROJECT = re.compile(r"[a-z0-9][a-z0-9-]{0,39}")
HOST = re.compile(r"(?=.{4,253}$)([a-z0-9_]([a-z0-9_-]{0,61}[a-z0-9])?\.)+[a-z][a-z0-9-]*[a-z0-9]")
LOCAL = (".local", ".localhost", ".internal", ".lan", ".home", ".wp", ".arpa", ".test", ".onion")
READ_LIMIT = 4096   # address and headers together, so that a GET cannot carry much out
WAIT = 300
REFUSALS_A_MINUTE = 60
# The places where its author publishes the list, tried in order: one can disappear, as GitHub did in December 2026.
LISTS = (
    "https://gitlab.com/hagezi/mirror/-/raw/main/dns-blocklists/wildcard/tif.medium-onlydomains.txt",
    "https://hagezi-mirror.dnsbunker.org/wildcard/tif.medium-onlydomains.txt",
    "https://raw.githubusercontent.com/hagezi/dns-blocklists/main/wildcard/tif.medium-onlydomains.txt",
)
LIST_AGE = 8 * 3600
BROWSER = "+browser"
PAGES_LAST = 2 * 3600   # without the browser asking anything
QUESTIONS = 5      # for one command, so that it cannot tire the user into a yes


def clean(host):
    """A public host name, or None."""
    h = (host or "").lower().rstrip(".")
    return h if HOST.fullmatch(h) and not h.endswith(LOCAL) else None


def owner(host):
    """The part of a name that one owner registers: example.co.uk, but also
    someone.github.io, because anybody can open a site under github.io."""
    try: return get_sld(host, strict=True)
    except Exception: return None


def widens(site):
    """Whether everything under this site belongs to who owns the site."""
    o = owner(site)
    return bool(o) and site not in DEFAULT and owner("x." + site) == o


def lines(text):
    """The names of a list, or nothing if it does not look like one."""
    names = {l for l in text.split("\n") if l and l[0] != "#" and "." in l and " " not in l}
    return names if len(names) > 50_000 else set()


def covering(host, names):
    """The entry of a list that covers this host: itself or a parent."""
    parts = host.split(".")
    return next((n for i in range(len(parts) - 1) if (n := ".".join(parts[i:])) in names), None)


class Guardian:
    def __init__(self):
        self.path = os.path.join(HOME, "projects.json")
        try:
            with open(self.path) as f: self.projects = json.load(f)
        except FileNotFoundError: self.projects = {}
        self.blockedpath, self.listpath = os.path.join(HOME, "blocked.json"), os.path.join(HOME, "dangerous.txt")
        try:
            with open(self.blockedpath) as f: self.mine = set(json.load(f))
        except FileNotFoundError: self.mine = set()
        self.dangerous, self.updated = set(), 0
        self.read_list()
        self.who, self.passed, self.browsers = {}, {}, set()
        # Sites whose pages the user opened: until the browser goes off, or for one command.
        self.opened, self.now, self.used, self.parts = {}, {}, {}, {}
        self.refusals = {}
        self.on = set()   # projects whose browser is on, as the app says and not the workshop
        self.once, self.no, self.waiting, self.listeners, self.asked, self.commands, self.keys = {}, {}, {}, {}, {}, {}, {}

    def save(self): self.write(self.path, json.dumps(self.projects))

    def write(self, path, text):
        t = path + ".new"
        with open(os.open(t, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600), "w") as f:
            f.write(text); f.flush(); os.fsync(f.fileno())
        os.replace(t, path)

    # What no project may reach

    def read_list(self):
        try:
            with open(self.listpath) as f: names = lines(f.read())
            if names: self.dangerous, self.updated = names, os.path.getmtime(self.listpath)
        except (OSError, ValueError): pass

    def download(self):
        for place in LISTS:
            try:
                with urllib.request.urlopen(place, timeout=60) as r: text = r.read(40 << 20).decode()
            except Exception: continue
            if lines(text): return self.write(self.listpath, text)
        raise ValueError("no list")

    async def keep_list(self):
        """An old list is better than none: a failure changes nothing."""
        while True:
            if time.time() - self.updated > LIST_AGE:
                try: await asyncio.to_thread(self.download); self.read_list()
                except Exception: pass
            await asyncio.sleep(900)

    def blocked(self, project, host):
        if covering(host, self.mine): return "blocked by the user"
        if host in DEFAULT or covering(host, set(self.projects[project].get("trusted", ()))): return None
        return "on the list of dangerous sites" if covering(host, self.dangerous) else None

    # Who is asking

    def project(self, flow):
        c = flow.client_conn.id
        if c not in self.who:
            try: name, word = b64decode(flow.request.headers["proxy-authorization"].split()[1]).decode().split(":", 1)
            except Exception: return None
            browser = name.endswith(BROWSER); name = name.removesuffix(BROWSER)
            p = self.projects.get(name)
            if not p or not compare_digest(p["word"].encode(), word.encode()): return None
            self.who[c] = name
            if browser: self.browsers.add(c)
        return self.who[c]

    def http_connect(self, flow):
        if not self.project(flow):
            flow.response = self.password()

    def password(self):
        """Says where the answer ends, or who sends the password only when asked waits for ever."""
        return http.Response.make(407, b"", {"Proxy-Authenticate": 'Basic realm="ds4"', "Content-Length": "0", "Connection": "close"})

    def client_disconnected(self, client):
        self.who.pop(client.id, None); self.passed.pop(client.id, None); self.browsers.discard(client.id)

    # What it may do

    def web(self, project):
        w = self.projects[project].get("web")
        return w if w in WEB else "chosen"

    def allowed(self, project, host, level):
        if self.blocked(project, host): return False
        w = self.web(project)
        if w == "open" or w == "read" and level == "read": return True
        have = max(RANK.get(self.projects[project]["sites"].get(host), 0), RANK.get(self.once.get(project, {}).get(host), 0))
        return have >= RANK[level] or level == "read" and self.under(project, host) or self.visited(project, host, level)

    def visited(self, project, host, level):
        """A page needs its whole site: to read, a yes covers every name of the same owner."""
        o = owner(host)
        old = time.time() - self.used.get(project, 0) > PAGES_LAST
        for yes in ({} if old else self.opened.get(project, {}), self.now.get(project, {})):
            if RANK.get(yes.get(host), 0) >= RANK[level] or level == "read" and o in yes and widens(o): return True
        return False

    def under(self, project, host):
        """A subsite of an allowed site: only to read, and with the same owner."""
        p, o = self.projects[project], owner(host)
        return any(host.endswith("." + s) and widens(s) and owner(s) == o for s in p["sites"] if s not in p.get("exact", ()))

    async def permission(self, project, host, level, method, path, page=False):
        if why := self.blocked(project, host): return why
        if self.allowed(project, host, level): return "allowed"
        whole, full = host, host
        page = page and project in self.on
        # What the user reads in the question is what the yes will cover.
        if page and level == "read" and (o := owner(host)) and widens(o): whole = o
        if (whole, level) in self.no.get(project, ()): return "denied"
        if project not in self.listeners: return "no answer"
        key = (project, whole, level)
        if key not in self.waiting:
            if self.asked.get(project, 0) >= QUESTIONS: return "too many questions"
            self.asked[project] = self.asked.get(project, 0) + 1
            self.waiting[key] = asyncio.get_running_loop().create_future()
            self.tell(project, {"host": whole, "level": level, "method": method, "path": path[:500], **({"page": full} if page else {})})
        try: await asyncio.wait_for(asyncio.shield(self.waiting[key]), WAIT)
        except asyncio.TimeoutError:
            self.settle(key)
            self.tell(project, {"expired": whole, "level": level})
        if why := self.blocked(project, host): return why
        return "allowed" if self.allowed(project, host, level) else "denied" if (whole, level) in self.no.get(project, ()) else "no answer"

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
            flow.response = self.password(); return
        r.headers.pop("proxy-authorization", None); r.headers.pop("proxy-connection", None)
        host, level = clean(r.host), "read" if r.method in ("GET", "HEAD") else "send"
        flow.metadata.update(project=project, command=self.commands.get(project), host=host or r.host, level=level, path=r.path)
        named = [clean(h.rsplit(":", 1)[0] if re.search(r":\d+$", h) else h) for h in r.headers.get_all("host")]
        why = None
        if not host: why = "address not public"
        elif (r.scheme, r.port) not in (("https", 443), ("http", 80)): why = "port not allowed"
        elif any(n != host for n in named) or len(named) > 1 or (r.scheme == "https" and clean(flow.client_conn.sni) != host): why = "site names do not match"
        elif "upgrade" in r.headers or self.web(project) != "open" and any("method" in k.lower() and "override" in k.lower() for k in r.headers): why = "request not allowed"
        elif level == "read" and self.web(project) != "open" and ("transfer-encoding" in r.headers or r.headers.get("content-length", "0").strip() != "0"): why = "read with data to send"
        browser = flow.client_conn.id in self.browsers
        ask = r.headers.pop("ds4-ask", None) if browser else None
        if browser:
            if ask == "end" or time.time() - self.used.get(project, 0) > PAGES_LAST: self.opened.pop(project, None)
            self.used[project] = time.time()
            if ask == "end": self.answer(flow, 200, b"ended\n"); return
        if not why and browser and not ask and r.scheme == "http":
            # Without encryption Chromium does not say what a request is for.
            if level == "read": self.answer(flow, 307, b"", Location=f"https://{host}{r.path}"); return
            why = "not encrypted"
        if not why and ask:
            level = flow.metadata["level"] = "send" if ask == "send" else "read"
            why = await self.permission(project, host, level, "POST" if level == "send" else "GET", "/", True)
            if why == "allowed": self.answer(flow, 200, b"allowed\n"); return
        elif not why and browser and (r.headers.get("sec-fetch-dest") != "document" or "sec-purpose" in r.headers) and not self.allowed(project, host, level):
            why = self.blocked(project, host) or "part of a page"
        if not why:
            answer = await self.permission(project, host, level, r.method, r.path, browser)
            if answer != "allowed": why = answer
            # Sending is a wider permission, so the size matters only without it.
            elif not self.allowed(project, host, "send") and len(r.path) + sum(len(k) + len(v) for k, v in r.headers.fields) > READ_LIMIT:
                why = "address too long for a read"
        if not why: why, keyed = self.fill(flow), True
        else: keyed = False
        if why and keyed:
            flow.metadata["why"] = why
            flow.response = http.Response.make(403, (
                f"Blocked by Dwarfshell ({why}): {r.method} {host}. This key goes only in the header \"{flow.metadata.get('key_header', 'Authorization')}\", "
                "as its whole value or after one word such as Bearer. The user chose that header in the app. Do not look for a way around it.\n").encode(),
                {"Content-Type": "text/plain; charset=utf-8", "Connection": "close", "Ds4-Blocked": "1"})
            self.log(flow)
            return
        if why:
            flow.metadata["why"] = why
            never = host and self.blocked(project, host)
            hint = "Only the user can allow a site"
            if never: hint = "This site is blocked for every project"
            elif browser and why == "address too long for a read": hint = "This is not about a permission. If the address is short, the cookies are too long: stop the browser and start it again. Only the user can allow a site"
            flow.response = http.Response.make(403, (
                f"Blocked by Dwarfshell ({why}): {r.method} {host or 'this address'}. "
                f"{hint}"
                f"{' to receive data' if level == 'send' and not never else ''}, in the app. Do not look for a way around it.\n").encode(),
                {"Content-Type": "text/plain; charset=utf-8", "Connection": "close", "Ds4-Blocked": "1"})
            # A page can ask for the same hundred times: nothing left, so one line is enough.
            seen = self.parts.setdefault(project, set())
            if why != "part of a page" or (host, level) not in seen: self.log(flow)
            if why == "part of a page": seen.add((host, level))
            return
        self.passed.setdefault(flow.client_conn.id, set()).add((host, r.port))
        r.stream = level == "send"

    def answer(self, flow, status, text, **headers):
        """From here, without contacting anybody: so it is not in the log."""
        flow.metadata.pop("project", None)
        flow.response = http.Response.make(status, text, {**headers, "Content-Length": str(len(text))})

    def fill(self, flow):
        """Puts the real keys in place of what stands for them: only in the
        headers made for that, encrypted, and to the site of each key.
        Returns why the request must not leave, if a key would go where it can be kept."""
        m, r, used = flow.metadata, flow.request, []
        keys = [(k["placeholder"].encode(), k["value"].encode(), k.get("header", "Authorization").lower().encode())
                for k in self.keys.get(m["project"], []) if k["host"] == m["host"]] if r.scheme == "https" else []
        if not keys: return None
        def basic(value):
            if value[:6].lower() != b"basic ": return None
            try: return b64decode(value[6:])
            except ValueError: return b""
        fields = []
        for name, value in r.headers.fields:
            plain = basic(value)
            # Only in the header the user chose for the key. Anywhere else the request stops, and says which header it is:
            # a site may keep what it finds in another one, and the agent learns where the key goes.
            held = [(f, v, h) for f, v, h in keys if f in (value if plain is None else plain)]
            for f, v, h in held:
                if h != name.lower(): m["key_header"] = h.decode(); return "a key outside its header"
            mine = [(f, v) for f, v, h in held]
            if mine and plain is not None:
                for f, v in mine: plain = plain.replace(f, v); used.append(v)
                coded = b64encode(plain); value = b"Basic " + coded; used.append(coded)
            elif mine:
                # The whole credential, or a word and the credential: never a piece of a longer text.
                f, v = mine[0]
                if len(mine) > 1 or value.count(f) != 1 or not re.fullmatch(rb"(?:[A-Za-z][\w-]* )?" + re.escape(f), value.strip()):
                    m["key_header"] = name.decode("latin1"); return "a key inside a longer value"
                value = value.replace(f, v); used.append(v)
            fields.append((name, value))
        r.headers.fields = tuple(fields)
        if used:
            # A compressed or partial answer could carry the key unrecognized.
            r.headers["accept-encoding"] = "identity"
            for h in ("range", "if-range"): r.headers.pop(h, None)
            m["used"] = sorted(set(used), key=len, reverse=True)
        return None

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
        if not a or (clean(a[0]), a[1]) not in self.passed.get(data.client.id, ()): data.server.error = "not allowed"

    def responseheaders(self, flow):
        if "why" in flow.metadata: return
        used = flow.metadata.get("used")
        if used:
            def hide(v):
                for s in used: v = v.replace(s, b"*" * len(s))
                return v
            coding = flow.response.headers.get("content-encoding", "identity").strip().lower()
            if coding not in ("", "identity"):
                text = b"DS4: compressed answer, not shown to protect the key\n"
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
        why = m.get("why", "allowed")
        if why != "allowed":
            # A refusal costs nothing to who asks: a stream of them would push out of the log what did leave.
            now = time.time(); start, count = self.refusals.get(m["project"], (now, 0))
            if now - start >= 60: start, count = now, 0
            self.refusals[m["project"]] = (start, count + 1)
            if count > REFUSALS_A_MINUTE: return
            if count == REFUSALS_A_MINUTE: why = "many refused requests"
        p = os.path.join(HOME, "log", m["project"] + ".jsonl")
        os.makedirs(os.path.dirname(p), mode=0o700, exist_ok=True)
        if os.path.exists(p) and os.path.getsize(p) > 5 << 20: os.replace(p, p + ".1")
        with open(p, "a") as f:
            f.write(json.dumps({"t": round(time.time(), 1), "host": m["host"], "method": flow.request.method, "path": m["path"][:500],
                                "outcome": why, "status": status, "command": m["command"]}) + "\n")

    def recent(self, name, most=400):
        try:
            with open(os.path.join(HOME, "log", name + ".jsonl"), "rb") as f:
                f.seek(max(0, os.path.getsize(f.name) - (1 << 20)))
                rows = f.read().split(b"\n")
        except FileNotFoundError: return []
        # What left and what was refused are counted apart, so that refusals cannot hide what left.
        out, left = [], {True: most, False: most // 2}
        for r in reversed(rows):
            try: o = json.loads(r)
            except ValueError: continue
            went = o.get("outcome") == "allowed"
            if left[went]: left[went] -= 1; out.append(o)
        return out[::-1]

    # The app, through a socket that only root can open

    async def running(self):
        if os.path.exists(SOCKET): os.unlink(SOCKET)
        self.keeper = asyncio.create_task(self.keep_list())
        self.server = await asyncio.start_unix_server(self.control, SOCKET)
        os.chmod(SOCKET, 0o600)

    async def control(self, reader, writer):
        try:
            o = json.loads(await reader.readline())
            name = o["project"]
            if not PROJECT.fullmatch(name): raise ValueError("project")
            if o["op"] == "word":
                p = self.projects.setdefault(name, {"word": secrets.token_hex(24), "sites": {h: "read" for h in DEFAULT}})
                self.save(); out = {"word": p["word"]}
            elif name not in self.projects: raise ValueError("unknown project")
            elif o["op"] == "listen": await self.listen(name, reader, writer, o); return
            elif o["op"] == "log": out = {"entries": self.recent(name)}
            else: out = self.command(name, o)
            writer.write(json.dumps(out).encode() + b"\n"); await writer.drain()
        except (ValueError, KeyError, TypeError) as e:
            writer.write(json.dumps({"error": str(e)}).encode() + b"\n")
        except ConnectionError: pass
        finally: writer.close()

    def command(self, name, o):
        sites = self.projects[name]["sites"]
        exact = self.projects[name].setdefault("exact", [])
        if o["op"] == "set":
            host, level = clean(o["host"]), o["level"]
            if not host or level not in (None, *RANK): raise ValueError("host")
            trusted = self.projects[name].setdefault("trusted", [])
            if not level and host in trusted: trusted.remove(host)
            why = level and self.blocked(name, host)
            if why == "on the list of dangerous sites" and o.get("trust") is True: trusted.append(host)
            elif why: return {**self.rules(name), "refused": why}
            if "subsites" in o or not level:
                if host in exact: exact.remove(host)
                if level and o["subsites"] is False: exact.append(host)
            if level: sites[host] = level
            else:
                sites.pop(host, None)
                for yes in (self.once, self.opened, self.now): yes.get(name, {}).pop(host, None)
            self.save()
        elif o["op"] == "answer":
            host, level, choice = clean(o["host"]), o["level"], o["choice"]
            if not host or level not in RANK or choice not in ("no", "once", "page", "always", "block"): raise ValueError("choice")
            if choice == "block": self.block(host, True)
            elif choice == "no": self.no.setdefault(name, set()).add((host, level))
            elif choice in ("once", "page") and o.get("page") is True:
                # Only reading lasts more than one command, and only with the browser on.
                yes = (self.opened if choice == "page" and level == "read" and name in self.on else self.now).setdefault(name, {})
                yes[host] = max(level, yes.get(host, level), key=RANK.get)
                self.used[name] = time.time()
            elif choice in ("once", "page"): self.once.setdefault(name, {})[host] = level
            else: sites[host] = level; self.save()
            for k in [k for k in self.waiting if k[0] == name and (k[1:] == (host, level) or self.allowed(*k))]: self.settle(k)
        elif o["op"] == "block":
            host = clean(o["host"])
            if not host or type(o["on"]) is not bool: raise ValueError("host")
            self.block(host, o["on"])
        elif o["op"] == "closed": self.opened.pop(name, None); self.on.discard(name)   # the browser has gone off
        elif o["op"] == "web":
            if o["web"] not in WEB: raise ValueError("web")
            self.projects[name]["web"] = o["web"]; self.save()
            for k in [k for k in self.waiting if k[0] == name and self.allowed(*k)]: self.settle(k)
        elif o["op"] != "list": raise ValueError("op")
        return self.rules(name)

    def rules(self, name):
        sites, exact = self.projects[name]["sites"], self.projects[name].get("exact", ())
        return {"web": self.web(name), "sites": sites, "subsites": {h: h not in exact for h in sites if widens(h)},
                "blocked": sorted(self.mine), "dangerous": len(self.dangerous), "updated": self.updated}

    def block(self, host, on):
        """For every project, also those that are waiting for an answer."""
        (self.mine.add if on else self.mine.discard)(host)
        self.write(self.blockedpath, json.dumps(sorted(self.mine)))
        for k in [k for k in self.waiting if covering(k[1], self.mine)]: self.settle(k)

    def forget(self, name):
        for d in (self.once, self.no, self.now, self.parts): d.pop(name, None)

    async def listen(self, name, reader, writer, o):
        """One command: "once" and "no" last until the app stops listening."""
        self.listeners[name] = writer
        self.asked[name] = 0
        self.commands[name] = str(o.get("command", ""))[:64]
        self.keys[name] = [k for k in o.get("keys", []) if clean(k["host"]) == k["host"] and len(k["placeholder"]) > 30 and re.fullmatch(r"[!-~]{8,4096}", k["value"])
                           and re.fullmatch(r"[A-Za-z][A-Za-z0-9-]{0,63}", k.get("header", "Authorization"))]
        self.forget(name)
        if o.get("browser") is True: self.on.add(name)
        else: self.on.discard(name); self.opened.pop(name, None)
        writer.write(b'{"ready": true}\n')
        try: await reader.read()
        finally:
            if self.listeners.get(name) is writer:
                del self.listeners[name], self.commands[name], self.keys[name]
                self.forget(name)
                for k in [k for k in self.waiting if k[0] == name]: self.settle(k)


addons = [Guardian()]
