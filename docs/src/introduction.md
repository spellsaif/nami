# Introduction

**Nami** is a minimal HTTP backend framework for the [Goose](https://github.com/aardappel/goose) programming language, built on top of [`goose-http`](https://github.com/kaitk/goose-http).

If you've used **Hono** or **Express.js**, Nami's `app` and `c` (`Context`) API will feel immediately familiar — while compiling to native code with **no garbage collector** and **no heap-allocated closures**.

## Key Features

- **Inline zero-closure routing** — `app.get`, `app.post`, `app.group`, and `app.use` are `inline fn` generics with trailing code blocks that compile straight into each worker loop.
- **Scoped route groups** — `app.group(prefix) { sub => ... }` strips the URL prefix, supports nesting, and isolates middleware headers (`cors`, `bearer`, `timing`, `set_header`, `set_cookie`) from sibling and fallback routes.
- **Compile-time JSON reflection** — `c.json(value)` and `c.req_json<T>()` walk struct fields at compile time using Goose's `fields<T>` and `const for`.
- **Transparent body gathering** — payloads up to `8 KB` run immediately on the request buffer; larger `Content-Length` and chunked bodies are gathered transparently using `goose-http`'s bounded gather pool.
- **`attempt`-based error unwinding** — call `c.fail(status, code)` anywhere in a handler or middleware to unwind cleanly and return JSON errors.
- **Socketless testing** — `nami::serve_one(raw_http)` runs real HTTP requests through your routes in memory with zero sockets.

## Who Nami Is For

Nami is currently an early (`v0.1.0` prep) framework ideal for:
- Small, fast JSON APIs and microservices in Goose.
- Learning how to build backends on top of `goose-http`.
- Prototyping APIs with fast, socketless unit tests and cross-platform CI (Linux, macOS, Windows).

Check out [Roadmap & Not Yet Implemented](roadmap.md) to see what's planned next.
