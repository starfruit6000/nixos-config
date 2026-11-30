#!/usr/bin/env python3
"""Host-side HTTP/HTTPS allowlist egress proxy for `agent-vm --fenced`.

Supports both OpenShell's `network_policies.<group>.endpoints[].host` schema
(so `/etc/openshell/policy.yaml` works directly) and simple `allow_domains`
wildcard lists. Hot-reloads policy edits without restarting the VM.
"""

import argparse
import fnmatch
import http.server
import os
import select
import socket
import socketserver
import sys
import urllib.parse
import yaml


class Policy:
    def __init__(self, path: str):
        self.path = path
        self._mtime = -1.0
        self.rules: list[tuple[str, int | None]] = []
        self._reload()

    def _reload(self):
        try:
            mtime = os.path.getmtime(self.path)
            if mtime == self._mtime:
                return
            with open(self.path, "r", encoding="utf-8") as f:
                data = yaml.safe_load(f) or {}

            rules: list[tuple[str, int | None]] = []

            for pat in data.get("allow_domains") or []:
                pat_s = str(pat).strip().lower()
                if pat_s:
                    rules.append((pat_s, None))

            net_policies = data.get("network_policies") or {}
            if isinstance(net_policies, dict):
                for group in net_policies.values():
                    if not isinstance(group, dict):
                        continue
                    for ep in group.get("endpoints") or []:
                        if not isinstance(ep, dict):
                            continue
                        host = str(ep.get("host", "")).strip().lower()
                        port = ep.get("port")
                        if host:
                            rules.append((host, int(port) if port is not None else None))

            self.rules = rules
            self._mtime = mtime
            print(
                f"[agent-vm-proxy] Loaded {len(rules)} rules from {self.path}",
                file=sys.stderr,
                flush=True,
            )
        except Exception as exc:
            print(f"[agent-vm-proxy] Failed to reload policy: {exc}", file=sys.stderr, flush=True)

    def is_allowed(self, host: str, port: int) -> bool:
        self._reload()
        host = host.strip().lower().rstrip(".")
        for pat, allowed_port in self.rules:
            if allowed_port is not None and allowed_port != port:
                continue
            if pat.startswith("*."):
                base = pat[2:]
                if host == base or host.endswith("." + base):
                    return True
            elif fnmatch.fnmatch(host, pat):
                return True
        return False


class ThreadingHTTPServer(socketserver.ThreadingMixIn, http.server.HTTPServer):
    daemon_threads = True
    allow_reuse_address = True


def make_handler(policy: Policy):
    class ProxyHandler(http.server.BaseHTTPRequestHandler):
        protocol_version = "HTTP/1.1"

        def log_message(self, fmt, *args):
            return

        def _deny(self, host: str, port: int):
            print(f"[agent-vm-proxy] DENY  {host}:{port}", file=sys.stderr, flush=True)
            body = f"Blocked by agent-vm policy: {host}:{port}\n".encode()
            self.send_response(403, "Forbidden")
            self.send_header("Content-Type", "text/plain")
            self.send_header("Content-Length", str(len(body)))
            self.send_header("Connection", "close")
            self.end_headers()
            self.wfile.write(body)

        def do_CONNECT(self):
            host, _, port_str = self.path.partition(":")
            port = int(port_str) if port_str.isdigit() else 443
            if not policy.is_allowed(host, port):
                self._deny(host, port)
                return

            print(f"[agent-vm-proxy] ALLOW CONNECT {host}:{port}", file=sys.stderr, flush=True)
            try:
                upstream = socket.create_connection((host, port), timeout=15)
            except OSError as exc:
                self.send_error(502, f"Upstream connect failed: {exc}")
                return

            self.send_response(200, "Connection Established")
            self.end_headers()

            client = self.connection
            sockets = [client, upstream]
            try:
                while True:
                    readable, _, errored = select.select(sockets, [], sockets, 60)
                    if errored or not readable:
                        break
                    for sock in readable:
                        data = sock.recv(65536)
                        if not data:
                            return
                        target = upstream if sock is client else client
                        target.sendall(data)
            except OSError:
                pass
            finally:
                upstream.close()

        def _handle_http(self):
            parsed = urllib.parse.urlsplit(self.path)
            host = parsed.hostname or self.headers.get("Host", "").split(":")[0]
            port = parsed.port or 80
            if not host or not policy.is_allowed(host, port):
                self._deny(host or "<empty>", port)
                return

            print(
                f"[agent-vm-proxy] ALLOW {self.command} {host}:{port}{parsed.path}",
                file=sys.stderr,
                flush=True,
            )
            path = parsed.path or "/"
            if parsed.query:
                path += "?" + parsed.query

            content_len = int(self.headers.get("Content-Length", "0") or "0")
            body = self.rfile.read(content_len) if content_len > 0 else b""

            try:
                upstream = socket.create_connection((host, port), timeout=15)
            except OSError as exc:
                self.send_error(502, f"Upstream connect failed: {exc}")
                return

            try:
                req_lines = [f"{self.command} {path} HTTP/1.1"]
                for k, v in self.headers.items():
                    if k.lower() in ("proxy-connection", "connection"):
                        continue
                    req_lines.append(f"{k}: {v}")
                req_lines.append("Connection: close")
                raw_req = ("\r\n".join(req_lines) + "\r\n\r\n").encode("latin-1") + body
                upstream.sendall(raw_req)

                while True:
                    chunk = upstream.recv(65536)
                    if not chunk:
                        break
                    self.wfile.write(chunk)
            except OSError:
                pass
            finally:
                upstream.close()

        do_GET = _handle_http
        do_POST = _handle_http
        do_PUT = _handle_http
        do_DELETE = _handle_http
        do_HEAD = _handle_http
        do_PATCH = _handle_http
        do_OPTIONS = _handle_http

    return ProxyHandler


def main():
    parser = argparse.ArgumentParser(description="Allowlist egress proxy for agent-vm")
    parser.add_argument("--policy", required=True, help="Path to policy YAML file")
    parser.add_argument("--host", default="127.0.0.1")
    parser.add_argument("--port", type=int, default=3128)
    args = parser.parse_args()

    policy = Policy(args.policy)
    server = ThreadingHTTPServer((args.host, args.port), make_handler(policy))
    try:
        server.serve_forever()
    except KeyboardInterrupt:
        pass
    finally:
        server.server_close()


if __name__ == "__main__":
    main()
