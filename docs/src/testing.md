# Testing

## Socketless In-Process Tests (`nami::serve_one`)

`nami::serve_one` feeds raw HTTP bytes through the exact same parser, router, middleware, body-gather, and response code paths as `nami::serve` — with no sockets or threads:

```goose
import std;
import http from "github.com/kaitk/goose-http@v0.5.20";
import nami from "..";

inline fn routes(app: nami::App&) {
    app.get("/ping") { c => c.text("pong"); };
}

fn main() {
    let res = nami::serve_one("GET /ping HTTP/1.1\r\n\r\n") { app => routes(app); };
    assert(starts_with(res, "HTTP/1.1 200 OK\r\n"));
    let sep = find(res, "\r\n\r\n");
    assert(res[sep + 4..] == "pong");
    print("ok");
}
```

For `HTTP/1.1` inputs that omit a `Host` header, `serve_one` automatically inserts `Host: localhost` to satisfy RFC 9112.

## Running the Full Test Suite

```sh
./test/run.sh
```

`test/run.sh` runs:
1. `goose check` on all core files, examples, and tests.
2. All 5 socketless test binaries:
   - `test/router_test.goose`
   - `test/context_test.goose`
   - `test/json_test.goose`
   - `test/body_test.goose`
   - `test/edge_test.goose` (boundary, RFC 8259, and audit regression tests)
3. `test/live_server.goose` over real TCP (keep-alive reuse, >8 KB `Content-Length`, >8 KB chunked, mid-gather disconnect recovery).

## Cross-Platform CI

GitHub Actions (`.github/workflows/ci.yml`) runs `./test/run.sh` on:
- `ubuntu-latest` (`goose-v2026.4-linux-x64` + `liburing-dev`)
- `macos-latest` (`goose-v2026.4-macos-arm64`)
- `windows-latest` (`goose-v2026.4-windows-x64` + MSVC)
