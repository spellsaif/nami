namespace nami;

import std;
import os;
import http from "github.com/kaitk/goose-http@v0.5.20";
import .nami;
import .context;

struct Cors {
    origins: const u8[:],
    methods: const u8[:] = "GET, POST, PUT, DELETE, PATCH, OPTIONS",
    headers: const u8[:] = "Content-Type, Authorization",
    credentials: bool = false,
    max_age: i64 = 0,
}

struct Timing {
    metric: const u8[:] = "app",
}

struct Bearer {
    token: const u8[:] = "",
    realm: const u8[:] = "api",
}

fn cors(origins: const u8[:] = "*",
        methods: const u8[:] = "GET, POST, PUT, DELETE, PATCH, OPTIONS",
        headers: const u8[:] = "Content-Type, Authorization",
        credentials: bool = false,
        max_age: i64 = 0) -> Cors {
    Cors {
        origins: origins,
        methods: methods,
        headers: headers,
        credentials: credentials,
        max_age: max_age,
    }
}

fn timing(metric: const u8[:] = "app") -> Timing {
    Timing { metric: metric }
}

fn bearer(token: const u8[:] = "", realm: const u8[:] = "api") -> Bearer {
    Bearer { token: token, realm: realm }
}

fn origin_allowed(list: const u8[:], origin: const u8[:]) -> bool {
    var matched = false;
    each_split(list, ',') { item =>
        let t = trim(item);
        if t.len > 0 && (t == "*" || t == origin) { matched = true; }
    };
    return matched;
}

fn cors_origin<C>(cx: C&, cfg: Cors, origin: const u8[:], has_origin: bool) -> const u8[:] {
    if cfg.origins == "*" {
        if cfg.credentials {
            if !has_origin { return ""; }
            guard http::is_field("Access-Control-Allow-Origin", origin) else {
                cx.fail(403, "origin_forbidden");
            }
            return origin;
        }
        return "*";
    }
    guard has_origin else { return ""; }
    guard origin_allowed(cfg.origins, origin) && http::is_field("Access-Control-Allow-Origin", origin) else {
        cx.fail(403, "origin_forbidden");
    }
    return origin;
}

fn use<A>(app: A&, cfg: Cors) {
    let cx .= app.cx;
    guard !cx.responded else { return; }

    let origin, has_origin = cx.header("origin");
    let allow_origin = cors_origin(cx, cfg, origin, has_origin);

    if allow_origin.len > 0 {
        let _ = cx.set_header("Access-Control-Allow-Origin", allow_origin);
    }
    if cfg.origins != "*" || (cfg.credentials && has_origin) {
        let _ = cx.set_header("Vary", "Origin");
    }
    if cfg.credentials && allow_origin.len > 0 && allow_origin != "*" {
        let _ = cx.set_header("Access-Control-Allow-Credentials", "true");
    }

    let _, has_acrm = cx.header("access-control-request-method");
    if cx.method() == "OPTIONS" && has_origin && has_acrm {
        cx.responded = true;
        cx.router.bad = true;
        http::start(cx.out, 204);
        if cfg.methods.len > 0 { http::field(cx.out, "Access-Control-Allow-Methods", cfg.methods); }
        if cfg.headers.len > 0 { http::field(cx.out, "Access-Control-Allow-Headers", cfg.headers); }
        if cfg.max_age > 0 {
            var age: u8[..24] = [];
            format(age, cfg.max_age);
            http::field(cx.out, "Access-Control-Max-Age", age);
        }
        http::finish(cx.out, http::NO_TYPE, "");
    }
}

// Reserves a 12-byte Server-Timing duration slot in c.out.common so post-handler
// fill in serve/serve_one patches the elapsed time without moving the body.
fn use<A>(app: A&, cfg: Timing) {
    let cx .= app.cx;
    guard !cx.responded else { return; }
    let ex = cx.ex;
    if ex && (ex.mode & TIMING) == 0 {
        ex.mode = ex.mode | TIMING;
        ex.start_ns = clock_ns();
    }
    let metric = if cfg.metric.len > 0 && http::is_field("Server-Timing", cfg.metric) { cfg.metric } else { "app" };
    var hdr: u8[>..] = [];
    hdr.append("Server-Timing: ");
    hdr.append(metric);
    hdr.append(";dur=            \r\n");
    append_common(cx, hdr);
}

fn use<A>(app: A&, cfg: Bearer) {
    let cx .= app.cx;
    guard !cx.responded else { return; }
    let token, ok = cx.bearer();
    if ok && token.len > 0 && (cfg.token.len == 0 || token == cfg.token) {
        return;
    }
    var challenge: u8[>..] = [];
    if cfg.realm.len > 0 && http::is_field("WWW-Authenticate", cfg.realm) {
        challenge.append("Bearer realm=\"");
        for ch in cfg.realm {
            if ch == '"' || ch == '\\' { challenge.push('\\'); }
            challenge.push(ch);
        }
        challenge.push('"');
    } else {
        challenge.append("Bearer");
    }
    cx.fail(401, "unauthorized", "", challenge);
}

inline fn use<F>(app: App&) {
    if !app.cx.responded {
        let cx .= app.cx;
        F(cx);
    }
}
