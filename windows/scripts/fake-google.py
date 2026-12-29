"""Stands in for Google when the app is tried out on a build machine: sign-in, tokens and the parts of Drive v3 the app uses.
The Swift tests have a stricter one (Tests/ATStoreTests/DriveTests.swift). This never prints what it is sent."""
import base64, hashlib, json, sys
from http.server import BaseHTTPRequestHandler, HTTPServer
from urllib.parse import parse_qsl, quote, urlsplit

files, state = [], {}

def show(f):
    o = {k: f[k] for k in ("id", "name", "mimeType", "parents", "createdTime", "appProperties")}
    if not f["mimeType"].endswith(".folder"): o["sha256Checksum"] = hashlib.sha256(f["data"]).hexdigest()
    o["webViewLink"] = "http://127.0.0.1/shown/" + f["id"]
    return o

def add(meta, data=b""):
    n = len(files) + 1
    files.append({"id": f"id{n}", "name": meta["name"], "mimeType": meta.get("mimeType", "text/plain"), "parents": meta.get("parents", []), "data": data,
                  "createdTime": f"2026-01-01T00:00:{n % 60:02d}Z", "appProperties": meta.get("appProperties", {})})
    return files[-1]

class Google(BaseHTTPRequestHandler):
    def log_message(self, *a): pass
    def say(self, body, status=200, **headers):
        data = body if isinstance(body, bytes) else json.dumps(body).encode()
        self.send_response(status); self.send_header("Content-Length", str(len(data))); self.send_header("Content-Type", "application/json")
        for k, v in headers.items(): self.send_header(k, v)
        self.end_headers(); self.wfile.write(data)
    def run(self):
        u, body = urlsplit(self.path), self.rfile.read(int(self.headers.get("Content-Length") or 0))
        q, last, m = dict(parse_qsl(u.query)), u.path.rsplit("/", 1)[-1], self.command
        if u.path == "/auth":
            state["challenge"] = q["code_challenge"]
            return self.say(b"", 302, Location=f"{q['redirect_uri']}?state={quote(q['state'], safe='')}&code=the-code&scope={quote(q['scope'], safe='')}")
        if u.path == "/token":
            f = dict(parse_qsl(body.decode()))
            if f["grant_type"] == "authorization_code" and base64.urlsafe_b64encode(hashlib.sha256(f["code_verifier"].encode()).digest()).decode().rstrip("=") != state["challenge"]: return self.say({"error": "invalid_grant"}, 400)
            return self.say({"access_token": "access", "refresh_token": "refresh", "expires_in": 3600, "scope": "https://www.googleapis.com/auth/drive.file", "token_type": "Bearer"})
        if u.path == "/revoke": return self.say({})
        if self.headers.get("Authorization") != "Bearer access": return self.say({}, 401)
        f = next((x for x in files if x["id"] == last), None)
        if u.path.startswith("/upload/"):
            meta = {}
            if q.get("uploadType") == "multipart":
                mark = b"--" + self.headers["Content-Type"].split("boundary=")[1].encode(); parts = body.split(mark)
                meta = json.loads(parts[1].split(b"\r\n\r\n", 1)[1][:-2]); body = parts[2].split(b"\r\n\r\n", 1)[1][:-2]
            if m == "POST": return self.say(show(add(meta, body)))
            f["data"] = body; return self.say(show(f))
        if last == "about": return self.say({"user": {"emailAddress": "mara@example.com"}})
        if m == "PATCH":
            gone = q.get("removeParents", "").split(","); f["parents"] = [p for p in f["parents"] if p not in gone] + [q["addParents"]]; return self.say(show(f))
        if m == "POST": return self.say(show(add(json.loads(body))))
        if last == "files": return self.say({"files": [show(x) for x in files]})
        if not f: return self.say({"error": {"errors": [{"reason": "notFound"}]}}, 404)
        return self.say(f["data"] if q.get("alt") == "media" else show(f))
    do_GET = do_POST = do_PUT = do_PATCH = run

HTTPServer(("127.0.0.1", int(sys.argv[1])), Google).serve_forever()
