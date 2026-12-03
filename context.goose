namespace nami;

import std;
import http from "github.com/kaitk/goose-http@v0.5.20";
import .nami;
import .json;

struct Failure {
    status: i32,
    code: u8[],
    detail: u8[] = "",
    challenge: u8[] = "",
    retry: bool = false,
}

struct Context {
    req: const http::Request&,
    payload: const u8[:],
    out: http::Reply,
    router: http::Router,
    scratch: u8[>..]& ,
    common_buf: u8[>..]& ,
    ex: Exchange? = null,
    more: bool = false,
    kind: u8 = 0,
    responded: bool = false,
}

inline fn attempt<F>() -> Failure[] {
    F();
    return [];
}

fn write_error(out: http::Reply, status: i32, code: const u8[:], detail: const u8[:] = "",
               challenge: const u8[:] = "", retry: bool = false) {
    if status == 413 || retry { out.keep_alive = false; }
    http::start(out, status);
    if challenge.len > 0 { http::field(out, "WWW-Authenticate", challenge); }
    if retry { http::field(out, "Retry-After", RETRY_AFTER); }
    var body: u8[>..] = [];
    body.append("{\"error\":");
    http::json_string(body, code);
    if detail.len > 0 {
        body.append(",\"detail\":");
        http::json_string(body, detail);
    }
    body.push('}');
    http::finish(out, http::JSON, body);
}

fn write_failure(cx: Context&, f: const Failure&) {
    guard !cx.responded else { return; }
    cx.responded = true;
    cx.router.bad = true;
    write_error(cx.out, f.status, f.code, f.detail, f.challenge, f.retry);
}

inline fn routed<F>(cx: Context&) {
    let errs = attempt() { F(); };
    for f in errs {
        if f.status == 0 { return; }
        write_failure(cx, f);
        return;
    }
}

inline fn method(c: const Context&) -> const u8[:] { c.req.method }

inline fn path(c: const Context&) -> const u8[:] { http::path_of(c.req.target) }

inline fn param(c: const Context&, name: const u8[:]) -> const u8[:] { http::param(c.router, name) }

fn param_int<C>(c: C&, name: const u8[:]) -> i64 {
    let raw = http::param(c.router, name);
    let n, ok = parse_int(raw);
    guard ok else { c.fail(400, "invalid_param"); }
    return n;
}

fn query(c: Context&, name: const u8[:]) -> const u8[:], bool {
    let raw, found = http::query_of(c.req.target, name);
    guard found && http::escapes_ok(raw) else { return "", false; }
    let mark = c.scratch.len;
    let _ = http::decode(raw, c.scratch, true);
    return c.scratch[mark..], true;
}

inline fn query_int(c: const Context&, name: const u8[:]) -> i64, bool {
    return http::query_int(c.req.target, name);
}

inline fn header(c: const Context&, name: const u8[:]) -> const u8[:], bool {
    return http::field_of(c.req, name);
}

inline fn cookie(c: const Context&, name: const u8[:]) -> const u8[:], bool {
    return http::cookie_of(c.req, name);
}

inline fn bearer(c: const Context&) -> const u8[:], bool {
    return http::bearer(c.req);
}

fn body<C>(c: C&, limit: i64 = BODY_LIMIT) -> const u8[:] {
    if !c.more {
        if c.payload.len > limit {
            return [Failure { status: 413, code: str("body_too_large") }] from attempt;
        }
        return c.payload;
    }
    if !c.req.chunked && c.req.body > limit {
        return [Failure { status: 413, code: str("body_too_large") }] from attempt;
    }
    let ex = c.ex;
    guard ex else {
        return [Failure { status: 500, code: str("no_exchange") }] from attempt;
    }
    guard http::gather_head(ex.run, c.req, limit) else {
        return [Failure { status: 503, code: str("server_busy"), retry: true }] from attempt;
    }
    ex.mode = ex.mode | GATHERING;
    ex.limit = limit;
    return [Failure { status: 0, code: str("") }] from attempt;
}

// Parses the request body as JSON into an existing struct `out` (safe even when `T` contains `[>..]` fields across `attempt` unwinds).
fn req_json<T, C>(c: C&, out: T&, limit: i64 = BODY_LIMIT) {
    let raw = c.body(limit);
    var r = reader(raw);
    parse_struct(raw, r, c.scratch, out);
    guard r.finish() else { c.fail(400, "invalid_json"); }
}

// Parses the request body as JSON into a default-initialized struct `T` and fails the route with 400 on invalid JSON.
fn req_json<T, C>(c: C&, limit: i64 = BODY_LIMIT) -> T {
    var out = T { .. };
    req_json(c, out, limit);
    return out;
}

inline fn text(c: Context&, body: const u8[:], status: i32 = 200) {
    guard !c.responded else { return; }
    c.responded = true;
    c.router.bad = true;
    http::respond(c.out, status, "text/plain", body);
}

inline fn html(c: Context&, body: const u8[:], status: i32 = 200) {
    guard !c.responded else { return; }
    c.responded = true;
    c.router.bad = true;
    http::respond(c.out, status, "text/html; charset=utf-8", body);
}

inline fn json<T>(c: Context&, value: T, status: i32 = 200) {
    guard !c.responded else { return; }
    c.responded = true;
    c.router.bad = true;
    var b: u8[>..] = [];
    value.to_json(b);
    http::start(c.out, status);
    http::finish(c.out, http::JSON, b);
}

inline fn bytes(c: Context&, content_type: const u8[:], body: const u8[:], status: i32 = 200) {
    guard !c.responded else { return; }
    c.responded = true;
    c.router.bad = true;
    http::respond(c.out, status, content_type, body);
}

inline fn status(c: Context&, code: i32) {
    guard !c.responded else { return; }
    c.responded = true;
    c.router.bad = true;
    http::start(c.out, code);
    http::finish(c.out, http::NO_TYPE, "");
}

inline fn redirect<C>(c: C&, location: const u8[:], status: i32 = 302) {
    guard !c.responded else { return; }
    guard http::is_field("Location", location) else { c.fail(500, "invalid_redirect"); }
    c.responded = true;
    c.router.bad = true;
    http::start(c.out, status);
    http::field(c.out, "Location", location);
    http::finish(c.out, http::NO_TYPE, "");
}

fn set_header(c: Context&, name: const u8[:], value: const u8[:]) -> bool {
    var tmp: u8[>..] = [];
    var dummy_keep = false;
    var dummy_stream = http::Stream { .. };
    let sink = http::Reply {
        buf: tmp,
        common: "",
        keep_alive: dummy_keep,
        minor: 1,
        head: false,
        stream: dummy_stream,
    };
    guard http::field(sink, name, value) else { return false; }
    if tmp.len == 0 { return false; }
    if c.common_buf.len == 0 && c.out.common.len > 0 {
        c.common_buf.append(c.out.common);
    }
    c.common_buf.append(tmp);
    c.out.common = c.common_buf;
    return true;
}

fn fail<C>(c: C&, status: i32, code: const u8[:], detail: const u8[:] = "",
           challenge: const u8[:] = "", retry: bool = false) {
    return [Failure {
        status: status,
        code: str(code),
        detail: str(detail),
        challenge: str(challenge),
        retry: retry,
    }] from attempt;
}
