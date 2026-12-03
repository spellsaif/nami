import std;
import os;
import http from "github.com/kaitk/goose-http@v0.5.20";
import nami from "..";

struct CreateUser {
    name: const u8[:] = "",
    role: const u8[:] = "member",
}

struct User {
    id: i64,
    name: const u8[:],
    role: const u8[:],
}

struct Greeting {
    message: const u8[:],
    name: const u8[:],
}

inline fn api_routes(app: nami::App&) {
    app.use(nami::bearer());

    app.get("/users/:id") { c =>
        let id = c.param_int("id");
        let role, has_role = c.query("role");
        c.json(User {
            id: id,
            name: "Alice",
            role: if has_role && role.len > 0 { role } else { "member" },
        });
    };

    app.post("/users") { c =>
        let input = c.req_json<CreateUser>();
        if input.name.len == 0 { c.fail(400, "missing_name"); }
        c.json(User {
            id: 1,
            name: input.name,
            role: input.role,
        }, 201);
    };
}

inline fn routes(app: nami::App&) {
    app.use(nami::cors("*"));
    app.use(nami::timing());

    app.get("/") { c =>
        c.text("Hello, Nami!");
    };

    app.get("/greet") { c =>
        let name, ok = c.query("name");
        c.json(Greeting {
            message: "hello",
            name: if ok && name.len > 0 { name } else { "world" },
        });
    };

    app.group("/api", api_routes);
}

thread_fn worker(cfg: http::Config) {
    let e = nami::serve(cfg) { app => routes(app); };
    if e.code != 0 { http::report(e); }
}

fn parse_port() -> i32 {
    let argv = args();
    if argv.len < 2 { return 8080; }
    let port, ok = parse_int(argv[1]);
    guard ok && port > 0 && port <= 65535 else {
        write_stderr("invalid port\n");
        exit(2);
    }
    return port as i32;
}

fn main() {
    let port = parse_port();
    http::exit_on_error(http::stop_on_signals());
    let cfg = http::Config { port: port, max_body: 1 << 20, .. };
    print("Nami listening on http://127.0.0.1:", port);
    http::run(cfg, worker);
}
