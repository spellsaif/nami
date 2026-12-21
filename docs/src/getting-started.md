# Installation & Quickstart

## Requirements

- [Goose](https://github.com/aardappel/goose) `v2026.4`
- A C compiler (`gcc`, `clang`, or MSVC on Windows)
- On Linux: `liburing-dev` (required by `goose-http`)

```sh
# Ubuntu / Debian
sudo apt-get update && sudo apt-get install -y liburing-dev
```

## Importing Nami

Goose fetches packages directly from GitHub by tag, and resolves package imports from your program's **root file**. Declare the matching `goose-http` version alongside `nami`:

```goose
import std;
import os;
import http from "github.com/kaitk/goose-http@v0.5.20";
import nami from "github.com/spellsaif/nami@v0.1.0";
```

> **Note:** Until `v0.1.0` is tagged in your checkout, local examples inside this repo use `import nami from "..";`.

## Minimal Server

```goose
import std;
import http from "github.com/kaitk/goose-http@v0.5.20";
import nami from "github.com/spellsaif/nami@v0.1.0";

inline fn routes(app: nami::App&) {
    app.get("/") { c =>
        c.text("Hello, Nami!");
    };

    app.get("/health") { c =>
        c.json_raw("{\"ok\":true}");
    };
}

thread_fn worker(cfg: http::Config) {
    let e = nami::serve(cfg) { app => routes(app); };
    if e.code != 0 { http::report(e); }
}

fn main() {
    http::exit_on_error(http::stop_on_signals());
    let cfg = http::Config { port: 8080, max_body: 1 << 20, .. };
    print("Nami listening on http://127.0.0.1:8080");
    http::run(cfg, worker);
}
```

## Building & Running

Multi-threaded `http::run` workers require compiling a native binary with `goose build`:

```sh
goose build server.goose
./server
```

Then test it:

```sh
curl http://127.0.0.1:8080/
# Hello, Nami!

curl http://127.0.0.1:8080/health
# {"ok":true}
```
