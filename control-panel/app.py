import html
import http.client
import json
import os
import urllib.parse
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

PROXY = urllib.parse.urlparse(os.environ.get("DOCKER_SOCKET_PROXY", "http://socket-proxy:2375"))
PROJECT = os.environ.get("COMPOSE_PROJECT", "youkai")


def api(path):
    conn = http.client.HTTPConnection(PROXY.hostname, PROXY.port or 2375, timeout=10)
    conn.request("GET", path)
    resp = conn.getresponse()
    return resp.status, resp.read()


def project_containers():
    filt = urllib.parse.quote(json.dumps({"label": [f"com.docker.compose.project={PROJECT}"]}))
    status, body = api(f"/containers/json?all=1&filters={filt}")
    if status != 200:
        return []
    return json.loads(body)


def service_names(containers):
    return {c["Labels"].get("com.docker.compose.service") for c in containers} - {None}


def tailscale_healthy():
    for c in project_containers():
        if c["Labels"].get("com.docker.compose.service") == "tailscale":
            status, body = api(f"/containers/{c['Id']}/json")
            if status != 200:
                return False
            return json.loads(body)["State"].get("Health", {}).get("Status") == "healthy"
    return False


def demux(raw):
    # Docker multiplexes stdout/stderr with an 8-byte header per frame.
    out = bytearray()
    i = 0
    while i + 8 <= len(raw):
        size = int.from_bytes(raw[i + 4 : i + 8], "big")
        out += raw[i + 8 : i + 8 + size]
        i += 8 + size
    return bytes(out)


def logs(service, containers):
    for c in containers:
        if c["Labels"].get("com.docker.compose.service") == service:
            status, body = api(f"/containers/{c['Id']}/logs?stdout=1&stderr=1&tail=100")
            return demux(body) if status == 200 else b""
    return None


def index_page():
    containers = project_containers()
    ready = tailscale_healthy()
    banner = "Ready" if ready else "NOT READY: Tailscale is not authenticated"
    rows = []
    for c in sorted(containers, key=lambda c: c["Labels"].get("com.docker.compose.service", "")):
        svc = c["Labels"].get("com.docker.compose.service", "?")
        rows.append(
            "<tr><td>{svc}</td><td>{state}</td><td>{status}</td>"
            '<td><a href="/logs/{svc}">logs</a></td></tr>'.format(
                svc=html.escape(svc),
                state=html.escape(c.get("State", "")),
                status=html.escape(c.get("Status", "")),
            )
        )
    return (
        "<!doctype html><title>youkai</title>"
        f"<h1>{html.escape(banner)}</h1>"
        "<table border=1><tr><th>service</th><th>state</th><th>status</th><th></th></tr>"
        + "".join(rows)
        + "</table>"
    ).encode()


class Handler(BaseHTTPRequestHandler):
    def _send(self, code, body, ctype):
        self.send_response(code)
        self.send_header("Content-Type", ctype)
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def do_GET(self):
        if self.path == "/healthz":
            if tailscale_healthy():
                self._send(200, b"ready", "text/plain")
            else:
                self._send(503, b"not ready", "text/plain")
        elif self.path == "/":
            self._send(200, index_page(), "text/html; charset=utf-8")
        elif self.path.startswith("/logs/"):
            service = self.path[len("/logs/"):]
            containers = project_containers()
            if service not in service_names(containers):
                self._send(404, b"unknown service", "text/plain")
            else:
                self._send(200, logs(service, containers) or b"", "text/plain; charset=utf-8")
        else:
            self._send(404, b"not found", "text/plain")

    def log_message(self, *args):
        pass


if __name__ == "__main__":
    ThreadingHTTPServer(("0.0.0.0", 8000), Handler).serve_forever()
