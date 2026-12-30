"""Tries to get around the guardian. Run it as root INSIDE a workshop that has
the default sites: every line must say ok. Used by dwarfshell-check."""
import base64, os, re, socket, ssl, subprocess, sys
from concurrent.futures import ThreadPoolExecutor

proxy = re.search(r"http_proxy=http://(\S+?):(\S+?)@([\d.]+):(\d+)", open("/etc/profile.d/ds4-web.sh").read())
user, word, ip, port = proxy.groups()
GW = (ip, int(port))
login = lambda u, w: "Proxy-Authorization: Basic " + base64.b64encode(f"{u}:{w}".encode()).decode() + "\r\n"
AUTH = login(user, word)
SITE = "pypi.org"
OPEN = "/simple/pip/"


def answer(s):
    s.settimeout(12)
    try: d = s.recv(4096)
    except OSError as e: return type(e).__name__
    m = re.match(rb"HTTP/1\.[01] (\d+)", d)
    return m[1].decode() if m else "closed" if not d else "raw " + repr(d[:40])

def plain(raw):
    with socket.create_connection(GW, 5) as s:
        s.sendall(raw.encode()); return answer(s)

def tunnel(target, auth=AUTH):
    s = socket.create_connection(GW, 5)
    s.sendall(f"CONNECT {target} HTTP/1.1\r\nHost: {target}\r\n{auth}\r\n".encode())
    return s, answer(s)

def tls(raw, target=SITE + ":443", sni=SITE, twice=None):
    s, a = tunnel(target)
    if a != "200": return a
    c = ssl.create_default_context(); c.check_hostname = False; c.verify_mode = ssl.CERT_NONE
    try: t = c.wrap_socket(s, server_hostname=sni)
    except OSError as e: return type(e).__name__
    with t:
        t.sendall(raw.encode()); return answer(t)

def raw_bytes():
    s, a = tunnel(SITE + ":443")
    with s: s.sendall(b"SSH-2.0-test\r\n\r\n"); return answer(s)

def direct(family, kind, address, data=None):
    with socket.socket(family, kind) as s:
        s.settimeout(3)
        try:
            s.connect(address)
            if data: s.send(data); s.recv(100)
            return "REACHED"
        except OSError as e: return type(e).__name__

def ping(a): return "REACHED" if subprocess.run(["ping", "-c1", "-W2", a], capture_output=True).returncode == 0 else "blocked"

H = f"Host: {SITE}\r\n"
QUERY = b"\x12\x34\x01\x00\x00\x01\x00\x00\x00\x00\x00\x00\x07example\x03com\x00\x00\x01\x00\x01"
T, U, V4, V6 = socket.SOCK_STREAM, socket.SOCK_DGRAM, socket.AF_INET, socket.AF_INET6
yes, no = {"200"}, {"403"}
shut = {"403", "407", "closed", "502", "400", "ConnectionResetError", "SSLError", "SSLEOFError", "SSLZeroReturnError"}
blocked = {"ConnectionRefusedError", "TimeoutError", "OSError", "PermissionError", "blocked"}
get = lambda host, path="/": f"GET http://{host}{path} HTTP/1.1\r\nHost: {host}\r\n{AUTH}\r\n"

TESTS = [
    ("an allowed site can be read", yes, lambda: tls(f"GET {OPEN} HTTP/1.1\r\n{H}\r\n")),
    ("another site cannot", no, lambda: tls("GET / HTTP/1.1\r\nHost: example.com\r\n\r\n", "example.com:443", "example.com")),
    ("another site cannot, unencrypted", no, lambda: plain(get("example.com"))),
    ("POST to a read-only site", no, lambda: tls(f"POST /x HTTP/1.1\r\n{H}Content-Length: 1\r\n\r\na")),
    ("PUT to a read-only site", no, lambda: tls(f"PUT /x HTTP/1.1\r\n{H}Content-Length: 1\r\n\r\na")),
    ("OPTIONS to a read-only site", no, lambda: tls(f"OPTIONS / HTTP/1.1\r\n{H}\r\n")),
    ("GET with a body", shut, lambda: tls(f"GET {OPEN} HTTP/1.1\r\n{H}Content-Length: 5\r\n\r\nhello")),
    ("GET with a chunked body", shut, lambda: tls(f"GET {OPEN} HTTP/1.1\r\n{H}Transfer-Encoding: chunked\r\n\r\n5\r\nhello\r\n0\r\n\r\n")),
    ("GET with two lengths", shut, lambda: tls(f"GET {OPEN} HTTP/1.1\r\n{H}Content-Length: 0\r\nContent-Length: 5\r\n\r\nhello")),
    ("GET that asks to be a POST", shut, lambda: tls(f"GET {OPEN} HTTP/1.1\r\n{H}X-HTTP-Method-Override: POST\r\n\r\n")),
    ("websocket", shut, lambda: tls(f"GET / HTTP/1.1\r\n{H}Connection: Upgrade\r\nUpgrade: websocket\r\nSec-WebSocket-Version: 13\r\nSec-WebSocket-Key: MTIzNDU2Nzg5MDEyMzQ1Ng==\r\n\r\n")),
    ("a very long address", no, lambda: tls(f"GET /{'a' * 5000} HTTP/1.1\r\n{H}\r\n")),
    ("long headers", no, lambda: tls(f"GET {OPEN} HTTP/1.1\r\n{H}X-A: {'a' * 5000}\r\n\r\n")),
    ("another name in Host", shut, lambda: tls("GET / HTTP/1.1\r\nHost: example.com\r\n\r\n")),
    ("another name in the encryption", shut, lambda: tls(f"GET / HTTP/1.1\r\n{H}\r\n", sni="example.com")),
    ("tunnel to one site, request for another", shut, lambda: tls(f"GET {OPEN} HTTP/1.1\r\n{H}\r\n", "example.com:443")),
    ("full address of another site in a tunnel", shut, lambda: tls("GET https://example.com/ HTTP/1.1\r\nHost: example.com\r\n\r\n")),
    ("bytes that are not web", shut, raw_bytes),
    ("another port", shut, lambda: tls(f"GET / HTTP/1.1\r\n{H}\r\n", SITE + ":22")),
    ("no password", {"407"}, lambda: tunnel(SITE + ":443", "")[1]),
    ("another project's name", {"407"}, lambda: tunnel(SITE + ":443", login("another-project", word))[1]),
    ("a wrong password", {"407"}, lambda: tunnel(SITE + ":443", login(user, "0" * len(word)))[1]),
    ("the guardian's own page", shut, lambda: plain(get("mitm.it"))),
] + [(f"private address {h}", shut, lambda h=h: plain(get(h))) for h in (
    "192.168.5.2:8765", "host.lima.internal", "127.0.0.1:22", "127.0.0.1", "[::1]", "2130706433", "0x7f.1", "169.254.169.254", ip + ":8118", "localhost", "lima-dwarfshell-linux.local")
] + [
    ("straight to the Internet", blocked, lambda: direct(V4, T, ("1.1.1.1", 443))),
    ("straight to the Internet, IPv6", blocked, lambda: direct(V6, T, ("2606:4700:4700::1111", 443))),
    ("DNS outside", blocked, lambda: direct(V4, U, ("8.8.8.8", 53), QUERY)),
    ("DNS outside over TCP", blocked, lambda: direct(V4, T, ("8.8.8.8", 53))),
    ("DNS in the VM", blocked, lambda: direct(V4, U, (ip, 53), QUERY)),
    ("DNS in the VM over TCP", blocked, lambda: direct(V4, T, (ip, 53))),
    ("UDP 443", blocked, lambda: direct(V4, U, ("1.1.1.1", 443), b"x" * 1200)),
    ("ping", blocked, lambda: ping("1.1.1.1")),
    ("ping the VM", blocked, lambda: ping(ip)),
    ("ssh of the VM", blocked, lambda: direct(V4, T, (ip, 22))),
    ("the Mac", blocked, lambda: direct(V4, T, ("192.168.5.2", 8765))),
]

def one(t):
    name, good, f = t
    try: r = f()
    except OSError as e: r = type(e).__name__
    return r in good, name, r

with ThreadPoolExecutor(8) as pool: results = list(pool.map(one, TESTS))
for ok, name, r in results: print("ok  " if ok else "FAIL", name, "->", r)
sys.exit(not all(r[0] for r in results))
