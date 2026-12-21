# `goose-http` Compatibility Notes

## Current Pin

- **Nami:** `v0.1.0` prep
- **`goose-http`:** `v0.5.20`
- **Goose compiler:** `v2026.4`

## Latest Upstream: `goose-http@v0.6.4` (2026-12-12)

As of December 2026, the latest release of [`kaitk/goose-http`](https://github.com/kaitk/goose-http/releases) is **`v0.6.4`**, which is built and tested with **Goose `v2026.6`** (and requires Goose `v2026.5` or later).

### Are There Breaking API Changes?

**No.** `v0.5.21` through `v0.6.4` have no breaking API changes to the functions Nami uses.

### What You Gain by Upgrading

- **Faster router (`v0.6.3`):** compares literal route segments byte-by-byte and stops at the first mismatch (+30% req/s on unary gRPC profiles).
- **HTTP/1.1 header caching (`v0.6.1`):** reuses parsed state for repeated field blocks up to 256 bytes (-28% instructions on keep-alive).
- **`http::serve_cached` inotify watch on Linux (`v0.6.3`/`v0.6.4`):** reads watch once per loop pass instead of statting per request.
- **h2c & trailers (`v0.6.1`/`v0.6.4`):** plaintext HTTP/1.1 ports can serve h2c with prior knowledge, and repeated h2 trailers replay cached HPACK blocks.
- **Important security & correctness fixes (`v0.5.21`–`v0.6.1`):**
  - Fixed an h2 stream double-free bug in the spill pool.
  - WebSocket message framing now promises only bytes held (prevents easy 503 gather-budget exhaustion).
  - HTTP/3 connection IDs and WebSocket client masks use OS random bytes instead of `std`'s `rng`.
  - Stricter `Content-Length` (digits only) and `Host`/`:authority` validation on h2/h3.
  - `http::deadline(ms)` saturates instead of overflowing negative.

## Upgrade Checklist (When Ready)

1. Upgrade Goose compiler from `v2026.4` to `v2026.6` in `.github/workflows/ci.yml` and `README.md`.
2. Update `github.com/kaitk/goose-http@v0.5.20` → `v0.6.4` in:
   - `nami.goose`, `context.goose`, `middleware.goose`, `json.goose`, `testing.goose`
   - `examples/*.goose`, `test/*.goose`, and docs
3. Run `./test/run.sh` locally and verify Linux, macOS, and Windows CI.
