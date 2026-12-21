namespace nami;

import std;
import os;
import http from "github.com/kaitk/goose-http@v0.5.20";
import .context;
import .json;
import .middleware;
import .testing;

let GATHERING: u16 = 1;
let TIMING: u16 = 2;
let BODY_LIMIT: i64 = 1048576;
let RETRY_AFTER = "1";

struct Exchange {
    mode: u16 = 0,
    limit: i64 = 0,
    run: http::Gather = http::Gather { .. },
    start_ns: i64 = 0,
}

struct App {
    cx: Context&,
}

fn patch_timing(buf: u8[:], mark: i64, start_ns: i64) {
    guard mark >= 0 && buf.len > mark else { return; }
    let head_end = find(buf[mark..], "\r\n\r\n");
    guard head_end >= 0 else { return; }
    let marker = ";dur=            \r\n";
    let rel = find(buf[mark..mark + head_end + 2], marker);
    guard rel >= 0 else { return; }
    let slot = mark + rel + 5;
    let elapsed_ns = max(clock_ns() - start_ns, 0);
    var dur: u8[>..] = [];
    format_flt(dur, elapsed_ns / 1000000.0, 3);
    let n = min(dur.len, 12);
    for i in n { buf[slot + i] = dur[i]; }
}

inline fn dispatch_request<H>(req: const http::Request&, body: const u8[:], more: bool, kind: u8,
                              ex: Exchange&, out: http::Reply) {
    let mark = out.buf.len;
    var scratch: u8[>..] = [];
    scratch.resize(req.target.len + body.len, 0 as u8);
    scratch.clear();
    var common_buf: u8[>..] = [];
    var cx = Context {
        req: req,
        payload: body,
        out: out,
        router: http::router(req),
        scratch: scratch,
        common_buf: common_buf,
        ex: ex,
        more: more,
        kind: kind,
        responded: false,
    };
    var app = App { cx: cx };
    routed(cx) { H(app); };
    if !cx.responded && (ex.mode & GATHERING) == 0 {
        http::otherwise(cx.router, cx.out);
        cx.responded = true;
    }
    if (ex.mode & TIMING) != 0 && cx.responded {
        patch_timing(out.buf, mark, ex.start_ns);
    }
}

inline fn serve<H>(cfg: http::Config) -> http::Error {
    return http::serve(cfg, Exchange { .. }) { ev, ex, out =>
        if ev.kind == http::REQUEST {
            dispatch_request(ev.req, ev.data, !ev.whole, ev.kind, ex, out) { a => H(a); };
        } else if ev.kind == http::BODY {
            if (ex.mode & GATHERING) != 0 {
                if !http::gather_piece(ex.run, ev.data) {
                    http::release_gather(ex.run);
                    ex.mode = ex.mode & ~GATHERING;
                    write_error(out, 413, "body_too_large");
                }
            }
        } else if ev.kind == http::END {
            if (ex.mode & GATHERING) != 0 {
                ex.mode = ex.mode & ~GATHERING;
                defer http::release_gather(ex.run);
                let head = ex.run.head;
                let slice = http::gathered[ex.run.at..ex.run.at + ex.run.len];
                let req, status = http::parse(slice[..head], head, ex.limit, head, head);
                if status == 200 {
                    dispatch_request(req, slice[head..], false, ev.kind, ex, out) { a => H(a); };
                } else {
                    out.keep_alive = false;
                    write_error(out, 500, "internal_error");
                }
            }
        } else if ev.kind == http::CLOSED {
            if (ex.mode & GATHERING) != 0 {
                http::release_gather(ex.run);
                ex.mode = ex.mode & ~GATHERING;
            }
        }
    };
}

inline fn on<F>(app: App&, method: const u8[:], pat: const u8[:]) {
    if http::on(app.cx.router, method, pat) {
        let cx .= app.cx;
        F(cx);
        app.cx.router.bad = true;
    }
}

inline fn get<F>(app: App&, pat: const u8[:]) { app.on("GET", pat) { c => F(c); }; }
inline fn head<F>(app: App&, pat: const u8[:]) { app.on("HEAD", pat) { c => F(c); }; }
inline fn post<F>(app: App&, pat: const u8[:]) { app.on("POST", pat) { c => F(c); }; }
inline fn put<F>(app: App&, pat: const u8[:]) { app.on("PUT", pat) { c => F(c); }; }
inline fn del<F>(app: App&, pat: const u8[:]) { app.on("DELETE", pat) { c => F(c); }; }
inline fn patch<F>(app: App&, pat: const u8[:]) { app.on("PATCH", pat) { c => F(c); }; }
inline fn options<F>(app: App&, pat: const u8[:]) { app.on("OPTIONS", pat) { c => F(c); }; }

inline fn any<F>(app: App&, pat: const u8[:]) {
    if !app.cx.router.bad && http::matches(app.cx.router, pat) {
        let cx .= app.cx;
        F(cx);
        app.cx.router.bad = true;
    }
}

inline fn not_found<F>(app: App&) {
    guard !app.cx.responded && !app.cx.router.bad else { return; }
    let ex = app.cx.ex;
    if ex && (ex.mode & GATHERING) != 0 { return; }
    let cx .= app.cx;
    F(cx);
}

fn strip_prefix(path: const u8[:], prefix: const u8[:]) -> const u8[:], bool {
    var p = prefix;
    while p.len > 0 && p[p.len - 1] == '/' { p = p[..p.len - 1]; }
    if p.len == 0 { return path, true; }
    guard path.len >= p.len && path[..p.len] == p else { return "", false; }
    if path.len == p.len { return "/", true; }
    guard path[p.len] == '/' else { return "", false; }
    return path[p.len..], true;
}

inline fn group<F>(app: App&, prefix: const u8[:]) {
    guard !app.cx.router.bad && !app.cx.responded else { return; }
    let sub_path, matched = strip_prefix(app.cx.router.path, prefix);
    guard matched else { return; }
    let saved_common = app.cx.out.common;
    let saved_common_start = app.cx.common_start;
    let saved_path = app.cx.router.path;
    let ex = app.cx.ex;
    let saved_timing: u16 = if ex { ex.mode & TIMING } else { 0 };
    app.cx.router.path = sub_path;
    F(app);
    if !app.cx.responded && ex && (ex.mode & GATHERING) == 0 {
        ex.mode = (ex.mode & ~TIMING) | saved_timing;
    }
    app.cx.out.common = saved_common;
    app.cx.common_start = saved_common_start;
    app.cx.router.path = saved_path;
}
