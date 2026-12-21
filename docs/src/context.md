# Context (Request & Response)

Every route handler and custom middleware receives `c: Context&`.

## Request Helpers

Slices returned by request helpers borrow the request buffer or the per-request scratch buffer for the handler's lifetime.

| Helper | Return | Notes |
| --- | --- | --- |
| `c.method()` | `const u8[:]` | HTTP method (e.g. `"GET"`) |
| `c.path()` | `const u8[:]` | Request path without query string |
| `c.param(name)` | `const u8[:]` | Path parameter (`:id` or `*path`) |
| `c.param_int(name)` | `i64` | Fails with `400 invalid_param` on invalid int or overflow |
| `c.query(name)` | `const u8[:], bool` | Extracts and percent-decodes (`+` as space) |
| `c.query_int(name)` | `i64, bool` | Parses query param as `i64` |
| `c.header(name)` | `const u8[:], bool` | Case-insensitive header lookup |
| `c.cookie(name)` | `const u8[:], bool` | Reads a cookie from `Cookie` header |
| `c.bearer()` | `const u8[:], bool` | Extracts Bearer token from `Authorization` |
| `c.body(limit = BODY_LIMIT)` | `const u8[:]` | Default `BODY_LIMIT` is `1048576` (1 MiB) |
| `c.form(name, limit = BODY_LIMIT)` | `const u8[:], bool` | Key lookup in `application/x-www-form-urlencoded` body |
| `c.form_part(name, limit = BODY_LIMIT)` | `const u8[:], const u8[:], bool` | Returns `(part_body, part_headers, found)` for `multipart/form-data` |
| `c.req_json<T>(limit = BODY_LIMIT)` | `T` | Parses JSON object into default-initialized `T` |
| `c.req_json(out, limit = BODY_LIMIT)` | void | Parses JSON into existing struct or `[>..]` array |

## Response Helpers

Only the **first** response written for a request takes effect; subsequent response or `c.fail` calls are ignored.

| Helper | Notes |
| --- | --- |
| `c.text(body, status = 200)` | `Content-Type: text/plain` |
| `c.html(body, status = 200)` | `Content-Type: text/html; charset=utf-8` |
| `c.json(value, status = 200)` | Compile-time serialized `application/json` |
| `c.json_raw(body, status = 200)` | Pre-serialized `application/json` |
| `c.bytes(content_type, body, status = 200)` | Arbitrary content type and bytes |
| `c.status(code)` | Empty body with status code (e.g. `204`, `202`) |
| `c.redirect(location, status = 302)` | Validates `location`; fails with `500 invalid_redirect` on bad bytes |
| `c.set_header(name, value) -> bool` | Rejects CRLF, control bytes, invalid names, and trailing spaces |
| `c.set_cookie(cookie: http::Cookie) -> bool` | Full `http::Cookie` struct |
| `c.set_cookie(name, value, max_age = -1, path = "/", http_only = true, secure = false, same_site = "Lax") -> bool` | Shorthand `Set-Cookie` |
| `c.clear_cookie(name, path = "/", http_only = true, secure = false, same_site = "Lax") -> bool` | Expires a cookie with `Max-Age=0` |
| `c.fail(status, code, detail = "", challenge = "", retry = false)` | Unwinds immediately and sends JSON error |

> **Important:** Set headers and cookies (`c.set_header`, `c.set_cookie`, `c.clear_cookie`) **before** calling `c.text`, `c.json`, etc. Headers added after the response has started are ignored.
