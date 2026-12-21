# Middleware

Middleware runs in registration order before subsequent routes in the same scope (global or inside `app.group`).

## Built-in Middleware

### CORS — `nami::cors(...)`

```goose
app.use(nami::cors(
    origins = "*",
    methods = "GET, POST, PUT, DELETE, PATCH, OPTIONS",
    headers = "Content-Type, Authorization",
    credentials = false,
    max_age = 0,
));
```

- Pass a comma-separated allowlist (e.g., `"https://app.example, https://admin.example"`) to validate `Origin`. Disallowed origins fail with `403 {"error":"origin_forbidden"}`.
- Emits `Vary: Origin` for allowlists and for credentialed wildcard requests with an `Origin` header.
- Automatically handles `OPTIONS` preflight requests (`204 No Content`) when both `Origin` and `Access-Control-Request-Method` are present.
- An empty allowlist (`""`) rejects all requests carrying an `Origin` header.

### Bearer Auth — `nami::bearer(...)`

```goose
app.use(nami::bearer(token = "", realm = "api"));
```

- Validates `Authorization: Bearer <token>` (scheme match is case-insensitive).
- When `token` is empty, any valid non-empty Bearer token is accepted.
- Fails with `401 {"error":"unauthorized"}` and a `WWW-Authenticate: Bearer realm="..."` header (properly escaping `"` and `\` inside `realm`).

### Server-Timing — `nami::timing(...)`

```goose
app.use(nami::timing(metric = "app"));
```

- Reserves a fixed 12-byte `Server-Timing: <metric>;dur=            ` slot in `out.common`.
- After the handler completes, Nami patches the elapsed milliseconds **in place** without shifting the response body.
- Works both globally and inside `app.group(...)`, and preserves the start timestamp across >8 KB gathered bodies.

## Custom Inline Middleware

Use `app.use() { c => ... }` to add headers, check conditions, or short-circuit requests:

```goose
app.use() { c =>
    let _ = c.set_header("X-Powered-By", "nami");
    let key, ok = c.header("x-api-key");
    if !ok || key != "my-key" {
        c.fail(403, "forbidden");
    }
};
```

Because middleware runs inside the same `attempt` block as routes, calling `c.fail(...)` or sending a response (`c.text(...)`, `c.json(...)`, etc.) immediately stops downstream routes from executing.
