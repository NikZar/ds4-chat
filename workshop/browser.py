#!/usr/bin/python3 -I
"""The browser of the agent, for the project's own site and for the Internet. Runs inside the workshop.

"browser serve" stays on as a session of the app and drives a Chromium without a
window. The other commands ask it something and print the page as text. It talks
to Chromium through two pipes, so no port is open and nothing has to be installed.

It is on one side at a time: the project's site, without any way out, or the Internet,
through the guardian of the sites and without localhost. To change side Chromium
starts again empty, so a page of the Internet finds nothing of the project, nor cookies.
"""
import collections, fcntl, hashlib, json, os, queue, re, shutil, signal, socket, subprocess, sys, tempfile, threading, time
from base64 import b64decode, b64encode
from urllib.parse import unquote, urlsplit

HERE = "/tmp/ds4-browser"
SOCKET = HERE + "/socket"
PROGRAM = os.environ.get("DS4_BROWSER_PROGRAM", "/opt/ds4-browser/chrome-headless-shell")
PAGE = 6000
PATIENCE = 330   # a page may wait for the user, who has 300 seconds
AUTHORITY = "/usr/local/share/ca-certificates/ds4.crt"
LONGEST = 2000   # what the app shows, a side
SIZES = {"desktop": (1280, 800, False), "tablet": (820, 1180, True), "phone": (390, 844, True)}
HELP = """browser open URL        open a page of the project's site, such as http://localhost:3000,
                       or of the Internet: the app asks the user for every new site
browser read [FROM]     the page as text, from a character on
browser click N         click the element [N]
browser type N TEXT     replace what is in the field [N], or choose TEXT in a list
browser key KEY         press Enter, Tab, Escape, Backspace, ArrowDown...
browser back | reload
browser size phone | tablet | desktop
browser errors          what the page wrote in its console and what did not load
browser run SCRIPT      the value of a piece of JavaScript in the page
browser picture F.png   save the page as a picture in the project, from its top and at most 2000 points
                       down, to show it to the user
browser ask HOST       ask the user to let the parts of a page come from HOST too
browser ask HOST send  ask the user to let the pages send data to HOST, only for this command:
                       write what sends after it, with &&
Every number [N] is good until the next command. Pages of the Internet cannot reach localhost,
and every change between the two sides starts the browser again, without cookies."""


class Trouble(Exception): pass


def is_local(host):
    host = (host or "").rstrip(".").lower()
    return host == "localhost" or host.endswith(".localhost") or host == "::1" or re.fullmatch(r"127(\.\d{1,3}){3}", host) is not None


class Way:
    """The way to the guardian. Chromium cannot be given a password, so this adds it."""
    def __init__(self):
        u = urlsplit(os.environ.get("http_proxy", ""))
        if not u.hostname or not u.username: raise Trouble("the way to the Internet is not set up in this project")
        self.place = (u.hostname, u.port)
        self.word = b"Proxy-Authorization: Basic " + b64encode(f"{unquote(u.username)}+browser:{unquote(u.password)}".encode()) + b"\r\n"
        self.door = socket.create_server(("127.0.0.1", 0), backlog=64)
        self.port = self.door.getsockname()[1]
        threading.Thread(target=self.serve, daemon=True).start()

    def serve(self):
        while True: threading.Thread(target=self.carry, args=(self.door.accept()[0],), daemon=True).start()

    def carry(self, near):
        far = None
        try:
            head = b""
            while b"\r\n\r\n" not in head:
                d = near.recv(1 << 16)
                if not d or len(head) > 1 << 18: return
                head += d
            line, rest = head.split(b"\r\n", 1)
            far = socket.create_connection(self.place, 10); far.settimeout(None)
            far.sendall(line + b"\r\n" + self.word + rest)
            back = threading.Thread(target=self.pour, args=(far, near), daemon=True); back.start()
            self.pour(near, far); back.join()
        except OSError: pass
        finally:
            for s in (near, far):
                if s: s.close()

    @staticmethod
    def pour(a, b):
        try:
            while d := a.recv(1 << 16): b.sendall(d)
        except OSError: pass
        for s, how in ((b, socket.SHUT_WR), (a, socket.SHUT_RD)):
            try: s.shutdown(how)
            except OSError: pass

    def ask(self, host, what):
        """A question for the guardian itself: no site is contacted."""
        data = b""
        try:
            with socket.create_connection(self.place, 10) as s:
                s.settimeout(PATIENCE)
                s.sendall(f"GET http://{host}/ HTTP/1.1\r\nHost: {host}\r\nDs4-Ask: {what}\r\nConnection: close\r\n".encode() + self.word + b"\r\n")
                while b"\r\n\r\n" not in data or b"\n" not in data.split(b"\r\n\r\n", 1)[1]:
                    d = s.recv(1 << 16)
                    if not d: break
                    data += d
        except OSError: raise Trouble("the guardian of the sites does not answer")
        head, _, text = data.partition(b"\r\n\r\n")
        return head.split(b" ")[1:2] == [b"200"], text.decode(errors="replace").strip()

    @staticmethod
    def authority():
        """The one certificate that Chromium must take besides its own: the guardian's."""
        try:
            key = subprocess.run(["openssl", "x509", "-in", AUTHORITY, "-pubkey", "-noout"], capture_output=True, check=True).stdout
            key = subprocess.run(["openssl", "pkey", "-pubin", "-outform", "der"], input=key, capture_output=True, check=True).stdout
            return b64encode(hashlib.sha256(key).digest()).decode()
        except (OSError, subprocess.CalledProcessError): raise Trouble("the certificate of the guardian is missing")


class Chromium:
    def __init__(self, way=None):
        self.profile = tempfile.mkdtemp(prefix="profile.", dir=HERE)
        # Far from 3 and 4, the two numbers that Chromium reads and writes.
        down, up = (tuple(fcntl.fcntl(f, fcntl.F_DUPFD_CLOEXEC, 20) for f in os.pipe()) for _ in range(2))
        width, height, _ = SIZES["desktop"]
        arguments = [PROGRAM, "--remote-debugging-pipe", "--user-data-dir=" + self.profile, "--no-first-run", "--hide-scrollbars", "--mute-audio",
                     "--disable-gpu", "--disable-dev-shm-usage", "--disable-background-networking", "--disable-component-update", "--disable-sync",
                     # Only the guardian, also for localhost, which it refuses.
                     *([f"--proxy-server=http://127.0.0.1:{way.port}", "--proxy-bypass-list=<-loopback>", "--ignore-certificate-errors-spki-list=" + way.authority(),
                        "--host-resolver-rules=MAP * ~NOTFOUND , EXCLUDE 127.0.0.1"] if way else
                     # Only this computer: no guardian, no names, no addresses.
                       ["--no-proxy-server", "--ignore-certificate-errors", "--host-resolver-rules=MAP * ~NOTFOUND , EXCLUDE localhost , EXCLUDE *.localhost , EXCLUDE 127.0.0.1 , EXCLUDE [::1]"]),
                     "--force-webrtc-ip-handling-policy=disable_non_proxied_udp", f"--window-size={width},{height}", "about:blank"]
        self.process = subprocess.Popen(["bash", "-c", f'exec "$@" 3<&{down[0]} 4>&{up[1]} {down[0]}<&- {up[1]}>&-', "browser", *arguments],
                                        pass_fds=(down[0], up[1]), stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=open(HERE + "/log", "wb"))
        os.close(down[0]); os.close(up[1])
        self.to, self.source = os.fdopen(down[1], "wb", 0), os.fdopen(up[0], "rb", 0)
        self.replaced = False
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
        self.said, self.failed, self.asked, self.unsent = collections.deque(maxlen=60), collections.OrderedDict(), [], collections.OrderedDict()
        self.host = ""
        self.going = None   # the page on its way, which may be waiting for the user


class Browser:
    def __init__(self):
        self.size, self.way, self.web = "desktop", None, False
        self.begin()

    def begin(self):
        self.tabs, self.numbers = [], {}
        self.c = Chromium(self.way if self.web else None)
        threading.Thread(target=self.follow, args=(self.c,), daemon=True).start()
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

    def cross(self, web):
        """To the other side, with nothing from this one."""
        if web and not self.way: self.way = Way()
        # What the user has allowed so far was for the browser that goes.
        if self.way: self.way.ask("example.com", "end")
        self.c.replaced = True
        self.c.process.kill(); self.c.process.wait()
        shutil.rmtree(self.c.profile, ignore_errors=True)
        self.web = web
        self.begin()

    def page(self, method, wait=15, **values): return self.c.send(method, self.tab.session, wait, **values)

    # What Chromium tells.

    def follow(self, c):
        while e := c.events.get():
            if c.replaced: return
            try: self.on(e["method"], e["params"], e.get("sessionId"))
            except (Trouble, KeyError) as t: print("trouble:", t, flush=True)
        if not c.replaced: os._exit(1)

    def on(self, name, p, session):
        if name == "Target.targetCreated" and p["targetInfo"]["type"] == "page":
            # Away from this thread, which has to read the answers.
            threading.Thread(target=self.attach, args=(p["targetInfo"]["targetId"],), daemon=True).start()
        elif name == "Target.targetDestroyed": self.tabs = [t for t in self.tabs if t.target != p["targetId"]]
        t = next((t for t in self.tabs if t.session == session), None)
        if not t: return
        if name == "Network.requestWillBeSent":
            if p["request"]["url"].startswith("http"):
                t.open[p["requestId"]] = (p["request"]["url"], p["request"]["method"] not in ("GET", "HEAD")); t.quiet = time.monotonic()
                if p.get("type") == "Document" and p.get("frameId") == t.target: t.going = p["requestId"]
        elif name in ("Network.loadingFinished", "Network.loadingFailed"):
            url, sends = t.open.pop(p["requestId"], (None, False)); t.quiet = time.monotonic()
            page = t.going == p["requestId"]
            if page: t.going = None
            if url and name.endswith("Failed") and not p.get("canceled"): self.fail(t, url, p.get("errorText", ""), sends, page, "corsErrorStatus" in p)
        elif name == "Network.responseReceived":
            page = t.going == p["requestId"]
            if page: t.going = None; t.quiet = time.monotonic()
            refused = any(k.lower() == "ds4-blocked" for k in p["response"].get("headers", ()))
            if p["response"]["status"] >= 400: self.fail(t, p["response"]["url"], str(p["response"]["status"]), t.open.get(p["requestId"], (None, False))[1], page, refused)
            if p.get("type") == "EventSource": t.open.pop(p["requestId"], None)
        elif name == "Page.frameNavigated":
            if "parentId" not in p["frame"]: t.host = urlsplit(p["frame"]["url"]).hostname or ""
        elif name == "Page.frameStartedLoading": t.loading = True; t.quiet = time.monotonic()
        elif name == "Page.frameStoppedLoading": t.loading = False; t.quiet = time.monotonic()
        elif name == "Runtime.exceptionThrown":
            d = p["exceptionDetails"]; t.said.append("exception: " + first(d.get("exception", {}).get("description") or d["text"], 3))
        elif name == "Runtime.consoleAPICalled" and p["type"] in ("error", "warning", "log", "info", "assert"):
            t.said.append(p["type"] + ": " + first(" ".join(str(a.get("value", a.get("description", a["type"]))) for a in p["args"]), 3))
        elif name == "Page.javascriptDialogOpening":
            t.asked.append(f'The page showed a box ({p["type"]}): "{first(p["message"], 3)}". It was answered with OK.')
            self.c.send("Page.handleJavaScriptDialog", session, 0, accept=True, promptText=p.get("defaultPrompt", ""))

    def fail(self, t, url, why, sends=False, page=False, refused=False):
        """The page itself says why it is not there: only its parts need telling."""
        if page and refused: return
        u = urlsplit(url); host = u.hostname or "?"
        if self.web and refused and sends: t.unsent[host] = True; return
        # An error of the site, or a site that was not allowed.
        own = not refused if self.web else is_local(host)
        t.failed[("" if host == t.host or not self.web else host) + (u.path or "/")[:120] + " (" + why.removeprefix("net::") + ")" if own else host] = own
        for d in (t.failed, t.unsent):
            while len(d) > 40: d.popitem(last=False)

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
        time.sleep(.15); begun = time.monotonic(); end = begun + most
        while time.monotonic() < end:
            t = self.tab
            if self.web and t.going and time.monotonic() - begun < PATIENCE:
                end = time.monotonic() + most; time.sleep(.05); continue
            if not t.loading and time.monotonic() - t.quiet > .5 and not t.open: return
            if time.monotonic() - t.quiet > 3: return
            time.sleep(.05)

    # What the agent asks.

    def do(self, words):
        name, rest = (words[0] if words else "help"), words[1:]
        if name not in ("open", "read", "click", "type", "key", "back", "reload", "size", "errors", "run", "ask", "picture"): return HELP
        if name == "errors": return self.errors()
        if name == "ask":
            if not rest or len(rest) > 2 or rest[1:] not in ([], ["send"]) or not re.fullmatch(r"[A-Za-z0-9.-]+", rest[0]) or is_local(rest[0]): raise Trouble("use: browser ask static.example.org, or browser ask example.org send")
            if not self.web: raise Trouble("this is only for pages of the Internet, and none is open")
            ok, text = self.way.ask(rest[0].lower(), "send" if rest[1:] else "read")
            if not ok: raise Trouble(text.rstrip(".") or "the guardian does not answer")
            if rest[1:]: return "The user allowed it, but only for this command. What sends must be in the same one, such as: browser ask example.org send && browser click 3"
            return "The user allowed it. Now use browser reload, or do again what did not work."
        if name == "picture":
            if self.tab.fresh: raise Trouble("no page is open: use browser open first")
            self.settle()
            # As wide as the window, as long as what the page holds.
            m = self.page("Page.getLayoutMetrics").get("cssContentSize", {})
            w, h = SIZES[self.size][0], max(1, min(LONGEST, int(-(-(m.get("height") or SIZES[self.size][1]) // 1))))
            return json.dumps({"width": w, "height": h, "whole": int(m.get("height") or 0) <= LONGEST, "data": self.page(
                "Page.captureScreenshot", 30, format="png", captureBeyondViewport=True, clip={"x": 0, "y": 0, "width": w, "height": h, "scale": 1})["data"]})
        if name == "open":
            if len(rest) != 1: raise Trouble("use: browser open http://localhost:3000, or browser open https://example.org")
            url = rest[0]
            if "://" not in url: url = ("http://" if is_local(urlsplit("//" + url).hostname) else "https://") + url
            try: u = urlsplit(url); web = not is_local(u.hostname); u.port
            except ValueError: raise Trouble("this address is not valid")
            if u.scheme not in ("http", "https") or not u.hostname: raise Trouble("this browser opens only web addresses, http and https")
            if web != self.web: self.cross(web)
            for t in self.tabs[:-1]: self.c.send("Target.closeTarget", targetId=t.target)
            self.fresh()
            e = self.page("Page.navigate", PATIENCE if web else 30, url=url).get("errorText")
            self.tab.fresh = bool(e)
            if e: raise Trouble(f"{url} did not open ({e.removeprefix('net::')})." + (" Is the site on? Start it in a session" if "REFUSED" in e and not web else ""))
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

    def fresh(self): self.tab.said.clear(); self.tab.failed.clear(); self.tab.unsent.clear()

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
        if t.fresh: return "No page is open. Use browser open http://localhost:3000, or browser open https://example.org"
        sys.setrecursionlimit(20_000)
        body = "\n".join(self.lines())
        i = self.page("Runtime.evaluate", expression="[document.title, location.href]", returnByValue=True)["result"].get("value") or ["", ""]
        head = [f"Page: {first(i[0], 1)}", f"Address: {i[1][:300]}", f"Size: {self.size}"]
        away = [h for h, local in t.failed.items() if not local]
        wrong = sum(s.startswith(("exception", "error", "assert")) for s in t.said) + len(t.failed) - len(away)
        def some(l): return ", ".join(l[:8]) + (f" and {len(l) - 8} more" if len(l) > 8 else "")
        if away and not self.web: head.append("Not loaded, because a page of the project's site gets nothing from the Internet: " + some(away))
        if away and self.web: head.append("Parts not loaded, because they come from sites the user has not allowed: " + some(away) + ". Only if the page is no use without one: browser ask HOST")
        if t.unsent: head.append("Not sent, because the user has not allowed it (often only statistics): " + some(list(t.unsent)) + ". Only if what you did needs it, repeat it in one command: browser ask HOST send && browser click N")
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
    one = threading.Lock()
    def answer(k):
        with k:
            try:
                with k.makefile("rb") as f: words = json.loads(f.readline(1 << 20))
                quiet = words == ["shot"]
                try:
                    # The picture does not wait for a page that waits for the user.
                    if quiet: a = {"text": b.shot()}
                    else:
                        with one: a = {"text": b.do(words)}
                except Trouble as e: a = {"error": str(e)}
                if not quiet: print(time.strftime("%H:%M:%S"), " ".join(words)[:200], "->", a.get("error", "ok"), flush=True)
                k.sendall(json.dumps(a).encode())
            except (OSError, ValueError): pass
    while True: threading.Thread(target=answer, args=(server.accept()[0],), daemon=True).start()


def ask(words):
    with socket.socket(socket.AF_UNIX) as s:
        s.settimeout(PATIENCE + 60)
        try: s.connect(SOCKET)
        except OSError: sys.exit('The browser is off. Start it with the tool session: action "start", name "browser", command "browser serve". Then repeat this command.')
        s.sendall(json.dumps(words).encode() + b"\n")
        data = b""
        while d := s.recv(1 << 16): data += d
    a = json.loads(data or b'{"error": "the browser has ended"}')
    if "error" in a: sys.exit("Not done: " + a["error"] + ".")
    return a["text"]


def picture(words):
    """The browser draws, and this command writes the file: where the agent is, with its own rights."""
    if len(words) != 1 or not words[0].lower().endswith(".png"): sys.exit("Not done: use browser picture page.png.")
    a = json.loads(ask(["picture"])); data = b64decode(a["data"])
    try:
        with open(words[0], "wb") as f: f.write(data)
    except OSError as e: sys.exit(f"Not done: the file cannot be written ({e.strerror}).")
    where = os.path.realpath(words[0])
    print(f"Saved {words[0]}, {a['width']} by {a['height']} points." + ("" if a["whole"] else f" The page is longer: this is its first {LONGEST} points."))
    if len(data) > 9 << 20: print("It is too large for the app to show: try browser size phone, or a simpler page.")
    elif where.startswith("/project/"): print('To show it to the user, write in your reply a block of code in the language show with the line "image: ' + where[9:] + '".')
    else: print("The app shows only files of /project: save it there to show it to the user.")


if __name__ == "__main__":
    if sys.argv[1:] == ["serve"]: serve()
    elif not sys.argv[1:] or sys.argv[1] in ("help", "-h", "--help"): print(HELP)
    elif sys.argv[1] == "picture": picture(sys.argv[2:])
    else: print(ask(sys.argv[1:]))
