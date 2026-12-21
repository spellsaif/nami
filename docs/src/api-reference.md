# API Reference

## Server & Testing

- `nami::serve(cfg: http::Config) { app => ... } -> http::Error`
- `nami::serve_one(text: const u8[:], cfg: http::Config = http::Config { .. }) { app => ... } -> u8[>..]`

## Routing (`App`)

- `app.get(pat) { c => ... }`
- `app.head(pat) { c => ... }`
- `app.post(pat) { c => ... }`
- `app.put(pat) { c => ... }`
- `app.del(pat) { c => ... }`
- `app.patch(pat) { c => ... }`
- `app.options(pat) { c => ... }`
- `app.any(pat) { c => ... }`
- `app.on(method, pat) { c => ... }`
- `app.not_found() { c => ... }`
- `app.group(prefix, fn_name)`
- `app.group(prefix) { sub => ... }`

## Middleware

- `app.use() { c => ... }`
- `app.use(nami::cors(origins = "*", methods = "GET, POST, PUT, DELETE, PATCH, OPTIONS", headers = "Content-Type, Authorization", credentials = false, max_age = 0))`
- `app.use(nami::bearer(token = "", realm = "api"))`
- `app.use(nami::timing(metric = "app"))`

## Context (`c`)

### Request
- `c.method() -> const u8[:]`
- `c.path() -> const u8[:]`
- `c.param(name) -> const u8[:]`
- `c.param_int(name) -> i64`
- `c.query(name) -> const u8[:], bool`
- `c.query_int(name) -> i64, bool`
- `c.header(name) -> const u8[:], bool`
- `c.cookie(name) -> const u8[:], bool`
- `c.bearer() -> const u8[:], bool`
- `c.body(limit = BODY_LIMIT) -> const u8[:]`
- `c.form(name, limit = BODY_LIMIT) -> const u8[:], bool`
- `c.form_part(name, limit = BODY_LIMIT) -> const u8[:], const u8[:], bool`
- `c.req_json<T>(limit = BODY_LIMIT) -> T`
- `c.req_json(out, limit = BODY_LIMIT)`

### Response
- `c.text(body, status = 200)`
- `c.html(body, status = 200)`
- `c.json(value, status = 200)`
- `c.json_raw(body, status = 200)`
- `c.bytes(content_type, body, status = 200)`
- `c.status(code)`
- `c.redirect(location, status = 302)`
- `c.set_header(name, value) -> bool`
- `c.set_cookie(cookie: http::Cookie) -> bool`
- `c.set_cookie(name, value, max_age = -1, path = "/", http_only = true, secure = false, same_site = "Lax") -> bool`
- `c.clear_cookie(name, path = "/", http_only = true, secure = false, same_site = "Lax") -> bool`
- `c.fail(status, code, detail = "", challenge = "", retry = false)`
