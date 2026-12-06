import std;
import http from "github.com/kaitk/goose-http@v0.5.20";
import nami from "..";

fn split_response(res: const u8[:]) -> const u8[:], const u8[:] {
    let sep = find(res, "\r\n\r\n");
    assert(sep >= 0);
    return res[..sep + 2], res[sep + 4..];
}

fn assert_status(res: const u8[:], line: const u8[:]) {
    assert(starts_with(res, line));
}

fn assert_has_header(res: const u8[:], header_line: const u8[:]) {
    let head, _ = split_response(res);
    assert(find(head, header_line) >= 0);
}

fn assert_no_header(res: const u8[:], text: const u8[:]) {
    let head, _ = split_response(res);
    assert(find(head, text) < 0);
}

fn make_bytes(len: i64) -> u8[>..] {
    var out: u8[>..] = [];
    for i in len { out.push(('a' + (i % 26)) as u8); }
    return out;
}

inline fn body_routes(app: nami::App&) {
    app.post("/echo-small") { c =>
        c.text(c.body(8192));
    };

    app.post("/echo-large") { c =>
        c.text(c.body(65536));
    };

    app.post("/limit-10") { c =>
        c.text(c.body(10));
    };

    app.post("/limit-9000") { c =>
        c.text(c.body(9000));
    };
}

inline fn cors_routes(app: nami::App&) {
    app.use(nami::cors(
        "https://app.example, https://admin.example",
        "GET, POST, PUT, DELETE, PATCH, OPTIONS",
        "Content-Type, Authorization",
        true,
        600,
    ));
    app.get("/data") { c => c.text("cors-ok"); };
}

inline fn cors_wild_routes(app: nami::App&) {
    app.use(nami::cors("*"));
    app.get("/data") { c => c.text("wild-ok"); };
}

inline fn cors_wild_creds_routes(app: nami::App&) {
    app.use(nami::cors("*", "GET, POST, OPTIONS", "Content-Type", true, 60));
    app.get("/data") { c => c.text("wild-creds-ok"); };
    app.on("OPTIONS", "/plain-opt") { c => c.text("plain-options"); };
}

inline fn timing_routes(app: nami::App&) {
    app.use(nami::timing("req"));
    app.post("/gathered-body") { c =>
        let raw = c.body();
        var out: u8[>..] = [];
        format(out, raw.len);
        c.text(out);
    };
}

inline fn bearer_routes(app: nami::App&) {
    app.use(nami::bearer("top-secret", "admin"));
    app.get("/secret") { c => c.text("bearer-ok"); };
}

inline fn bearer_any_routes(app: nami::App&) {
    app.use(nami::bearer());
    app.get("/secret") { c => c.text("any-ok"); };
}

fn post_cl(path: const u8[:], body: const u8[:]) -> u8[>..] {
    var req: u8[>..] = [];
    format(req, "POST ", path, " HTTP/1.1\r\nContent-Length: ", body.len, "\r\n\r\n", body);
    return nami::serve_one(req) { app => body_routes(app); };
}

fn post_chunked(path: const u8[:], body: const u8[:], chunk_size: i64) -> u8[>..] {
    var req: u8[>..] = [];
    format(req, "POST ", path, " HTTP/1.1\r\nTransfer-Encoding: chunked\r\n\r\n");
    var off: i64 = 0;
    while off < body.len {
        let end = min(off + chunk_size, body.len);
        let n = end - off;
        format_uint(req, n as u64, 16, 0, ' ');
        req.append("\r\n");
        req.append(body[off..end]);
        req.append("\r\n");
        off = end;
    }
    req.append("0\r\n\r\n");
    return nami::serve_one(req) { app => body_routes(app); };
}

fn test_bodies() {
    let small = make_bytes(4096);
    let small_res = post_cl("/echo-small", small);
    assert_status(small_res, "HTTP/1.1 200 OK\r\n");
    let _, small_body = split_response(small_res);
    assert(small_body == small);

    let big = make_bytes(12000);
    let big_cl_res = post_cl("/echo-large", big);
    assert_status(big_cl_res, "HTTP/1.1 200 OK\r\n");
    let _, big_cl_body = split_response(big_cl_res);
    assert(big_cl_body == big);

    let big_chunk_res = post_chunked("/echo-large", big, 2000);
    assert_status(big_chunk_res, "HTTP/1.1 200 OK\r\n");
    let _, big_chunk_body = split_response(big_chunk_res);
    assert(big_chunk_body == big);

    let over_small = post_cl("/limit-10", "0123456789abcdef");
    assert_status(over_small, "HTTP/1.1 413 Content Too Large\r\n");
    let _, over_small_body = split_response(over_small);
    assert(over_small_body == "{\"error\":\"body_too_large\"}");

    let over_cl = post_cl("/limit-9000", big);
    assert_status(over_cl, "HTTP/1.1 413 Content Too Large\r\n");
    let _, over_cl_body = split_response(over_cl);
    assert(over_cl_body == "{\"error\":\"body_too_large\"}");

    let over_chunk = post_chunked("/limit-9000", big, 2000);
    assert_status(over_chunk, "HTTP/1.1 413 Content Too Large\r\n");
    let _, over_chunk_body = split_response(over_chunk);
    assert(over_chunk_body == "{\"error\":\"body_too_large\"}");

    http::gather_budget(1024);
    let busy_res = post_cl("/echo-large", big);
    http::gather_budget(http::GATHER_BUDGET);
    assert_status(busy_res, "HTTP/1.1 503 Service Unavailable\r\n");
    assert_has_header(busy_res, "Retry-After: 1\r\n");
    assert_has_header(busy_res, "Connection: close\r\n");
    let _, busy_body = split_response(busy_res);
    assert(busy_body == "{\"error\":\"server_busy\"}");
    assert(http::gather_promised == 0);
}

fn test_cors() {
    let forbidden = nami::serve_one("GET /data HTTP/1.1\r\nOrigin: https://evil.example\r\n\r\n") {
        app => cors_routes(app);
    };
    assert_status(forbidden, "HTTP/1.1 403 Forbidden\r\n");
    let _, forbid_body = split_response(forbidden);
    assert(forbid_body == "{\"error\":\"origin_forbidden\"}");

    let preflight = nami::serve_one("OPTIONS /data HTTP/1.1\r\nOrigin: https://admin.example\r\nAccess-Control-Request-Method: GET\r\n\r\n") {
        app => cors_routes(app);
    };
    assert_status(preflight, "HTTP/1.1 204 No Content\r\n");
    assert_has_header(preflight, "Access-Control-Allow-Origin: https://admin.example\r\n");
    assert_has_header(preflight, "Vary: Origin\r\n");
    assert_has_header(preflight, "Access-Control-Allow-Credentials: true\r\n");
    assert_has_header(preflight, "Access-Control-Allow-Methods: ");
    assert_has_header(preflight, "Access-Control-Allow-Headers: ");
    assert_has_header(preflight, "Access-Control-Max-Age: 600\r\n");

    let allowed = nami::serve_one("GET /data HTTP/1.1\r\nOrigin: https://app.example\r\n\r\n") {
        app => cors_routes(app);
    };
    assert_status(allowed, "HTTP/1.1 200 OK\r\n");
    assert_has_header(allowed, "Access-Control-Allow-Origin: https://app.example\r\n");
    assert_has_header(allowed, "Vary: Origin\r\n");

    let wild_opt = nami::serve_one("OPTIONS /data HTTP/1.1\r\nOrigin: https://any.example\r\nAccess-Control-Request-Method: GET\r\n\r\n") {
        app => cors_wild_routes(app);
    };
    assert_status(wild_opt, "HTTP/1.1 204 No Content\r\n");
    assert_has_header(wild_opt, "Access-Control-Allow-Origin: *\r\n");
    assert_no_header(wild_opt, "Vary:");

    let wild_creds = nami::serve_one("GET /data HTTP/1.1\r\nOrigin: https://app.example\r\n\r\n") {
        app => cors_wild_creds_routes(app);
    };
    assert_status(wild_creds, "HTTP/1.1 200 OK\r\n");
    assert_has_header(wild_creds, "Access-Control-Allow-Origin: https://app.example\r\n");
    assert_has_header(wild_creds, "Vary: Origin\r\n");
    assert_has_header(wild_creds, "Access-Control-Allow-Credentials: true\r\n");
    let _, wild_creds_body = split_response(wild_creds);
    assert(wild_creds_body == "wild-creds-ok");

    let plain_opt = nami::serve_one("OPTIONS /plain-opt HTTP/1.1\r\n\r\n") {
        app => cors_wild_creds_routes(app);
    };
    assert_status(plain_opt, "HTTP/1.1 200 OK\r\n");
    let _, plain_opt_body = split_response(plain_opt);
    assert(plain_opt_body == "plain-options");

    let preflight_opt = nami::serve_one("OPTIONS /plain-opt HTTP/1.1\r\nOrigin: https://app.example\r\nAccess-Control-Request-Method: POST\r\n\r\n") {
        app => cors_wild_creds_routes(app);
    };
    assert_status(preflight_opt, "HTTP/1.1 204 No Content\r\n");
    assert_has_header(preflight_opt, "Access-Control-Allow-Methods: ");
    assert_has_header(preflight_opt, "Access-Control-Max-Age: 60\r\n");
    let _, preflight_opt_body = split_response(preflight_opt);
    assert(preflight_opt_body.len == 0);

    let list_no_origin = nami::serve_one("GET /data HTTP/1.1\r\n\r\n") {
        app => cors_routes(app);
    };
    assert_status(list_no_origin, "HTTP/1.1 200 OK\r\n");
    assert_no_header(list_no_origin, "Access-Control-Allow-Origin:");
    assert_has_header(list_no_origin, "Vary: Origin\r\n");

    let wild_creds_no_origin = nami::serve_one("GET /data HTTP/1.1\r\n\r\n") {
        app => cors_wild_creds_routes(app);
    };
    assert_status(wild_creds_no_origin, "HTTP/1.1 200 OK\r\n");
    assert_no_header(wild_creds_no_origin, "Access-Control-Allow-Origin:");
    assert_no_header(wild_creds_no_origin, "Access-Control-Allow-Credentials:");
}

fn test_bearer() {
    let missing = nami::serve_one("GET /secret HTTP/1.1\r\n\r\n") {
        app => bearer_routes(app);
    };
    assert_status(missing, "HTTP/1.1 401 Unauthorized\r\n");
    assert_has_header(missing, "WWW-Authenticate: Bearer realm=\"admin\"\r\n");
    let _, missing_body = split_response(missing);
    assert(missing_body == "{\"error\":\"unauthorized\"}");

    let wrong = nami::serve_one("GET /secret HTTP/1.1\r\nAuthorization: Bearer nope\r\n\r\n") {
        app => bearer_routes(app);
    };
    assert_status(wrong, "HTTP/1.1 401 Unauthorized\r\n");
    assert_has_header(wrong, "WWW-Authenticate: Bearer realm=\"admin\"\r\n");

    let wrong_scheme = nami::serve_one("GET /secret HTTP/1.1\r\nAuthorization: Basic dXNlcjpwYXNz\r\n\r\n") {
        app => bearer_routes(app);
    };
    assert_status(wrong_scheme, "HTTP/1.1 401 Unauthorized\r\n");

    let ok = nami::serve_one("GET /secret HTTP/1.1\r\nAuthorization: Bearer top-secret\r\n\r\n") {
        app => bearer_routes(app);
    };
    assert_status(ok, "HTTP/1.1 200 OK\r\n");
    let _, ok_body = split_response(ok);
    assert(ok_body == "bearer-ok");

    let any_ok = nami::serve_one("GET /secret HTTP/1.1\r\nAuthorization: Bearer abc.def_123\r\n\r\n") {
        app => bearer_any_routes(app);
    };
    assert_status(any_ok, "HTTP/1.1 200 OK\r\n");
    let _, any_body = split_response(any_ok);
    assert(any_body == "any-ok");
}

fn test_timing() {
    var big_body: u8[>..] = [];
    for i in 9000 { big_body.push('a'); }
    var req: u8[>..] = [];
    format(req, "POST /gathered-body HTTP/1.1\r\nContent-Length: ", big_body.len, "\r\n\r\n", big_body);
    let res = nami::serve_one(req) { app => timing_routes(app); };
    assert_status(res, "HTTP/1.1 200 OK\r\n");
    let head, body = split_response(res);
    assert(body == "9000");
    assert(find(head, "Server-Timing: req;dur=") >= 0);
    assert(find(head, ";dur=            \r\n") < 0);
}

fn main() {
    test_bodies();
    test_cors();
    test_bearer();
    test_timing();
    print("body_test: ok");
}
