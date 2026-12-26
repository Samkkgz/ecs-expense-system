#!/usr/bin/env python3
import json
import sys
import threading
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib.parse import parse_qs, urlparse


PORT = int(sys.argv[1])
LOCK = threading.Lock()
STATE = {"uploads": [], "rpc": []}


class Handler(BaseHTTPRequestHandler):
    def log_message(self, _format, *_args):
        return

    def _read_body(self):
        length = int(self.headers.get("Content-Length", "0"))
        return self.rfile.read(length) if length else b""

    def _json(self, status, value):
        body = json.dumps(value).encode("utf-8")
        self.send_response(status)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def do_GET(self):
        parsed = urlparse(self.path)
        if parsed.path in ("/rest/v1/", "/rest/v1"):
            self._json(200, {})
            return
        if parsed.path == "/__state":
            with LOCK:
                self._json(200, STATE)
            return
        if parsed.path == "/rest/v1/profiles":
            self._json(200, [{"id": "test-user-id"}])
            return
        if parsed.path == "/rest/v1/invoices":
            query = parse_qs(parsed.query)
            filename = (query.get("original_filename") or [""])[0]
            size = (query.get("file_size") or [""])[0]
            invoice_number = (query.get("invoice_number") or [""])[0]
            matched = False
            with LOCK:
                if invoice_number == "eq.26117000001150356644":
                    matched = True
                for item in STATE["rpc"]:
                    if (
                        filename
                        and filename == f"eq.{item['p_original_filename']}"
                        and size == f"eq.{item['p_file_size']}"
                    ):
                        matched = True
            self._json(200, [{"id": 1}] if matched else [])
            return
        self._json(404, {"error": "not found"})

    def do_POST(self):
        body = self._read_body()
        if self.path.startswith("/storage/v1/object/invoices/"):
            with LOCK:
                STATE["uploads"].append(
                    {
                        "path": self.path,
                        "content_type": self.headers.get("Content-Type"),
                        "size": len(body),
                        "has_apikey": bool(self.headers.get("apikey")),
                    }
                )
            self._json(200, {})
            return
        if self.path == "/rest/v1/rpc/insert_invoice":
            with LOCK:
                STATE["rpc"].append(json.loads(body.decode("utf-8")))
            self._json(201, {})
            return
        self._json(404, {"error": "not found"})


if __name__ == "__main__":
    ThreadingHTTPServer(("127.0.0.1", PORT), Handler).serve_forever()
