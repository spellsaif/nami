# Error Handling & Large Bodies

## `attempt`-Based Unwinding

Every request executes inside an `attempt` block. Calling `c.fail(...)` unwinds immediately to Nami's dispatcher and writes a JSON error payload:

```goose
c.fail(400, "missing_name");
// HTTP/1.1 400 Bad Request
// Content-Type: application/json
// {"error":"missing_name"}

c.fail(400, "bad_input", "missing id");
// {"error":"bad_input","detail":"missing id"}
```

Full signature:

```goose
c.fail(status, code, detail = "", challenge = "", retry = false)
```

- If `challenge` is non-empty, `WWW-Authenticate: <challenge>` is added.
- If `retry` is `true`, `Retry-After: 1` and `Connection: close` are added.
- If `status == 413`, `Connection: close` is added.

## Transparent Body Gathering (> 8 KB)

`goose-http` delivers request heads and bodies up to `Config.max_head` (`8192` bytes by default) in one `http::REQUEST` event.

When a handler calls `c.body(limit)` (or `c.req_json`, `c.form`, `c.form_part`):
1. **Small body (`<= max_head`):** returns immediately with zero extra copies.
2. **Large body (`> max_head` or chunked):**
   - Checks `limit` (fails with `413 {"error":"body_too_large"}` if too large).
   - Reserves space in `goose-http`'s bounded gather pool (fails with `503 {"error":"server_busy"}` and `Retry-After: 1` if full).
   - Unwinds the current `attempt` block while `goose-http` collects `http::BODY` chunks.
   - When `http::END` arrives with the assembled body, Nami re-dispatches the route with the full slice.
3. **Client disconnect mid-upload (`http::CLOSED`):** releases the gather reservation immediately so no pool budget leaks.

> **Note:** Because handlers can be entered twice for >8 KB bodies (once on `http::REQUEST` up to `c.body()`, and once on `http::END` with the full body), avoid irreversible side effects (like DB writes) **before** calling `c.body()` / `c.req_json()`.
