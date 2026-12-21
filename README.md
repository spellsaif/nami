<p align="center">
  <img src="https://raw.githubusercontent.com/spellsaif/nami/refs/heads/master/logo.png" alt="Nami logo" width="200" />
</p>

# Nami

Nami is a minimal HTTP backend framework for the [Goose](https://github.com/aardappel/goose) programming language, built on top of [`goose-http`](https://github.com/kaitk/goose-http).

It gives routes a compact `app` and `c` (`Context`) API with zero runtime closure allocation, bounded body gathering above `8 KB`, compile-time struct JSON serialization and parsing, `attempt`-based error unwinding, and socketless in-process testing.

## Why Nami

Goose compiles native binaries without a garbage collector or heap-allocated closures. Nami wraps `goose-http`'s thread-per-core event loop (`io_uring` on Linux, `epoll`, `kqueue`, and `IOCP`) in a familiar route-and-context ergonomics layer without giving up zero-allocation dispatch.

## Requirements

- [Goose](https://github.com/aardappel/goose) `v2026.4`
- A C compiler (`gcc` or `clang`)
- On Linux, `liburing-dev` (required by `goose-http`)

## Quickstart

Goose resolves package imports from the program's root file, so declare the exact matching `http` version (`goose-http@v0.5.20`) alongside `nami@v0.1.0`. Below is a complete server example (local checkout version in [examples/hello.goose](examples/hello.goose)):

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

fn main() {
    http::exit_on_error(http::stop_on_signals());
    let cfg = http::Config { port: 8080, max_body: 1 << 20, .. };
    print("Nami listening on http://127.0.0.1:8080");
    http::run(cfg, worker);
}
```

Build and run the bundled example (accepts an optional port argument, defaulting to `8080`):

```sh
goose build examples/hello.goose
./examples/hello 8080
```

> Multi-threaded `http::run` workers require compiling with `goose build` rather than in-process `goose run`.

## How Nami Works

1. **Inline route dispatch.** `app.get`, `app.post`, `app.group`, and `app.use` are `inline fn` generics that accept trailing code blocks. Goose compiles the route tree directly into each worker's loop without allocating closures on the heap.
2. **Scoped route groups.** `app.group(prefix, ...)` strips the prefix from `cx.router.path`, saves `cx.out.common` on entry, runs the group block, and restores both on exit so group middleware (`cors`, `bearer`, `set_header`) stays isolated from sibling and parent routes.
3. **Unwinding with `attempt`.** Every request runs inside an `attempt` block. Calling `c.fail(...)` unwinds immediately to Nami's dispatcher, which writes a JSON error payload and marks the request responded.
4. **Transparent body gathering.** Requests up to `Config.max_head` (`8192` bytes) are passed straight to the handler on the initial `http::REQUEST` event. When `c.body()` sees a larger `Content-Length` or chunked body, it reserves space in `goose-http`'s bounded gather pool and unwinds `attempt`. Once `http::END` arrives with the full body, Nami re-dispatches the route with the assembled slice.
5. **Compile-time JSON reflection.** `c.json(value)` and `c.req_json<T>()` walk struct fields at compile time using Goose's `const for <N, A> in fields<T>` and `rank: i32` vs `rank: f64` overload resolution, escaping output strings with `http::json_string`.
6. **In-place timing.** `nami::timing()` reserves a fixed `Server-Timing` duration slot in `c.out.common`. After the handler writes its response, `nami::serve` patches the elapsed milliseconds in place without shifting the response body.

## Public API Reference

### Server and Testing

- `nami::serve(cfg: http::Config) { app => ... } -> http::Error`: Runs the stateful `http::serve` loop per worker thread, dispatching requests through `routed`, patching `Server-Timing`, and falling back to `http::otherwise` (`404`, `405` with `Allow`, `400` on dot-segments).
- `nami::serve_one(text: const u8[:], cfg: http::Config = http::Config { .. }) { app => ... } -> u8[>..]`: Executes a single raw HTTP request in memory without sockets and returns the raw HTTP response bytes. Inserts `Host: localhost` on `HTTP/1.1` inputs that omit `Host`.

### Routing (`App`)

- `app.get(pat) { c => ... }`
- `app.head(pat) { c => ... }`
- `app.post(pat) { c => ... }`
- `app.put(pat) { c => ... }`
- `app.del(pat) { c => ... }`
- `app.patch(pat) { c => ... }`
- `app.options(pat) { c => ... }`
- `app.any(pat) { c => ... }`: Matches any HTTP method for `pat`.
- `app.on(method, pat) { c => ... }`: Matches any HTTP method and pattern (`:param` and `*wildcard` segments).
- `app.not_found() { c => ... }`: Handles unmatched routes (preserving `400` responses on bad/dot-segment paths).
- `app.group(prefix, fn_name)` and `app.group(prefix) { sub => ... }`: Scopes routes under `prefix` and isolates middleware headers.

### Middleware

- `app.use() { c => ... }`: Runs a custom inline middleware block before subsequent routes (can set headers, short-circuit with a response, or `c.fail(...)`).
- `app.use(nami::cors(origins = "*", methods = "GET, POST, PUT, DELETE, PATCH, OPTIONS", headers = "Content-Type, Authorization", credentials = false, max_age = 0))`: Validates `Origin` (returning `403` `origin_forbidden` on mismatch), emits `Vary: Origin` for origin allowlists (or credentialed wildcard requests with `Origin`), and handles CORS `OPTIONS` preflight requests (`204`) when `Origin` and `Access-Control-Request-Method` are present.
- `app.use(nami::bearer(token = "", realm = "api"))`: Checks `Authorization: Bearer <token>` via `http::bearer`, returning `401` `unauthorized` with `WWW-Authenticate` on failure. When `token` is empty, any valid non-empty Bearer token68 is accepted.
- `app.use(nami::timing(metric = "app"))`: Records a `Server-Timing` header and patches elapsed milliseconds in place after the handler finishes, preserving the start timestamp across >8 KB gathered bodies.

### Context (`c`)

Request helpers (returned slices borrow the request buffer or per-request scratch buffer for the handler's lifetime):

- `c.method() -> const u8[:]`
- `c.path() -> const u8[:]`
- `c.param(name) -> const u8[:]`
- `c.param_int(name) -> i64`: Parses a path parameter as `i64`, failing with `400` `invalid_param` on non-integers.
- `c.query(name) -> const u8[:], bool`: Extracts and percent-decodes a query parameter (`+` as space).
- `c.query_int(name) -> i64, bool`: Parses a query parameter as `i64`.
- `c.header(name) -> const u8[:], bool`
- `c.cookie(name) -> const u8[:], bool`
- `c.bearer() -> const u8[:], bool`
- `c.body(limit = BODY_LIMIT) -> const u8[:]`: Returns the full request body (default `BODY_LIMIT` is `1048576` bytes), gathering bodies larger than `Config.max_head`. Fails with `413` `body_too_large` above `limit`, or `503` `server_busy` with `Retry-After: 1` if the worker gather pool is full.
- `c.form(name, limit = BODY_LIMIT) -> const u8[:], bool`: Extracts and decodes a key from an `application/x-www-form-urlencoded` body.
- `c.form_part(name, limit = BODY_LIMIT) -> const u8[:], const u8[:], bool`: Extracts a named part's body and headers from a `multipart/form-data` request (failing with `415` or `400` on invalid multipart payloads).
- `c.req_json<T>(limit = BODY_LIMIT) -> T`: Parses a JSON object into a default-initialized struct `T`, decoding escaped keys, skipping unknown keys, rejecting invalid UTF-16 surrogates, and failing with `400` `invalid_json` on syntax, range, or type errors.
- `c.req_json(out, limit = BODY_LIMIT)`: Populates an existing struct or dynamic array `[>..]` `out` in place (use this form when `T` is a top-level array or contains `[>..]` array fields).

Response helpers (subsequent response calls after the first are ignored):

- `c.text(body, status = 200)`
- `c.html(body, status = 200)`
- `c.json(value, status = 200)`: Serializes structs, primitives, strings, nested structs, and arrays. Override serialization per type by defining `fn nami::to_json(v: const MyType&, out: u8[>..]&)`.
- `c.json_raw(body, status = 200)`: Writes pre-serialized `application/json` bytes directly.
- `c.bytes(content_type, body, status = 200)`
- `c.status(code)`
- `c.redirect(location, status = 302)`: Validates `location` as a safe header value before sending, failing with `500` `invalid_redirect` on invalid bytes.
- `c.set_header(name, value) -> bool`: Appends a response header via `http::field` and rejects CRLF/control bytes.
- `c.set_cookie(cookie: http::Cookie) -> bool` and `c.set_cookie(name, value, max_age = -1, path = "/", http_only = true, secure = false, same_site = "Lax") -> bool`: Appends a `Set-Cookie` response header via `http::set_cookie`.
- `c.clear_cookie(name, path = "/", http_only = true, secure = false, same_site = "Lax") -> bool`: Expires a cookie immediately by setting `Max-Age=0`.
- `c.fail(status, code, detail = "", challenge = "", retry = false)`: Unwinds the handler and writes `{"error":code}` (with optional `"detail"`).

## Testing

Run the full suite (typechecks all `.goose` files, builds and runs all 4 socketless test binaries, and runs the live TCP integration tests against `test/live_server.goose`):

```sh
./test/run.sh
```

Or typecheck and run individual suites manually:

```sh
for f in examples/*.goose test/*.goose; do
    goose check "$f"
done
goose build test/router_test.goose && ./test/router_test
goose build test/context_test.goose && ./test/context_test
goose build test/json_test.goose && ./test/json_test
goose build test/body_test.goose && ./test/body_test
```

## Documentation

Full guides, backend tutorial, API reference, `goose-http` upgrade notes, and roadmap live in the mdBook under [`docs/`](docs/src/SUMMARY.md).

```sh
mdbook serve docs --open
```

## License

MIT — see [LICENSE](LICENSE).

## Credits and Prior Art

- [Goose](https://github.com/aardappel/goose) for the language, runtime, compile-time struct reflection (`fields<T>`, `const for`), and `attempt` unwinding.
- [`goose-http`](https://github.com/kaitk/goose-http) for the `io_uring`/epoll/kqueue/IOCP HTTP transport, zero-allocation router, header validation, SIMD JSON escaping, and bounded gather pool.
- [Hono](https://github.com/honojs/hono) and [Express.js](https://github.com/expressjs/express) for the `app` routing, `c` context, middleware, and group API design inspiration.
- [`plod`](https://github.com/kaitk/plod) for the `rank: i32` vs `rank: f64` overload resolution pattern used in Nami's JSON serializer.
