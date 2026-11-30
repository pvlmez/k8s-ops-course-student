"""Tiny web service used in Module 4 to compare a bad and a good Dockerfile.

Standard library only - nothing to install.

  GET /          JSON: app, version, hostname, the user it runs as
  GET /healthz   {"status": "ok"}

It logs one JSON line per request to stdout and shuts down cleanly on
SIGTERM, so `docker stop` is fast - IF the signal actually reaches it.
"""
import json
import os
import signal
import socket
import sys
import threading
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

PORT = int(os.environ.get("PORT", "8000"))
VERSION = os.environ.get("APP_VERSION", "dev")


def log(**fields):
    fields["time"] = time.strftime("%Y-%m-%dT%H:%M:%S%z")
    print(json.dumps(fields), flush=True)


class Handler(BaseHTTPRequestHandler):
    def do_GET(self):
        if self.path == "/healthz":
            body = {"status": "ok"}
        elif self.path == "/":
            body = {
                "app": "sample-app",
                "version": VERSION,
                "hostname": socket.gethostname(),
                "uid": os.getuid(),
                "user": "root" if os.getuid() == 0 else "non-root",
            }
        else:
            self.send_error(404)
            return
        data = json.dumps(body).encode()
        self.send_response(200)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(data)))
        self.end_headers()
        self.wfile.write(data)

    def log_request(self, code="-", size="-"):  # one JSON line per request, to stdout
        log(msg="request", method=self.command, path=self.path, status=int(code))

    def log_error(self, fmt, *args):  # already covered by log_request
        pass


def main():
    server = ThreadingHTTPServer(("0.0.0.0", PORT), Handler)

    def on_sigterm(signum, frame):
        log(msg="SIGTERM received, shutting down")
        threading.Thread(target=server.shutdown, daemon=True).start()

    signal.signal(signal.SIGTERM, on_sigterm)
    log(msg="listening", port=PORT, version=VERSION, pid=os.getpid(), uid=os.getuid())
    server.serve_forever()
    log(msg="stopped")
    return 0


if __name__ == "__main__":
    sys.exit(main())
