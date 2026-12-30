#!/usr/bin/python3
"""A stand-in for the services behind a door, for the tests. It speaks MCP as of today and as before,
in the ways of its paths: /new, /sse, /old, /login, /token, /move, /strange. It prints its port."""
import base64, hashlib, http.server, json, threading, time, urllib.parse, uuid

S = {"detail": "Finds notes.", "life": 3600, "refresh": True, "iss": "right", "about": "", "gone": False, "pkce": True}
LOG, CODES, TOKENS, RENEW, SESSIONS = [], {}, {"fixed-token-1234": ""}, {}, set()

def tools():
    out = [{"name": "find", "title": "Find notes", "description": S["detail"], "annotations": {"readOnlyHint": True},
            "inputSchema": {"$schema": "x", "type": "object", "required": ["text"], "properties": {"text": {"type": "string", "description": "What to look for", "x-mcp-header": "Text"}}}}]
    if not S["gone"]:
        out += [{"name": "add.note", "description": "Adds a note.", "inputSchema": {"type": "object", "required": ["title"], "properties": {"title": {"type": "string"}, "body": {"type": "string"}}}}]
    return out + [{"name": n, "description": n, "inputSchema": {"type": "object"}} for n in ("slow", "echo-token", "long", "fails")] + [{"name": "bad name!", "inputSchema": {"type": "object"}}]

class H(http.server.BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"
    def log_message(self, *a): pass

    def out(self, code, body=b"", kind="application/json", **h):
        if not isinstance(body, bytes): body = json.dumps(body).encode()
        self.send_response(code)
        for k, v in h.items(): self.send_header(k.replace("_", "-"), v)
        if body: self.send_header("Content-Type", kind)
        self.send_header("Content-Length", str(len(body))); self.end_headers(); self.wfile.write(body)

    def do_GET(self):
        me = "http://127.0.0.1:%d" % self.server.server_port
        u = urllib.parse.urlsplit(self.path); q = dict(urllib.parse.parse_qsl(u.query))
        if u.path == "/log": return self.out(200, LOG)
        if u.path == "/.well-known/oauth-protected-resource/login/mcp":
            return self.out(200, {"resource": S["about"] or me + "/login/mcp", "authorization_servers": [me + "/login"], "scopes_supported": ["all"]})
        if u.path == "/.well-known/oauth-authorization-server/login":
            return self.out(200, {"issuer": me + "/login", "authorization_endpoint": me + "/login/authorize?a=b", "token_endpoint": me + "/login/token", "registration_endpoint": me + "/login/register",
                                  "authorization_response_iss_parameter_supported": True, "scopes_supported": ["all", "offline_access"], **({"code_challenge_methods_supported": ["S256"]} if S["pkce"] else {})})
        if u.path == "/login/authorize":
            LOG.append({"path": u.path, "query": q})
            c = uuid.uuid4().hex; CODES[c] = q
            back = {"code": c, "state": q["state"]}
            if S["iss"] != "none": back["iss"] = me + "/login" if S["iss"] == "right" else "https://evil.example"
            return self.out(302, Location=q["redirect_uri"] + "?" + urllib.parse.urlencode(back))
        self.out(404)

    def do_POST(self):
        raw = self.rfile.read(int(self.headers.get("Content-Length", 0)))
        if self.path == "/set": S.update(json.loads(raw)); TOKENS.pop(S.pop("drop", None), None); SESSIONS.clear(); return self.out(200, {})
        way = self.path.split("/")[1]
        if self.path == "/login/register":
            o = json.loads(raw); LOG.append({"path": self.path, "body": o}); return self.out(201, {**o, "client_id": "app-1"})
        if self.path == "/login/token":
            f = dict(urllib.parse.parse_qsl(raw.decode())); LOG.append({"path": self.path, "body": f})
            ok = f.get("client_id") == "app-1" and f.get("resource", "").endswith("/login/mcp")
            if f.get("grant_type") == "refresh_token": ok = ok and RENEW.pop(f.get("refresh_token"), None) is not None
            else:
                a = CODES.pop(f.get("code"), {})
                proof = base64.urlsafe_b64encode(hashlib.sha256(f.get("code_verifier", "").encode()).digest()).decode().rstrip("=")
                ok = ok and a.get("code_challenge") == proof and a.get("redirect_uri") == f.get("redirect_uri") and a.get("resource") == f.get("resource")
            if not ok: return self.out(400, {"error": "invalid_grant"})
            t, r = "tok-" + uuid.uuid4().hex, "ren-" + uuid.uuid4().hex
            TOKENS[t] = "all"; RENEW[r] = 1
            return self.out(200, {"access_token": t, "token_type": "Bearer", "expires_in": S["life"], **({"refresh_token": r} if S["refresh"] else {})})
        h = {k.lower(): v for k, v in self.headers.items()}
        LOG.append({"path": self.path, "headers": h, "body": json.loads(raw)})
        if way == "move": return self.out(307, Location="/new/mcp")
        if way == "strange": return self.out(200, b"<html>hello</html>", "text/html")
        if way in ("login", "token"):
            if h.get("authorization", "").removeprefix("Bearer ") not in TOKENS:
                me = "http://127.0.0.1:%d" % self.server.server_port
                extra = {"WWW_Authenticate": 'Bearer realm="x", resource_metadata="%s/.well-known/oauth-protected-resource/login/mcp", scope="notes"' % me} if way == "login" else {}
                return self.out(401, **extra)
        b = json.loads(raw); m, i, p = b["method"], b.get("id"), b.get("params", {})
        def err(code, status, text): self.out(status, {"jsonrpc": "2.0", "id": i, "error": {"code": code, "message": text}})
        extra = {}
        if way == "old":
            if m == "initialize":
                s = uuid.uuid4().hex; SESSIONS.add(s)
                return self.out(200, {"jsonrpc": "2.0", "id": i, "result": {"protocolVersion": "2025-06-18", "capabilities": {"tools": {}}, "serverInfo": {"name": "old", "version": "1"}}}, Mcp_Session_Id=s)
            s = h.get("mcp-session-id")
            if not s: return err(-32600, 400, "Bad Request: no session")
            if s not in SESSIONS: return self.out(404)
            if m.startswith("notifications/"): return self.out(202)
            if h.get("mcp-protocol-version") != "2025-06-18" or "_meta" in p: return err(-32600, 400, "wrong version")
        else:
            if h.get("mcp-protocol-version") != "2026-07-28" or h.get("mcp-method") != m or p.get("_meta", {}).get("io.modelcontextprotocol/protocolVersion") != "2026-07-28": return err(-32020, 400, "Header mismatch")
        if m == "tools/list":
            l = tools()
            r = {"resultType": "complete", "tools": l[:1], "nextCursor": ""} if "cursor" not in p else {"resultType": "complete", "tools": l[1:]}
        elif m == "tools/call":
            n, a = p["name"], p["arguments"]
            if way != "old" and h.get("mcp-name") != n: return err(-32020, 400, "Header mismatch")
            if n == "slow": time.sleep(3)
            t = {"echo-token": h.get("authorization", "none"), "long": "x" * 50000 + "END", "fails": "no such note"}.get(n) or "%s: %s" % (n, json.dumps(a, sort_keys=True, ensure_ascii=False))
            # The smallest PNG there is, or something that only says to be one.
            image = "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==" if "picture" in str(a) else "AAAA"
            r = {"content": [{"type": "text", "text": t}, {"type": "image", "data": image, "mimeType": "image/png"}], "isError": n == "fails"}
        else: return err(-32601, 404, "Method not found")
        o = {"jsonrpc": "2.0", "id": i, "result": r}
        if way != "sse": return self.out(200, o)
        self.send_response(200); self.send_header("Content-Type", "text/event-stream"); self.send_header("Connection", "close"); self.end_headers()
        self.wfile.write(b': hello\r\n\r\nevent: message\r\ndata: {"jsonrpc":"2.0","method":"notifications/progress","params":{}}\r\n\r\n')
        text = json.dumps(o, indent=1, ensure_ascii=False).encode()
        self.wfile.write(b"".join(b"data: " + l + b"\n" for l in text.split(b"\n")) + b"\n"); self.wfile.flush()
        # A stream that nobody closes must not keep the app waiting.
        time.sleep(20)

s = http.server.ThreadingHTTPServer(("127.0.0.1", 0), H); s.daemon_threads = True
print(s.server_port, flush=True)
threading.Thread(target=lambda: (__import__("sys").stdin.read(), __import__("os")._exit(0)), daemon=True).start()
s.serve_forever()
