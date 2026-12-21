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

fn assert_no_header(res: const u8[:], header_name: const u8[:]) {
    let head, _ = split_response(res);
    assert(find(head, header_name) < 0);
}

struct NumBox {
    i: i64 = 0,
    u: u64 = 0,
    f: f64 = 0.0,
}

struct StrBox {
    s: const u8[:] = "",
}

struct BoolBox {
    b: bool = false,
}

struct EscBox {
    a: const u8[:] = "",
    b: const u8[:] = "",
}

struct NestedInner {
    val: i32 = 0,
    tag: const u8[:] = "",
}

struct NestedOuter {
    name: const u8[:] = "",
    inner: NestedInner = NestedInner { .. },
}

struct DynOuter {
    items: NestedInner[>..] = [],
}

struct GrowStrBox {
    s: u8[>..] = [],
}

inline fn json_routes(app: nami::App&) {
    app.post("/num") { c => c.json(c.req_json<NumBox>()); };
    app.post("/str") { c => c.json(c.req_json<StrBox>()); };
    app.post("/bool") { c => c.json(c.req_json<BoolBox>()); };
    app.post("/esc") { c => c.json(c.req_json<EscBox>()); };
    app.post("/nested") { c => c.json(c.req_json<NestedOuter>()); };
    app.post("/dyn-nested") { c =>
        var v = DynOuter { .. };
        c.req_json(v);
        c.json(copy(v));
    };
    app.post("/grow-str") { c =>
        var v = GrowStrBox { .. };
        c.req_json(v);
        c.json(copy(v));
    };
    app.post("/str-arr") { c =>
        var arr: const u8[:][>..] = [];
        c.req_json(arr);
        c.json(copy(arr));
    };
}

inline fn routing_and_ctx_routes(app: nami::App&) {
    app.get("/param/:n") { c =>
        let n = c.param_int("n");
        var out: u8[>..] = [];
        format(out, n);
        c.text(out);
    };
    app.get("/q-multi") { c =>
        let a, ha = c.query("a");
        let b, hb = c.query("b");
        var out: u8[>..] = [];
        format(out, if ha { a } else { "-" }, "|", if hb { b } else { "-" });
        c.text(out);
    };
    app.get("/q-int") { c =>
        let n, ok = c.query_int("n");
        var out: u8[>..] = [];
        if ok { format(out, n); } else { out.append("ERR"); }
        c.text(out);
    };
    app.get("/cookie-prefix") { c =>
        let v, ok = c.cookie("sid");
        c.text(if ok { v } else { "missing" });
    };
    app.post("/form-test") { c =>
        let v, ok = c.form("k");
        var out: u8[>..] = [];
        if ok { format(out, "ok:", v); } else { out.append("missing"); }
        c.text(out);
    };
    app.get("/head-test") { c => c.text("hello world"); };
    app.get("/hdr-after-resp") { c =>
        c.text("done");
        let _ = c.set_header("X-Late", "1");
    };
    app.get("/fail-after-resp") { c =>
        c.text("first");
        c.fail(500, "late_fail");
    };
    app.get("/trailing-space-hdr") { c =>
        let ok = c.set_header("X-Fake", "foo;dur=            ");
        c.text(if ok { "accepted" } else { "rejected" });
    };
    app.get("/redir-307") { c => c.redirect("/new", 307); };
    app.post("/echo") { c => c.text(c.body(65536)); };

    app.group("/slash/") { sub =>
        sub.get("/hi") { c => c.text("slash-hi"); };
    };
    app.group("/") { sub =>
        sub.get("/root-grp") { c => c.text("root-grp-ok"); };
    };
    app.group("/a") { sub =>
        sub.use() { c => let _ = c.set_header("X-From-A", "secret-a"); };
        sub.get("/hit") { c => c.text("a-hit"); };
    };
    app.group("/b") { sub =>
        sub.use() { c => let _ = c.set_header("X-From-B", "b"); };
        sub.get("/hit") { c => c.text("b-hit"); };
    };
}

inline fn body_twice_timing_routes(app: nami::App&) {
    app.use(nami::timing("t"));
    app.post("/twice") { c =>
        let a = c.body(65536);
        let b = c.body(65536);
        var out: u8[>..] = [];
        format(out, a.len, ":", b.len, ":", a == b);
        c.text(out);
    };
}

inline fn cors_star_list_routes(app: nami::App&) {
    app.use(nami::cors("https://a.test, *"));
    app.get("/d") { c => c.text("ok"); };
}

inline fn cors_empty_routes(app: nami::App&) {
    app.use(nami::cors(""));
    app.get("/d") { c => c.text("ok"); };
}

inline fn bearer_routes(app: nami::App&) {
    app.use(nami::bearer("secret"));
    app.get("/auth") { c => c.text("authed"); };
}

inline fn bearer_quoted_realm_routes(app: nami::App&) {
    app.use(nami::bearer("tok", "my\"real\\m"));
    app.get("/r") { c => c.text("ok"); };
}

inline fn overlapping_group_routes(app: nami::App&) {
    app.use() { c => let _ = c.set_header("X-Global", "g"); };
    app.group("/api") { sub =>
        sub.use() { c => let _ = c.set_header("X-From-Group1", "leaked"); };
        sub.get("/one") { c => c.text("one"); };
    };
    app.group("/api") { sub =>
        sub.use() { c => let _ = c.set_header("X-From-Group2", "ok"); };
        sub.get("/two") { c => c.text("two"); };
    };
    app.not_found() { c =>
        let _ = c.set_header("X-NF", "1");
        c.text("nf", 404);
    };
}

inline fn no_global_overlap_routes(app: nami::App&) {
    app.group("/api") { sub =>
        sub.use() { c => let _ = c.set_header("X-Secret-Group", "should-not-leak"); };
        sub.get("/one") { c => c.text("one"); };
    };
    app.get("/api/two") { c =>
        let _ = c.set_header("X-Public-Two", "2");
        c.text("two");
    };
}

inline fn no_global_cors_overlap_routes(app: nami::App&) {
    app.group("/api") { sub =>
        sub.use(nami::cors("https://a.example"));
        sub.get("/one") { c => c.text("one"); };
    };
    app.not_found() { c =>
        let _ = c.set_header("X-NF", "1");
        c.text("nf", 404);
    };
}

inline fn nested_group_and_timing_routes(app: nami::App&) {
    app.group("/api") { api =>
        api.use() { c => let _ = c.set_header("X-Api", "1"); };
        api.use(nami::timing("api"));
        api.group("/v2") { v2 =>
            v2.use() { c => let _ = c.set_header("X-V2", "2"); };
            v2.get("/ping") { c => c.text("v2-pong"); };
        };
        api.get("/health") { c => c.text("api-ok"); };
    };
}

inline fn clear_cookie_routes(app: nami::App&) {
    app.get("/logout") { c =>
        let ok = c.clear_cookie("sid", "/app", true, true, "Strict");
        assert(ok);
        c.text("logged-out");
    };
}

inline fn timing_restore_routes(app: nami::App&) {
    app.group("/t") { sub =>
        sub.use(nami::timing("grp"));
        sub.get("/only") { c => c.text("t"); };
    };
    app.get("/t/other") { c => c.text("other"); };
}

fn post_json(path: const u8[:], body: const u8[:]) -> u8[>..] {
    var req: u8[>..] = [];
    format(req, "POST ", path, " HTTP/1.1\r\nContent-Type: application/json\r\nContent-Length: ",
           body.len, "\r\n\r\n", body);
    return nami::serve_one(req) { app => json_routes(app); };
}

fn send_ctx(raw: const u8[:]) -> u8[>..] {
    return nami::serve_one(raw) { app => routing_and_ctx_routes(app); };
}

fn test_json_edges() {
    // Signed/unsigned 64-bit boundaries
    let i64_min = post_json("/num", "{\"i\":-9223372036854775808}");
    assert_status(i64_min, "HTTP/1.1 200 OK\r\n");
    let _, i64_min_b = split_response(i64_min);
    assert(find(i64_min_b, "\"i\":-9223372036854775808") >= 0);

    let i64_max = post_json("/num", "{\"i\":9223372036854775807}");
    assert_status(i64_max, "HTTP/1.1 200 OK\r\n");
    let _, i64_max_b = split_response(i64_max);
    assert(find(i64_max_b, "\"i\":9223372036854775807") >= 0);

    assert_status(post_json("/num", "{\"i\":-9223372036854775809}"), "HTTP/1.1 400 Bad Request\r\n");
    assert_status(post_json("/num", "{\"i\":9223372036854775808}"), "HTTP/1.1 400 Bad Request\r\n");
    assert_status(post_json("/num", "{\"u\":-1}"), "HTTP/1.1 400 Bad Request\r\n");
    assert_status(post_json("/num", "{\"u\":-0}"), "HTTP/1.1 400 Bad Request\r\n");
    assert_status(post_json("/num", "{\"u\":123456789012345678901}"), "HTTP/1.1 400 Bad Request\r\n");

    // Strict RFC 8259 number grammar
    assert_status(post_json("/num", "{\"i\":01}"), "HTTP/1.1 400 Bad Request\r\n");
    assert_status(post_json("/num", "{\"i\":-01}"), "HTTP/1.1 400 Bad Request\r\n");
    assert_status(post_json("/num", "{\"i\":1.0}"), "HTTP/1.1 400 Bad Request\r\n");
    assert_status(post_json("/num", "{\"i\":1e2}"), "HTTP/1.1 400 Bad Request\r\n");
    assert_status(post_json("/num", "{\"f\":1.}"), "HTTP/1.1 400 Bad Request\r\n");
    assert_status(post_json("/num", "{\"f\":.1}"), "HTTP/1.1 400 Bad Request\r\n");
    assert_status(post_json("/num", "{\"f\":+1}"), "HTTP/1.1 400 Bad Request\r\n");

    let float_int = post_json("/num", "{\"f\":42}");
    assert_status(float_int, "HTTP/1.1 200 OK\r\n");
    let _, fi_b = split_response(float_int);
    assert(find(fi_b, "\"f\":42") >= 0);

    let num_exp = post_json("/num", "{\"f\":1e+2}");
    assert_status(num_exp, "HTTP/1.1 200 OK\r\n");
    let _, exp_b = split_response(num_exp);
    assert(find(exp_b, "\"f\":100") >= 0);

    let num_tiny = post_json("/num", "{\"f\":1e-999999}");
    assert_status(num_tiny, "HTTP/1.1 200 OK\r\n");
    let _, tiny_b = split_response(num_tiny);
    assert(find(tiny_b, "\"f\":0.0") >= 0);

    // Syntax, types, and escapes
    assert_status(post_json("/num", ""), "HTTP/1.1 400 Bad Request\r\n");
    assert_status(post_json("/num", "{\"i\":1,}"), "HTTP/1.1 400 Bad Request\r\n");
    assert_status(post_json("/dyn-nested", "{\"items\":[{\"val\":1},]}"), "HTTP/1.1 400 Bad Request\r\n");
    assert_status(post_json("/str", "{\"s\":null}"), "HTTP/1.1 400 Bad Request\r\n");
    assert_status(post_json("/str", "{\"s\":\"a\nb\"}"), "HTTP/1.1 400 Bad Request\r\n");
    assert_status(post_json("/str", "{\"unknown\":\"\\q\",\"s\":\"ok\"}"), "HTTP/1.1 400 Bad Request\r\n");
    assert_status(post_json("/str", "{\"\\q\":1}"), "HTTP/1.1 400 Bad Request\r\n");
    assert_status(post_json("/str", "{\"s\":\"\\u12\"}"), "HTTP/1.1 400 Bad Request\r\n");
    assert_status(post_json("/str", "{\"s\":\"\\u123g\"}"), "HTTP/1.1 400 Bad Request\r\n");
    assert_status(post_json("/str", "{\"s\":\"\\uDE00\\uD83D\"}"), "HTTP/1.1 400 Bad Request\r\n");
    assert_status(post_json("/str", "{\"s\":\"a\\u0000b\"}"), "HTTP/1.1 200 OK\r\n");
    assert_status(post_json("/bool", "{\"b\":tru}"), "HTTP/1.1 400 Bad Request\r\n");

    let bt = post_json("/bool", "{\"b\":true}");
    let _, bt_b = split_response(bt);
    assert(bt_b == "{\"b\":true}");

    let dup = post_json("/str", "{\"s\":\"first\",\"s\":\"second\"}");
    let _, dup_b = split_response(dup);
    assert(dup_b == "{\"s\":\"second\"}");

    let esc = post_json("/esc", "{\"a\":\"end\\\\\",\"b\":\"q\\\"q\"}");
    assert_status(esc, "HTTP/1.1 200 OK\r\n");
    let _, esc_b = split_response(esc);
    assert(esc_b == "{\"a\":\"end\\\\\",\"b\":\"q\\\"q\"}");

    // Iterative skip_value handles deep nesting and rejects malformed skipped values
    var deep: u8[>..] = [];
    deep.append("{\"skip\":");
    for i in 500 { deep.push('['); }
    deep.push('1');
    for i in 500 { deep.push(']'); }
    deep.append(",\"s\":\"deep-ok\"}");
    let deep_res = post_json("/str", deep);
    assert_status(deep_res, "HTTP/1.1 200 OK\r\n");
    let _, deep_b = split_response(deep_res);
    assert(deep_b == "{\"s\":\"deep-ok\"}");

    assert_status(post_json("/str", "{\"skip\":01,\"s\":\"ok\"}"), "HTTP/1.1 400 Bad Request\r\n");
    assert_status(post_json("/str", "{\"skip\":tru,\"s\":\"ok\"}"), "HTTP/1.1 400 Bad Request\r\n");
    assert_status(post_json("/str", "{\"skip\":[1,2"), "HTTP/1.1 400 Bad Request\r\n");

    // Nested structs, dynamic struct arrays, growable strings, top-level string arrays
    let nested = post_json("/nested", "{\"name\":\"top\",\"inner\":{\"val\":7,\"tag\":\"hi\"}}");
    let _, nested_b = split_response(nested);
    assert(nested_b == "{\"name\":\"top\",\"inner\":{\"val\":7,\"tag\":\"hi\"}}");

    let dn = post_json("/dyn-nested", "{\"items\":[{\"val\":1,\"tag\":\"a\"},{\"val\":2,\"tag\":\"b\"}]}");
    let _, dn_b = split_response(dn);
    assert(dn_b == "{\"items\":[{\"val\":1,\"tag\":\"a\"},{\"val\":2,\"tag\":\"b\"}]}");

    let gs = post_json("/grow-str", "{\"s\":\"hello\\nworld\"}");
    let _, gs_b = split_response(gs);
    assert(gs_b == "{\"s\":\"hello\\nworld\"}");

    let sa = post_json("/str-arr", "[\"a\",\"b\\nc\",\"\\u0041\"]");
    let _, sa_b = split_response(sa);
    assert(sa_b == "[\"a\",\"b\\nc\",\"A\"]");
}

fn test_routing_context_and_middleware_edges() {
    // Disjoint sibling groups do not leak headers
    let gb = send_ctx("GET /b/hit HTTP/1.1\r\n\r\n");
    assert_status(gb, "HTTP/1.1 200 OK\r\n");
    assert_has_header(gb, "X-From-B: b\r\n");
    assert_no_header(gb, "X-From-A:");

    // Trailing slash and root groups
    let sl = send_ctx("GET /slash/hi HTTP/1.1\r\n\r\n");
    let _, sl_b = split_response(sl);
    assert_status(sl, "HTTP/1.1 200 OK\r\n");
    assert(sl_b == "slash-hi");

    let rg = send_ctx("GET /root-grp HTTP/1.1\r\n\r\n");
    let _, rg_b = split_response(rg);
    assert_status(rg, "HTTP/1.1 200 OK\r\n");
    assert(rg_b == "root-grp-ok");

    // param_int / query_int overflow and max
    assert_status(send_ctx("GET /param/9223372036854775808 HTTP/1.1\r\n\r\n"), "HTTP/1.1 400 Bad Request\r\n");
    let pmax = send_ctx("GET /param/9223372036854775807 HTTP/1.1\r\n\r\n");
    let _, pmax_b = split_response(pmax);
    assert(pmax_b == "9223372036854775807");

    let qm = send_ctx("GET /q-multi?a=1%2B2&b=hello+world HTTP/1.1\r\n\r\n");
    let _, qm_b = split_response(qm);
    assert(qm_b == "1+2|hello world");

    let qi_over = send_ctx("GET /q-int?n=9223372036854775808 HTTP/1.1\r\n\r\n");
    let _, qi_over_b = split_response(qi_over);
    assert(qi_over_b == "ERR");

    // Cookie prefix collision, form decoding, empty form
    let cp = send_ctx("GET /cookie-prefix HTTP/1.1\r\nCookie: sid2=wrong; sid=right\r\n\r\n");
    let _, cp_b = split_response(cp);
    assert(cp_b == "right");

    let fe = send_ctx("POST /form-test HTTP/1.1\r\nContent-Type: application/x-www-form-urlencoded\r\nContent-Length: 0\r\n\r\n");
    let _, fe_b = split_response(fe);
    assert(fe_b == "missing");

    let fval = send_ctx("POST /form-test HTTP/1.1\r\nContent-Type: application/x-www-form-urlencoded\r\nContent-Length: 2\r\n\r\nk=");
    let _, fval_b = split_response(fval);
    assert(fval_b == "ok:");

    let fpct = send_ctx("POST /form-test HTTP/1.1\r\nContent-Type: application/x-www-form-urlencoded\r\nContent-Length: 14\r\n\r\nk=a+b%26c%3Dd!");
    let _, fpct_b = split_response(fpct);
    assert(fpct_b == "ok:a b&c=d!");

    // HEAD suppresses body while preserving Content-Length
    let hd = send_ctx("HEAD /head-test HTTP/1.1\r\n\r\n");
    assert_status(hd, "HTTP/1.1 200 OK\r\n");
    assert_has_header(hd, "Content-Length: 11\r\n");
    let _, hd_b = split_response(hd);
    assert(hd_b == "");

    // Header and fail calls after response are ignored
    let har = send_ctx("GET /hdr-after-resp HTTP/1.1\r\n\r\n");
    assert_no_header(har, "X-Late:");

    let far = send_ctx("GET /fail-after-resp HTTP/1.1\r\n\r\n");
    assert_status(far, "HTTP/1.1 200 OK\r\n");
    let _, far_b = split_response(far);
    assert(far_b == "first");

    // Header values with trailing spaces are rejected by http::field
    let ts = send_ctx("GET /trailing-space-hdr HTTP/1.1\r\n\r\n");
    let _, ts_b = split_response(ts);
    assert(ts_b == "rejected");

    // Redirect with custom 307 status
    let r307 = send_ctx("GET /redir-307 HTTP/1.1\r\n\r\n");
    assert_status(r307, "HTTP/1.1 307 Temporary Redirect\r\n");
    assert_has_header(r307, "Location: /new\r\n");

    // Chunked empty body and chunk extensions
    let ch_empty = send_ctx("POST /echo HTTP/1.1\r\nTransfer-Encoding: chunked\r\n\r\n0\r\n\r\n");
    assert_status(ch_empty, "HTTP/1.1 200 OK\r\n");
    let _, ch_empty_b = split_response(ch_empty);
    assert(ch_empty_b == "");

    let ch_ext = send_ctx("POST /echo HTTP/1.1\r\nTransfer-Encoding: chunked\r\n\r\n5;ext=1\r\nhello\r\n0\r\n\r\n");
    assert_status(ch_ext, "HTTP/1.1 200 OK\r\n");
    let _, ch_ext_b = split_response(ch_ext);
    assert(ch_ext_b == "hello");

    // Calling c.body() twice on a gathered >8KB body with timing middleware
    var big_b: u8[>..] = [];
    for i in 12000 { big_b.push('m'); }
    var big_req: u8[>..] = [];
    format(big_req, "POST /twice HTTP/1.1\r\nContent-Length: ", big_b.len, "\r\n\r\n", big_b);
    let bt_res = nami::serve_one(big_req) { app => body_twice_timing_routes(app); };
    assert_status(bt_res, "HTTP/1.1 200 OK\r\n");
    assert_has_header(bt_res, "Server-Timing: t;dur=");
    let _, bt_b = split_response(bt_res);
    assert(bt_b == "12000:12000:true");

    // CORS allowlist containing "*" and empty allowlist
    let ce = nami::serve_one("GET /d HTTP/1.1\r\nOrigin: https://any.test\r\n\r\n") {
        app => cors_star_list_routes(app);
    };
    assert_status(ce, "HTTP/1.1 200 OK\r\n");
    assert_has_header(ce, "Access-Control-Allow-Origin: https://any.test\r\n");
    assert_has_header(ce, "Vary: Origin\r\n");

    let cempty = nami::serve_one("GET /d HTTP/1.1\r\nOrigin: https://evil.test\r\n\r\n") {
        app => cors_empty_routes(app);
    };
    assert_status(cempty, "HTTP/1.1 403 Forbidden\r\n");

    // Bearer scheme case-insensitivity and empty token rejection
    let b_lower = nami::serve_one("GET /auth HTTP/1.1\r\nAuthorization: bearer secret\r\n\r\n") {
        app => bearer_routes(app);
    };
    assert_status(b_lower, "HTTP/1.1 200 OK\r\n");

    let b_empty = nami::serve_one("GET /auth HTTP/1.1\r\nAuthorization: Bearer \r\n\r\n") {
        app => bearer_routes(app);
    };
    assert_status(b_empty, "HTTP/1.1 401 Unauthorized\r\n");
}

fn test_audit_regressions() {
    // 1. Overlapping prefix groups must not leak headers via common_buf
    let og = nami::serve_one("GET /api/two HTTP/1.1\r\n\r\n") {
        app => overlapping_group_routes(app);
    };
    assert_status(og, "HTTP/1.1 200 OK\r\n");
    assert_has_header(og, "X-Global: g\r\n");
    assert_has_header(og, "X-From-Group2: ok\r\n");
    assert_no_header(og, "X-From-Group1:");

    let onf = nami::serve_one("GET /api/missing HTTP/1.1\r\n\r\n") {
        app => overlapping_group_routes(app);
    };
    assert_status(onf, "HTTP/1.1 404 Not Found\r\n");
    assert_has_header(onf, "X-Global: g\r\n");
    assert_has_header(onf, "X-NF: 1\r\n");
    assert_no_header(onf, "X-From-Group1:");
    assert_no_header(onf, "X-From-Group2:");

    let ng_ov = nami::serve_one("GET /api/two HTTP/1.1\r\n\r\n") {
        app => no_global_overlap_routes(app);
    };
    assert_status(ng_ov, "HTTP/1.1 200 OK\r\n");
    assert_has_header(ng_ov, "X-Public-Two: 2\r\n");
    assert_no_header(ng_ov, "X-Secret-Group:");

    let ng_cors = nami::serve_one("GET /api/missing HTTP/1.1\r\nOrigin: https://a.example\r\n\r\n") {
        app => no_global_cors_overlap_routes(app);
    };
    assert_status(ng_cors, "HTTP/1.1 404 Not Found\r\n");
    assert_has_header(ng_cors, "X-NF: 1\r\n");
    assert_no_header(ng_cors, "Access-Control-Allow-Origin:");
    assert_no_header(ng_cors, "Vary:");

    // 2. Nested groups and timing() inside a group compile and isolate headers
    let v2 = nami::serve_one("GET /api/v2/ping HTTP/1.1\r\n\r\n") {
        app => nested_group_and_timing_routes(app);
    };
    assert_status(v2, "HTTP/1.1 200 OK\r\n");
    assert_has_header(v2, "X-Api: 1\r\n");
    assert_has_header(v2, "X-V2: 2\r\n");
    assert_has_header(v2, "Server-Timing: api;dur=");
    let _, v2_b = split_response(v2);
    assert(v2_b == "v2-pong");

    let health = nami::serve_one("GET /api/health HTTP/1.1\r\n\r\n") {
        app => nested_group_and_timing_routes(app);
    };
    assert_status(health, "HTTP/1.1 200 OK\r\n");
    assert_has_header(health, "X-Api: 1\r\n");
    assert_has_header(health, "Server-Timing: api;dur=");
    assert_no_header(health, "X-V2:");
    let _, health_b = split_response(health);
    assert(health_b == "api-ok");

    // 3. Bearer realm escapes double quotes and backslashes
    let bqr = nami::serve_one("GET /r HTTP/1.1\r\n\r\n") {
        app => bearer_quoted_realm_routes(app);
    };
    assert_status(bqr, "HTTP/1.1 401 Unauthorized\r\n");
    assert_has_header(bqr, "WWW-Authenticate: Bearer realm=\"my\\\"real\\\\m\"\r\n");

    // 4. clear_cookie expires cookie with Max-Age=0
    let cc = nami::serve_one("GET /logout HTTP/1.1\r\n\r\n") {
        app => clear_cookie_routes(app);
    };
    assert_status(cc, "HTTP/1.1 200 OK\r\n");
    assert_has_header(cc, "Set-Cookie: sid=; Max-Age=0; Path=/app; Secure; HttpOnly; SameSite=Strict\r\n");

    // 5. Unmatched group calling timing() does not emit Server-Timing on later route
    let tr = nami::serve_one("GET /t/other HTTP/1.1\r\n\r\n") {
        app => timing_restore_routes(app);
    };
    assert_status(tr, "HTTP/1.1 200 OK\r\n");
    assert_no_header(tr, "Server-Timing:");
}

fn main() {
    test_json_edges();
    test_routing_context_and_middleware_edges();
    test_audit_regressions();
    print("edge_test: ok");
}
