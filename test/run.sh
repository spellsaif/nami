#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

case "$(uname -s)" in
    MINGW*|MSYS*|CYGWIN*) EXE=".exe" ;;
    *) EXE="" ;;
esac

PYTHON="$(command -v python3 || command -v python)"

for f in nami.goose context.goose middleware.goose json.goose testing.goose examples/*.goose test/*.goose; do
    goose check "$f"
done

for suite in router_test context_test json_test body_test edge_test; do
    goose build "test/${suite}.goose"
    "./test/${suite}${EXE}"
done

goose build test/live_server.goose

LIVE_SERVER="./test/live_server${EXE}" "$PYTHON" - <<'PY'
import http.client
import json
import os
import socket
import subprocess
import time

with socket.socket() as s:
    s.bind(("127.0.0.1", 0))
    port = s.getsockname()[1]

proc = subprocess.Popen(
    [os.environ["LIVE_SERVER"], str(port)],
    stdout=subprocess.PIPE,
    stderr=subprocess.PIPE,
)

try:
    deadline = time.time() + 5.0
    while time.time() < deadline:
        try:
            with socket.create_connection(("127.0.0.1", port), timeout=0.2):
                break
        except OSError:
            time.sleep(0.05)
    else:
        raise RuntimeError("live_server did not start in time")

    # 1. Keep-alive reuse across GET, JSON POST, Set-Cookie, and custom 404
    conn = http.client.HTTPConnection("127.0.0.1", port, timeout=5)
    conn.request("GET", "/ping")
    r1 = conn.getresponse()
    assert r1.status == 200 and r1.read() == b"pong"
    assert "req;dur=" in (r1.getheader("Server-Timing") or "") or "app;dur=" in (r1.getheader("Server-Timing") or "")
    assert r1.getheader("Access-Control-Allow-Origin") == "*"

    conn.request("POST", "/json", body=b'{"name":"nami","count":3}', headers={"Content-Type": "application/json"})
    r2 = conn.getresponse()
    assert r2.status == 201 and json.loads(r2.read()) == {"name": "nami", "count": 3}

    conn.request("GET", "/cookie")
    r3 = conn.getresponse()
    assert r3.status == 200 and r3.read() == b"cookie-ok"
    assert "sid=live123" in (r3.getheader("Set-Cookie") or "")

    conn.request("GET", "/does-not-exist")
    r4 = conn.getresponse()
    assert r4.status == 404 and json.loads(r4.read()) == {"error": "not_found"}

    # 2. >8KB Content-Length gathered body over real TCP (http::REQUEST -> http::BODY -> http::END)
    big = b"x" * 16384
    conn.request("POST", "/echo", body=big, headers={"Content-Type": "text/plain"})
    r5 = conn.getresponse()
    assert r5.status == 200 and r5.read() == big

    # 3. >8KB Chunked gathered body over real TCP
    with socket.create_connection(("127.0.0.1", port), timeout=5) as sock:
        chunk_req = bytearray(b"POST /echo HTTP/1.1\r\nHost: localhost\r\nTransfer-Encoding: chunked\r\nConnection: close\r\n\r\n")
        for _ in range(4):
            part = b"y" * 3000
            chunk_req += f"{len(part):x}\r\n".encode() + part + b"\r\n"
        chunk_req += b"0\r\n\r\n"
        sock.sendall(chunk_req)
        resp = b""
        while True:
            d = sock.recv(4096)
            if not d:
                break
            resp += d
        head, _, body = resp.partition(b"\r\n\r\n")
        assert b"200 OK" in head and body == b"y" * 12000

    # 4. Mid-gather client disconnect (exercises http::CLOSED cleanup)
    with socket.create_connection(("127.0.0.1", port), timeout=5) as sock:
        sock.sendall(b"POST /echo HTTP/1.1\r\nHost: localhost\r\nContent-Length: 20000\r\n\r\n" + b"z" * 1000)
        time.sleep(0.05)

    # Server still healthy after abrupt client close
    conn.request("GET", "/ping")
    r6 = conn.getresponse()
    assert r6.status == 200 and r6.read() == b"pong"
    conn.close()
    print("live_test: ok")
finally:
    proc.terminate()
    proc.wait(timeout=5)
PY
