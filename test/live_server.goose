import std;
import os;
import http from "github.com/kaitk/goose-http@v0.5.20";
import nami from "..";

struct Item {
    name: const u8[:] = "",
    count: i64 = 0,
}

inline fn routes(app: nami::App&) {
    app.use(nami::cors("*"));
    app.use(nami::timing());

    app.get("/ping") { c =>
        c.text("pong");
    };

    app.post("/echo") { c =>
        c.text(c.body(65536));
    };

    app.post("/json") { c =>
        let item = c.req_json<Item>();
        c.json(item, 201);
    };

    app.get("/cookie") { c =>
        let _ = c.set_cookie("sid", "live123", 60);
        c.text("cookie-ok");
    };

    app.not_found() { c =>
        c.json_raw("{\"error\":\"not_found\"}", 404);
    };
}

thread_fn worker(cfg: http::Config) {
    let e = nami::serve(cfg) { app => routes(app); };
    if e.code != 0 { http::report(e); }
}

fn main() {
    let argv = args();
    var port: i32 = 18080;
    if argv.len >= 2 {
        let p, ok = parse_int(argv[1]);
        guard ok && p > 0 && p <= 65535 else { exit(2); }
        port = p as i32;
    }
    http::exit_on_error(http::stop_on_signals());
    let cfg = http::Config { port: port, workers: 1, max_body: 65536, .. };
    http::run(cfg, worker);
}
