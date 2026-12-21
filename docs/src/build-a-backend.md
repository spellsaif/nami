# Build a Backend Server

This walkthrough builds a realistic JSON API backend using every core piece of Nami:
- Global middleware (`cors` and `timing`)
- Scoped route groups with `bearer` authentication
- Path params (`c.param_int`), query params (`c.query`), and typed JSON bodies (`c.req_json<T>()`)
- Validation and structured error responses (`c.fail`)
- Custom `404` fallback (`app.not_found`)
- A socketless test using `nami::serve_one`

## Complete Server

```goose
import std;
import os;
import http from "github.com/kaitk/goose-http@v0.5.20";
import nami from "github.com/spellsaif/nami@v0.1.0";

struct CreateUser {
    name: const u8[:] = "",
    role: const u8[:] = "member",
}

struct User {
    id: i64,
    name: const u8[:],
    role: const u8[:],
}

struct Health {
    ok: bool,
    service: const u8[:],
}

inline fn users_routes(app: nami::App&) {
    app.get("/") { c =>
        let role, has_role = c.query("role");
        c.json(User {
            id: 1,
            name: "Alice",
            role: if has_role && role.len > 0 { role } else { "member" },
        });
    };

    app.get("/:id") { c =>
        let id = c.param_int("id"); // fails with 400 invalid_param if not an i64
        c.json(User {
            id: id,
            name: "Alice",
            role: "member",
        });
    };

    app.post("/") { c =>
        let input = c.req_json<CreateUser>(); // fails with 400 invalid_json on bad JSON
        if input.name.len == 0 {
            c.fail(400, "missing_name", "name must not be empty");
        }
        c.json(User {
            id: 2,
            name: input.name,
            role: input.role,
        }, 201);
    };
}

inline fn api_routes(app: nami::App&) {
    app.use(nami::bearer("dev-secret", "api"));
    app.group("/users", users_routes);
}

inline fn routes(app: nami::App&) {
    app.use(nami::cors("*"));
    app.use(nami::timing("app"));

    app.get("/health") { c =>
        c.json(Health { ok: true, service: "my-api" });
    };

    app.group("/api", api_routes);

    app.not_found() { c =>
        c.fail(404, "not_found");
    };
}

thread_fn worker(cfg: http::Config) {
    let e = nami::serve(cfg) { app => routes(app); };
    if e.code != 0 { http::report(e); }
}

fn main() {
    let argv = args();
    var port: i32 = 8080;
    if argv.len >= 2 {
        let p, ok = parse_int(argv[1]);
        guard ok && p > 0 && p <= 65535 else {
            write_stderr("invalid port\n");
            exit(2);
        }
        port = p as i32;
    }
    http::exit_on_error(http::stop_on_signals());
    let cfg = http::Config { port: port, max_body: 1 << 20, .. };
    print("Listening on http://127.0.0.1:", port);
    http::run(cfg, worker);
}
```

## Try It with `curl`

```sh
# Health check (public)
curl http://127.0.0.1:8080/health

# Protected route without token -> 401
curl -i http://127.0.0.1:8080/api/users/42

# Protected route with Bearer token -> 200
curl -H "Authorization: Bearer dev-secret" http://127.0.0.1:8080/api/users/42

# Create user with JSON -> 201
curl -X POST http://127.0.0.1:8080/api/users \
  -H "Authorization: Bearer dev-secret" \
  -H "Content-Type: application/json" \
  -d '{"name":"Bob","role":"admin"}'

# Missing route -> 404 {"error":"not_found"}
curl -i http://127.0.0.1:8080/nope
```

## Test Without Starting a Server

Because `routes` is just an `inline fn`, you can test it directly in memory with `nami::serve_one`:

```goose
fn test_create_user() {
    let body = "{\"name\":\"Bob\",\"role\":\"admin\"}";
    var req: u8[>..] = [];
    format(req,
           "POST /api/users HTTP/1.1\r\n",
           "Authorization: Bearer dev-secret\r\n",
           "Content-Type: application/json\r\n",
           "Content-Length: ", body.len, "\r\n\r\n",
           body);
    let res = nami::serve_one(req) { app => routes(app); };
    assert(starts_with(res, "HTTP/1.1 201 Created\r\n"));
}
```
