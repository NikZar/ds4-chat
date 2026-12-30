#!/usr/bin/python3 -I
"""The browser of the agent, for the project's own site. Runs inside the workshop.

"browser serve" stays on as a session of the app and drives a Chromium without a
window. The other commands ask it something and print the page as text. It talks
to Chromium through two pipes, so no port is open and nothing has to be installed.
"""
import collections, fcntl, json, os, queue, re, shutil, signal, socket, subprocess, sys, tempfile, threading, time
from urllib.parse import urlsplit

HERE = "/tmp/ds4-browser"
SOCKET = HERE + "/socket"
PROGRAM = os.environ.get("DS4_BROWSER_PROGRAM", "/opt/ds4-browser/chrome-headless-shell")
PAGE = 6000
SIZES = {"desktop": (1280, 800, False), "tablet": (820, 1180, True), "phone": (390, 844, True)}
HELP = """browser open URL        open a page of the project's site, such as http://localhost:3000
browser read [FROM]     the page as text, from a character on
browser click N         click the element [N]
browser type N TEXT     replace what is in the field [N], or choose TEXT in a list
browser key KEY         press Enter, Tab, Escape, Backspace, ArrowDown...
browser back | reload
browser size phone | tablet | desktop
browser errors          what the page wrote in its console and what did not load
browser run SCRIPT      the value of a piece of JavaScript in the page
Every number [N] is good until the next command. It opens only sites on localhost."""


class Trouble(Exception): pass


def is_local(host):
    host = (host or "").rstrip(".").lower()
    return host == "localhost" or host.endswith(".localhost") or host == "::1" or re.fullmatch(r"127(\.\d{1,3}){3}", host) is not None


class Chromium:
    def __init__(self):
        self.profile = tempfile.mkdtemp(prefix="profile.", dir=HERE)
        # Far from 3 and 4, the two numbers that Chromium reads and writes.
        down, up = (tuple(fcntl.fcntl(f, fcntl.F_DUPFD_CLOEXEC, 20) for f in os.pipe()) for _ in range(2))
        width, height, _ = SIZES["desktop"]
        arguments = [PROGRAM, "--remote-debugging-pipe", "--user-data-dir=" + self.profile, "--no-first-run", "--hide-scrollbars", "--mute-audio",
                     "--disable-gpu", "--disable-dev-shm-usage", "--disable-background-networking", "--disable-component-update", "--disable-sync",
                     # Only this computer: no guardian, no names, no addresses.
                     "--no-proxy-server", "--ignore-certificate-errors", "--host-resolver-rules=MAP * ~NOTFOUND , EXCLUDE localhost , EXCLUDE *.localhost , EXCLUDE 127.0.0.1 , EXCLUDE [::1]",
                     "--force-webrtc-ip-handling-policy=disable_non_proxied_udp", f"--window-size={width},{height}", "about:blank"]
        self.process = subprocess.Popen(["bash", "-c", f'exec "$@" 3<&{down[0]} 4>&{up[1]} {down[0]}<&- {up[1]}>&-', "browser", *arguments],
                                        pass_fds=(down[0], up[1]), stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=open(HERE + "/log", "wb"))
        os.close(down[0]); os.close(up[1])
        self.to, self.source = os.fdopen(down[1], "wb", 0), os.fdopen(up[0], "rb", 0)
        self.answers, self.count, self.lock, self.events = {}, 0, threading.Lock(), queue.Queue()
        threading.Thread(target=self.listen, daemon=True).start()

    def listen(self):
        rest = b""
        while d := self.source.read(1 << 16):
            *whole, rest = (rest + d).split(b"\0") if b"\0" in d else [rest + d]
            for m in whole:
                m = json.loads(m)
                if "id" in m:
                    if q := self.answers.pop(m["id"], None): q.put(m)
                else: self.events.put(m)
        for q in list(self.answers.values()): q.put({"error": {"message": "the browser has ended"}})
        self.events.put(None)

    def send(self, method, session=None, wait=15, **values):
        m, q = {"method": method, "params": values}, queue.Queue()
        if session: m["sessionId"] = session
        with self.lock:
            self.count += 1; m["id"] = self.count; self.answers[m["id"]] = q
            try: self.to.write(json.dumps(m).encode() + b"\0")
            except OSError: raise Trouble("the browser has ended")
        if not wait: return None
        try: a = q.get(timeout=wait)
        except queue.Empty: raise Trouble("the page does not answer. It may be busy: try browser reload")
        if "error" in a: raise Trouble(a["error"].get("message", "error"))
        return a["result"]


class Tab:
    def __init__(self, target, session, blank):
        self.target, self.session = target, session
        self.open, self.quiet, self.loading, self.fresh = {}, time.monotonic(), False, blank
        self.said, self.failed, self.asked = collections.deque(maxlen=60), collections.OrderedDict(), []


class Browser:
    def __init__(self):
        self.c, self.tabs, self.size, self.numbers = Chromium(), [], "desktop", {}
        threading.Thread(target=self.follow, daemon=True).start()
        self.c.send("Browser.setDownloadBehavior", behavior="deny")
        self.c.send("Target.setDiscoverTargets", discover=True)
        for _ in range(100):
            if self.tabs: break
            time.sleep(.05)
        else: raise Trouble("the browser did not open a page")

    @property
    def tab(self):
        if not self.tabs: raise Trouble("the page has closed itself. Open it again")
        return self.tabs[-1]

    def page(self, method, wait=15, **values): return self.c.send(method, self.tab.session, wait, **values)

    # What Chromium tells.

    def follow(self):
        while e := self.c.events.get():
            try: self.on(e["method"], e["params"], e.get("sessionId"))
            except (Trouble, KeyError) as t: print("trouble:", t, flush=True)
        os._exit(1)

    def on(self, name, p, session):
        if name == "Target.targetCreated" and p["targetInfo"]["type"] == "page":
            # Away from this thread, which has to read the answers.
            threading.Thread(target=self.attach, args=(p["targetInfo"]["targetId"],), daemon=True).start()
        elif name == "Target.targetDestroyed": self.tabs = [t for t in self.tabs if t.target != p["targetId"]]
        t = next((t for t in self.tabs if t.session == session), None)
        if not t: return
        if name == "Network.requestWillBeSent":
            if p["request"]["url"].startswith("http"): t.open[p["requestId"]] = p["request"]["url"]; t.quiet = time.monotonic()
        elif name in ("Network.loadingFinished", "Network.loadingFailed"):
            url = t.open.pop(p["requestId"], None); t.quiet = time.monotonic()
            if url and name.endswith("Failed") and not p.get("canceled"): self.fail(t, url, p.get("errorText", ""))
        elif name == "Network.responseReceived":
            if p["response"]["status"] >= 400: self.fail(t, p["response"]["url"], str(p["response"]["status"]))
            if p.get("type") == "EventSource": t.open.pop(p["requestId"], None)
        elif name == "Page.frameStartedLoading": t.loading = True; t.quiet = time.monotonic()
        elif name == "Page.frameStoppedLoading": t.loading = False; t.quiet = time.monotonic()
        elif name == "Runtime.exceptionThrown":
            d = p["exceptionDetails"]; t.said.append("exception: " + first(d.get("exception", {}).get("description") or d["text"], 3))
        elif name == "Runtime.consoleAPICalled" and p["type"] in ("error", "warning", "log", "info", "assert"):
            t.said.append(p["type"] + ": " + first(" ".join(str(a.get("value", a.get("description", a["type"]))) for a in p["args"]), 3))
        elif name == "Page.javascriptDialogOpening":
            t.asked.append(f'The page showed a box ({p["type"]}): "{first(p["message"], 3)}". It was answered with OK.')
            self.c.send("Page.handleJavaScriptDialog", session, 0, accept=True, promptText=p.get("defaultPrompt", ""))

    def fail(self, t, url, why):
        u = urlsplit(url)
        key = (u.path or "/")[:120] + " (" + why.removeprefix("net::") + ")" if is_local(u.hostname) else u.hostname or "?"
        t.failed[key] = is_local(u.hostname)
        while len(t.failed) > 40: t.failed.popitem(last=False)

    def attach(self, target):
        try:
            t = Tab(target, self.c.send("Target.attachToTarget", targetId=target, flatten=True)["sessionId"], not self.tabs)
            self.tabs.append(t)
            for d in ("Page", "Network", "Runtime", "DOM", "Accessibility"): self.c.send(d + ".enable", t.session)
            self.shape(t)
        except Trouble as e: print("trouble:", e, flush=True)

    def shape(self, t):
        w, h, touch = SIZES[self.size]
        self.c.send("Emulation.setDeviceMetricsOverride", t.session, width=w, height=h, deviceScaleFactor=1, mobile=touch)
        self.c.send("Emulation.setTouchEmulationEnabled", t.session, enabled=touch)

    def settle(self, most=10):
        """Until nothing loads for a moment. A page that never stops is shown as it is."""
        time.sleep(.15); end = time.monotonic() + most
        while time.monotonic() < end:
            t = self.tab
            if not t.loading and time.monotonic() - t.quiet > .5 and not t.open: return
            if time.monotonic() - t.quiet > 3: return
            time.sleep(.05)

    # What the agent asks.

    def do(self, words):
        name, rest = (words[0] if words else "help"), words[1:]
        if name not in ("open", "read", "click", "type", "key", "back", "reload", "size", "errors", "run"): return HELP
        if name == "errors": return self.errors()
        if name == "open":
            if len(rest) != 1: raise Trouble("use: browser open http://localhost:3000")
            url = rest[0] if "://" in rest[0] else "http://" + rest[0]
            u = urlsplit(url)
            if u.scheme not in ("http", "https") or not is_local(u.hostname):
                raise Trouble("this browser opens only the project's own site, on localhost. For a page of the Internet use curl")
            for t in self.tabs[:-1]: self.c.send("Target.closeTarget", targetId=t.target)
            self.fresh()
            e = self.page("Page.navigate", 30, url=url).get("errorText")
            self.tab.fresh = bool(e)
            if e: raise Trouble(f"{url} did not open ({e.removeprefix('net::')})." + (" Is the site on? Start it in a session" if "REFUSED" in e else ""))
        elif name == "reload": self.fresh(); self.page("Page.reload")
        elif name == "back":
            h = self.page("Page.getNavigationHistory")
            if h["currentIndex"] < 1 or h["entries"][h["currentIndex"] - 1]["url"] == "about:blank": raise Trouble("there is no page before this one")
            self.fresh(); self.page("Page.navigateToHistoryEntry", entryId=h["entries"][h["currentIndex"] - 1]["id"])
        elif name == "size":
            if not rest or rest[0] not in SIZES: raise Trouble("use: browser size phone, tablet or desktop")
            self.size = rest[0]; self.shape(self.tab)
        elif name == "click": self.click(self.element(rest))
        elif name == "type":
            if len(rest) < 2: raise Trouble("use: browser type 3 'some text'")
            self.write(self.element(rest), " ".join(rest[1:]))
        elif name == "key":
            if len(rest) != 1: raise Trouble("use: browser key Enter")
            self.key(rest[0])
        elif name == "run":
            r = self.page("Runtime.evaluate", expression=" ".join(rest), awaitPromise=True, returnByValue=True, userGesture=True)
            if "exceptionDetails" in r: raise Trouble(first(r["exceptionDetails"].get("exception", {}).get("description") or r["exceptionDetails"]["text"], 3))
            v = r["result"]
            return cut(json.dumps(v["value"], ensure_ascii=False) if "value" in v else v.get("description", v["type"]), 0)
        start = 0
        if name == "read":
            if rest and not rest[0].isdigit(): raise Trouble("use: browser read 6000")
            start = int(rest[0]) if rest else 0
        else: self.settle()
        return self.text(start)

    def fresh(self): self.tab.said.clear(); self.tab.failed.clear()

    def element(self, rest):
        n = rest[0].strip("[]") if rest else ""
        if n not in self.numbers: raise Trouble(f"there is no element [{n}] in the last page shown. Use browser read to see the numbers")
        session, node = self.numbers[n]
        if session != self.tab.session: raise Trouble("the page has changed. Use browser read")
        try: self.page("DOM.scrollIntoViewIfNeeded", backendNodeId=node)
        except Trouble: raise Trouble(f"[{n}] is no longer in the page or cannot be seen. Use browser read")
        return node

    def call(self, node, function, *values):
        o = self.page("DOM.resolveNode", backendNodeId=node)["object"]["objectId"]
        return self.page("Runtime.callFunctionOn", objectId=o, functionDeclaration=function, arguments=[{"value": v} for v in values], returnByValue=True, userGesture=True)["result"].get("value")

    def click(self, node):
        q = self.page("DOM.getContentQuads", backendNodeId=node)["quads"]
        if not q: raise Trouble("this element has no place in the page: it cannot be clicked")
        x, y = sum(q[0][::2]) / 4, sum(q[0][1::2]) / 4
        over = self.call(node, """function(x, y) { const e = document.elementFromPoint(x, y), l = this.closest?.('label'), t = this.nodeType == 1 ? this : this.parentElement
            if (!e || e == t || t.contains(e) || e.contains(t) || l?.contains(e)) return ''
            return e.tagName.toLowerCase() + (e.id ? '#' + e.id : '') + ' ' + (e.innerText || '').trim().slice(0, 60) }""", x, y)
        if over: raise Trouble(f"another element covers it: {first(over, 1)}")
        for kind, down in (("mouseMoved", 0), ("mousePressed", 1), ("mouseReleased", 0)):
            self.page("Input.dispatchMouseEvent", type=kind, x=x, y=y, button="none" if kind == "mouseMoved" else "left", buttons=down, clickCount=0 if kind == "mouseMoved" else 1)

    def write(self, node, text):
        what = self.call(node, """function(text) {
            if (this.tagName == 'SELECT') {
                const o = [...this.options].find(o => o.text.trim() == text || o.value == text)
                if (!o) return 'no: ' + [...this.options].map(o => o.text.trim()).slice(0, 30).join(', ')
                this.value = o.value
            } else if (this.tagName == 'INPUT' && ['date', 'time', 'month', 'week', 'datetime-local', 'color', 'range'].includes(this.type)) {
                Object.getOwnPropertyDescriptor(HTMLInputElement.prototype, 'value').set.call(this, text)
                if (this.value != text) return 'no: a value for ' + this.type
            } else if (this.isContentEditable) { this.focus(); getSelection().selectAllChildren(this); return 'text'
            } else if (this.select) { this.focus(); this.select(); return 'text' } else return 'none'
            this.dispatchEvent(new Event('input', {bubbles: true})); this.dispatchEvent(new Event('change', {bubbles: true})); return 'done' }""", text) or "none"
        if what.startswith("no: "): raise Trouble("this field takes only " + what[4:])
        if what == "none": raise Trouble("nothing can be typed in this element")
        if what == "text":
            if text: self.page("Input.insertText", text=text)
            else: self.key("Backspace")

    KEYS = {"Enter": (13, "\r"), "Tab": (9, ""), "Escape": (27, ""), "Backspace": (8, ""), "Delete": (46, ""), "Space": (32, " "), "Home": (36, ""), "End": (35, ""),
            "PageUp": (33, ""), "PageDown": (34, ""), "ArrowLeft": (37, ""), "ArrowUp": (38, ""), "ArrowRight": (39, ""), "ArrowDown": (40, "")}

    def key(self, name):
        if name not in self.KEYS and len(name) != 1: raise Trouble("use one character, or one of " + ", ".join(self.KEYS))
        code, text = self.KEYS.get(name, (ord(name[0].upper()) if name.isascii() else 0, name))
        v = {"key": text if name == "Space" else name, "code": name if name in self.KEYS else "", "windowsVirtualKeyCode": code}
        self.page("Input.dispatchKeyEvent", type="keyDown" if text else "rawKeyDown", **v, **({"text": text} if text else {}))
        self.page("Input.dispatchKeyEvent", type="keyUp", **v)

    # The page as text.

    CONTROLS = {"button", "link", "textbox", "searchbox", "checkbox", "radio", "combobox", "listbox", "option", "menuitem", "menuitemcheckbox", "menuitemradio",
                "tab", "switch", "slider", "spinbutton", "treeitem", "DisclosureTriangle", "Date", "DateTime", "InputTime", "ColorWell"}
    WHOLE = {"textbox", "searchbox", "spinbutton", "slider", "Date", "DateTime", "InputTime", "ColorWell"}
    SHOWN = {"heading", "image", "img", "dialog", "alertdialog", "alert", "status", "navigation", "main", "banner", "contentinfo", "form", "table", "list", "row", "Iframe", "progressbar"}

    def lines(self):
        t, out = self.tab, []
        self.numbers = {}
        def frames(f): return [f["frame"]["id"]] + [i for c in f.get("childFrames", ()) for i in frames(c)]
        for frame in frames(self.page("Page.getFrameTree")["frameTree"]):
            try: nodes = self.page("Accessibility.getFullAXTree", frameId=frame)["nodes"]
            except Trouble: continue
            by = {n["nodeId"]: n for n in nodes}
            def text(n, k): return re.sub(r"\s+", " ", str(n.get(k, {}).get("value", ""))).strip()
            def walk(n, depth, said):
                role, name = text(n, "role"), text(n, "name")
                deeper = depth
                if not n.get("ignored"):
                    if role == "StaticText":
                        if name and name != said: out.append("  " * depth + name)
                        return
                    control = role in self.CONTROLS and role != "option"
                    if control or role in self.SHOWN or role == "option":
                        p = {q["name"]: q["value"].get("value") for q in n.get("properties", ())}
                        number = ""
                        if control and "backendDOMNodeId" in n:
                            number = f"[{len(self.numbers) + 1}] "; self.numbers[str(len(self.numbers) + 1)] = (t.session, n["backendDOMNodeId"])
                        extra = [f"level {p['level']}"] if role == "heading" else []
                        if text(n, "value") and text(n, "value") != name: extra.append(f'value "{text(n, "value")[:200]}"')
                        extra += [k for k in ("checked", "selected", "expanded", "disabled", "required", "invalid", "focused") if str(p.get(k, "false")).lower() not in ("false", "")]
                        out.append("  " * depth + number + role + (f' "{name[:300]}"' if name else "") + (f" ({', '.join(extra)})" if extra else ""))
                        deeper, said = depth + 1, name
                        # What is inside is only how Chromium draws them.
                        if role in self.WHOLE: return
                for c in n.get("childIds", ()):
                    if c in by: walk(by[c], deeper, said)
            if nodes: walk(nodes[0], 0, None)
        return out

    def text(self, start):
        t = self.tab
        if t.fresh: return "No page is open. Use browser open http://localhost:3000"
        sys.setrecursionlimit(20_000)
        body = "\n".join(self.lines())
        i = self.page("Runtime.evaluate", expression="[document.title, location.href]", returnByValue=True)["result"].get("value") or ["", ""]
        head = [f"Page: {first(i[0], 1)}", f"Address: {i[1][:300]}", f"Size: {self.size}"]
        away = [h for h, local in t.failed.items() if not local]
        wrong = sum(s.startswith(("exception", "error", "assert")) for s in t.said) + len(t.failed) - len(away)
        if away: head.append("Not loaded, because this browser opens only localhost: " + ", ".join(away[:8]) + (f" and {len(away) - 8} more" if len(away) > 8 else ""))
        if wrong: head.append(f"Errors: {wrong}. See them with browser errors")
        head += t.asked; t.asked = []
        return "\n".join(head) + "\n\n" + (cut(body, start) or "(the page shows no text)")

    def errors(self):
        t = self.tab
        return cut("\n".join(["did not load: " + k for k in t.failed] + list(t.said)), 0) or "No errors, and nothing in the console."

    def shot(self):
        u = self.page("Runtime.evaluate", expression="location.href", returnByValue=True)["result"].get("value") or ""
        if self.tab.fresh: u = ""
        return u[:2000].replace("\n", " ") + "\n" + self.page("Page.captureScreenshot", format="png")["data"]


def first(s, lines): return "\n".join(str(s).splitlines()[:lines])[:400]

def cut(s, start):
    part = s[start:start + PAGE]
    if start + PAGE < len(s):
        # At the end of a line, when there is one.
        part = part[:part.rfind("\n") + 1] or part
        return part.rstrip("\n") + f"\n[{len(s) - start - len(part)} more characters: browser read {start + len(part)}]"
    return part


def serve():
    os.umask(0o077); os.makedirs(HERE, exist_ok=True)
    with socket.socket(socket.AF_UNIX) as s:
        try: s.connect(SOCKET); sys.exit("the browser is already on")
        except OSError: pass
    for n in os.listdir(HERE):
        if n.startswith("profile."): shutil.rmtree(os.path.join(HERE, n), ignore_errors=True)
    try: b = Browser()
    except (Trouble, OSError) as e:
        try: why = open(HERE + "/log", errors="replace").read()[-600:]
        except OSError: why = ""
        sys.exit(f"The browser does not start: {e}\n{why}")
    def leave(*_): b.c.process.kill(); shutil.rmtree(b.c.profile, ignore_errors=True); os._exit(0)
    signal.signal(signal.SIGTERM, leave)
    if os.path.exists(SOCKET): os.unlink(SOCKET)
    server = socket.socket(socket.AF_UNIX); server.bind(SOCKET); server.listen(8)
    print("The browser is on. Use it with ordinary commands: browser open http://localhost:3000", flush=True)
    while True:
        with server.accept()[0] as k:
            try:
                with k.makefile("rb") as f: words = json.loads(f.readline(1 << 20))
                quiet = words == ["shot"]
                try: a = {"text": b.shot() if quiet else b.do(words)}
                except Trouble as e: a = {"error": str(e)}
                if not quiet: print(time.strftime("%H:%M:%S"), " ".join(words)[:200], "->", a.get("error", "ok"), flush=True)
                k.sendall(json.dumps(a).encode())
            except (OSError, ValueError): pass


def ask(words):
    with socket.socket(socket.AF_UNIX) as s:
        s.settimeout(100)
        try: s.connect(SOCKET)
        except OSError: sys.exit('The browser is off. Start it with the tool session: action "start", name "browser", command "browser serve". Then repeat this command.')
        s.sendall(json.dumps(words).encode() + b"\n")
        data = b""
        while d := s.recv(1 << 16): data += d
    a = json.loads(data or b'{"error": "the browser has ended"}')
    if "error" in a: sys.exit("Not done: " + a["error"] + ".")
    print(a["text"])


if __name__ == "__main__":
    if sys.argv[1:] == ["serve"]: serve()
    elif not sys.argv[1:] or sys.argv[1] in ("help", "-h", "--help"): print(HELP)
    else: ask(sys.argv[1:])
