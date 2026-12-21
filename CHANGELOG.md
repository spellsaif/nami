# Changelog

All notable changes to Nami are documented in this file.

## Unreleased (`v0.1.0` prep)

### Added
- `c.clear_cookie(name, path = "/", http_only = true, secure = false, same_site = "Lax")` helper in `context.goose`.
- Cross-platform GitHub Actions CI (`.github/workflows/ci.yml`) running `./test/run.sh` on Linux, macOS, and Windows with Goose `v2026.4`.
- Comprehensive edge-case and audit regression suite (`test/edge_test.goose`).
- mdBook documentation site under `docs/` (getting started, backend tutorial, routing, middleware, context, JSON, error handling & body gathering, testing, API reference, `goose-http` notes, and roadmap).
- MIT `LICENSE` and this `CHANGELOG.md`.

### Fixed
- Group middleware headers no longer leak across overlapping route groups, subsequent routes, or `not_found()` via `common_buf`.
- Nested `app.group(...)` calls now compile without triggering Goose `§9.2` lifetime errors.
- `nami::timing()` can now be used inside `app.group(...)` (made `use<A>(app: A&, cfg: Timing)` generic).
- `nami::bearer` now escapes `\` and `"` inside the `WWW-Authenticate: Bearer realm="..."` header.
- Route group exit now restores the `TIMING` bit on `ex.mode` when no route matched inside the group.

### Changed
- Updated `examples/json_serialize.goose` to showcase `nami::serve_one`, `c.json`, nested structs, arrays, and custom `nami::to_json`.
- Updated `test/run.sh` to detect `.exe` and `python3`/`python` for Windows CI compatibility.
