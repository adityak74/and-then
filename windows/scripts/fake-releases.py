"""Stands in for GitHub's list of releases: a newer version for the Mac alone, one before it for Windows too, and that one's files."""
import json, os, sys
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

folder, version = sys.argv[2], sys.argv[3]; setup = f"And-Then-{version}-windows-x64-setup.exe"
newer = version.rsplit(".", 1)[0] + "." + str(int(version.rsplit(".", 1)[1]) + 1)
def release(v, *names, **more): return {"tag_name": "v" + v, "draft": False, "prerelease": False, "assets": [{"name": n} for n in names], **more}
every = [release(newer, "And-Then.dmg", "And-Then.dmg.sha256"), release("99.0.0", "And-Then-99.0.0-windows-x64-setup.exe", "And-Then-99.0.0-windows-x64-setup.exe.sha256", prerelease=True), release(version, "And-Then.dmg", setup, setup + ".sha256"), release("0.0.1", "And-Then.dmg")]

class Releases(BaseHTTPRequestHandler):
    def log_message(self, *a): pass
    def do_GET(self):
        path = self.path.split("?")[0]; file = os.path.join(folder, os.path.basename(path)); size = 0
        if path == "/releases": data = json.dumps(every).encode()
        elif path.startswith(f"/releases/download/v{version}/") and os.path.isfile(file): data = open(file, "rb").read()
        else: self.send_error(404); return
        self.send_response(200); self.send_header("Content-Length", str(len(data))); self.end_headers(); self.wfile.write(data)

ThreadingHTTPServer(("127.0.0.1", int(sys.argv[1])), Releases).serve_forever()
