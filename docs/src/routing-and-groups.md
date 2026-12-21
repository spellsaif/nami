# Routing & Groups

Routes are registered inside an `inline fn` that takes `app: nami::App&`. Goose compiles the route tree directly into each worker's loop with zero heap allocation or closure overhead.

## HTTP Method Helpers

```goose
inline fn routes(app: nami::App&) {
    app.get("/ping") { c => c.text("pong"); };
    app.head("/ping") { c => c.status(200); };
    app.post("/items") { c => c.text("created", 201); };
    app.put("/items/:id") { c => c.text(c.param("id")); };
    app.patch("/items/:id") { c => c.text(c.param("id")); };
    app.del("/items/:id") { c => c.text(c.param("id")); };
    app.options("/items") { c => c.status(204); };

    app.any("/echo") { c => c.text(c.method()); };
    app.on("CUSTOM", "/x") { c => c.text("ok"); };
}
```

> **Tip:** `DELETE` uses `app.del(...)`. `HEAD` requests automatically suppress response bodies while keeping `Content-Length`.

## Path Parameters & Wildcards

- `:name` matches a single path segment: `/users/:id/posts/:post`
- `*name` matches the remainder of the path: `/files/*path`

Read them with `c.param("name")` or parse directly as an `i64` with `c.param_int("id")` (which fails with `400 {"error":"invalid_param"}` on invalid integers or overflow).

Dot-segments (`/..`, `/%2e%2e`, `/.`) are automatically rejected with `400 Bad Request` by `goose-http`'s router.

## Route Groups & Nesting

Use `app.group(prefix, fn_name)` or `app.group(prefix) { sub => ... }` to scope routes and middleware under a shared prefix:

```goose
inline fn routes(app: nami::App&) {
    app.group("/api") { api =>
        api.use(nami::timing("api"));
        api.use(nami::bearer("secret"));

        api.group("/v1") { v1 =>
            v1.get("/hello") { c => c.text("v1 hello"); };
        };

        api.get("/health") { c => c.text("ok"); };
    };

    app.get("/public") { c => c.text("no auth needed"); };
}
```

### Isolation Guarantees

When exiting a group that did not match the request:
- `router.path` is restored to the outer path.
- `out.common` and `common_start` are restored so group headers (`cors`, `bearer`, `timing`, `set_header`, `set_cookie`) never leak into overlapping groups, subsequent routes, or `app.not_found()`.
- The `TIMING` flag on `ex.mode` is restored when no route matched or began gathering inside the group.

## Fallback (`404`, `405`, `400`)

If no route matches, Nami calls `http::otherwise`, which handles:
- `404 Not Found`
- `405 Method Not Allowed` (with an `Allow` header)
- `204 No Content` for `OPTIONS` requests
- `400 Bad Request` for invalid/dot-segment paths

You can override the `404` response with `app.not_found()`:

```goose
app.not_found() { c =>
    c.fail(404, "not_found");
};
```

Bad paths (`400`) are still preserved even when `app.not_found()` is defined.
