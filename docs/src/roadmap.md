# Roadmap & Not Yet Implemented

Nami is intentionally minimal at `v0.1.0`. Below is the honest list of features and improvements **not yet implemented**.

## Core Framework & Middleware

- [ ] **Request locals / typed context state** — passing parsed auth user or request-scoped data from middleware into route handlers.
- [ ] **Request logger middleware** — structured logging of method, path, status, latency, and bytes sent.
- [ ] **Request ID middleware** — read/generate `X-Request-Id` and echo it in responses.
- [ ] **Security headers middleware** — convenient defaults for `X-Content-Type-Options`, `X-Frame-Options`, `Referrer-Policy`, etc.
- [ ] **Rate limiting middleware** — per-IP or per-key token bucket / fixed window.
- [ ] **Static file serving (`c.file` / `app.static`)** — wrap `goose-http`'s `serve_cached` with MIME types, ETag/caching, and path-traversal protection.
- [ ] **Compression middleware / integration** — expose `goose-http`'s gzip/brotli/zstd compression options easily.
- [ ] **CSRF protection helper** — origin/token verification helper for cookie-authenticated apps.
- [ ] **SSE / streaming response helpers** — Server-Sent Events and chunked streaming responses.

## Request, Response & JSON Ergonomics

- [ ] **Optional / nullable JSON fields** — allow `null` for optional fields instead of rejecting with `400 invalid_json`.
- [ ] **Custom `from_json` deserialization hook** — mirror `nami::to_json` for custom input parsing.
- [ ] **Optional JSON error details** — surface `Reader.error` and `Reader.error_at` when parsing fails.
- [ ] **Multi-value query & form helpers** — e.g. `query_all("tag")` for `?tag=a&tag=b`.
- [ ] **Multipart metadata parser** — helpers to extract `filename` and `Content-Type` from `c.form_part()` headers.
- [ ] **Range / conditional request helpers** — `If-None-Match`, `If-Modified-Since`, byte ranges.
- [ ] **Graceful shutdown & health-check helpers** — standard `/healthz` / `/readyz` helpers.

## Release & Ecosystem

- [ ] **Tag `v0.1.0` & publish GitHub Release**
- [ ] **Upgrade to Goose `v2026.6` + `goose-http@v0.6.4`** (see [`goose-http` Compatibility Notes](goose-http-notes.md))
- [ ] **Deploy mdBook via GitHub Pages**
- [ ] **More examples** — SQLite/DB CRUD example, file upload example, WebSocket example (via `goose-http`)
