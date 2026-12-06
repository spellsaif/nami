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

inline fn app_routes(app: nami::App&) {
    app.get("/query") { c =>
        let val, found = c.query("q");
        var out: u8[>..] = [];
        if found {
            format(out, "found:", val);
        } else {
            out.append("missing");
        }
        c.text(out);
    };

    app.get("/query-int") { c =>
        let val, ok = c.query_int("n");
        var out: u8[>..] = [];
        if ok {
            format(out, "ok:", val);
        } else {
            out.append("bad");
        }
        c.text(out);
    };

    app.get("/headers") { c =>
        let req_id, has_id = c.header("x-request-id");
        let _, has_missing = c.header("x-missing");
        var out: u8[>..] = [];
        format(out, if has_id { req_id } else { "none" }, "|", if has_missing { "yes" } else { "no" });
        c.text(out);
    };

    app.get("/cookies") { c =>
        let sid, has_sid = c.cookie("sid");
        let theme, has_theme = c.cookie("theme");
        let _, has_nope = c.cookie("nope");
        var out: u8[>..] = [];
        format(out,
               if has_sid { sid } else { "none" }, "|",
               if has_theme { theme } else { "none" }, "|",
               if has_nope { "yes" } else { "no" });
        c.text(out);
    };

    app.get("/set-header") { c =>
        let ok1 = c.set_header("X-Custom", "one");
        let ok2 = c.set_header("X-Extra", "two");
        let bad_crlf = c.set_header("X-Bad", "ok\r\nEvil: injected");
        let bad_lf = c.set_header("X-Bad-LF", "ok\nEvil: injected");
        let bad_name = c.set_header("Invalid Name", "value");
        assert(ok1 && ok2 && !bad_crlf && !bad_lf && !bad_name);
        c.text("headers-ok");
    };

    app.get("/scratch-repro") { c =>
        let ok1 = c.set_header("X-One", "1");
        let q1, found1 = c.query("a");
        var big: u8[>..] = [];
        for i in 512 { big.push('x'); }
        let ok2 = c.set_header("X-Two", big);
        let q2, found2 = c.query("b");
        assert(ok1 && ok2 && found1 && found2 && q2.len == 512);
        c.text(q1);
    };

    app.get("/double-res") { c =>
        c.text("first");
        c.text("second");
    };

    app.get("/html") { c => c.html("<h1>Hello</h1>"); };
    app.get("/html-err") { c => c.html("<p>Missing</p>", 404); };

    app.get("/redirect") { c => c.redirect("/next"); };
    app.get("/redirect-perm") { c => c.redirect("/moved", 301); };
    app.get("/redirect-bad") { c => c.redirect("/bad\r\nEvil: 1"); };

    app.get("/set-cookie") { c =>
        let ok1 = c.set_cookie("sid", "abc123", 3600);
        let ok2 = c.set_cookie(http::Cookie { name: "prefs", value: "dark", path: "/app", secure: true, same_site: "Strict", .. });
        let bad = c.set_cookie("bad;name", "val");
        assert(ok1 && ok2 && !bad);
        c.text("cookie-ok");
    };

    app.get("/json-raw") { c =>
        c.json_raw("{\"raw\":true}", 201);
    };

    app.post("/form") { c =>
        let user, has_user = c.form("user");
        let _, has_missing = c.form("missing");
        var out: u8[>..] = [];
        format(out, if has_user { user } else { "none" }, "|", if has_missing { "yes" } else { "no" });
        c.text(out);
    };

    app.post("/multipart") { c =>
        let val, _, ok = c.form_part("file");
        if !ok { c.fail(400, "missing_part"); }
        c.text(val);
    };

    app.get("/status-204") { c => c.status(204); };
    app.get("/status-202") { c => c.status(202); };

    app.get("/fail") { c =>
        c.fail(422, "validation_failed");
        c.text("unreachable");
    };

    app.get("/fail-detail") { c =>
        c.fail(400, "bad_input", "missing id");
    };

    app.get("/meta") { c =>
        var out: u8[>..] = [];
        format(out, c.method(), "|", c.path());
        c.bytes("application/octet-stream", out, 201);
    };
}

fn send(raw: const u8[:]) -> u8[>..] {
    return nami::serve_one(raw) { app => app_routes(app); };
}

fn test_query() {
    let missing = send("GET /query HTTP/1.1\r\n\r\n");
    let _, missing_body = split_response(missing);
    assert(missing_body == "missing");

    let other = send("GET /query?other=1 HTTP/1.1\r\n\r\n");
    let _, other_body = split_response(other);
    assert(other_body == "missing");

    let empty = send("GET /query?q= HTTP/1.1\r\n\r\n");
    let _, empty_body = split_response(empty);
    assert(empty_body == "found:");

    let bare = send("GET /query?q HTTP/1.1\r\n\r\n");
    let _, bare_body = split_response(bare);
    assert(bare_body == "found:");

    let decoded = send("GET /query?q=hello+world%20%26%2025%25 HTTP/1.1\r\n\r\n");
    let _, decoded_body = split_response(decoded);
    assert(decoded_body == "found:hello world & 25%");

    let bad_escape = send("GET /query?q=%ZZ HTTP/1.1\r\n\r\n");
    assert_status(bad_escape, "HTTP/1.1 400 Bad Request\r\n");

    let qi_missing = send("GET /query-int HTTP/1.1\r\n\r\n");
    let _, qim_body = split_response(qi_missing);
    assert(qim_body == "bad");

    let qi_invalid = send("GET /query-int?n=abc HTTP/1.1\r\n\r\n");
    let _, qii_body = split_response(qi_invalid);
    assert(qii_body == "bad");

    let qi_pos = send("GET /query-int?n=42 HTTP/1.1\r\n\r\n");
    let _, qip_body = split_response(qi_pos);
    assert(qip_body == "ok:42");

    let qi_neg = send("GET /query-int?n=-19 HTTP/1.1\r\n\r\n");
    let _, qin_body = split_response(qi_neg);
    assert(qin_body == "ok:-19");
}

fn test_headers_and_cookies() {
    let hdr = send("GET /headers HTTP/1.1\r\nX-Request-Id: req-99\r\n\r\n");
    let _, hdr_body = split_response(hdr);
    assert(hdr_body == "req-99|no");

    let ck = send("GET /cookies HTTP/1.1\r\nCookie: sid=abc123; theme=\"dark\"\r\n\r\n");
    let _, ck_body = split_response(ck);
    assert(ck_body == "abc123|dark|no");

    let set_hdr = send("GET /set-header HTTP/1.1\r\n\r\n");
    assert_status(set_hdr, "HTTP/1.1 200 OK\r\n");
    assert_has_header(set_hdr, "X-Custom: one\r\n");
    assert_has_header(set_hdr, "X-Extra: two\r\n");
    assert_no_header(set_hdr, "Evil:");
    let _, set_body = split_response(set_hdr);
    assert(set_body == "headers-ok");

    var qpad: u8[>..] = [];
    for i in 512 { qpad.push('b'); }
    var req_scratch: u8[>..] = [];
    format(req_scratch, "GET /scratch-repro?a=hello%20world&b=", qpad, " HTTP/1.1\r\n\r\n");
    let res_scratch = send(req_scratch);
    assert_status(res_scratch, "HTTP/1.1 200 OK\r\n");
    assert_has_header(res_scratch, "X-One: 1\r\n");
    assert_has_header(res_scratch, "X-Two: ");
    let _, body_scratch = split_response(res_scratch);
    assert(body_scratch == "hello world");
}

fn test_responses_and_fail() {
    let html_ok = send("GET /html HTTP/1.1\r\n\r\n");
    assert_status(html_ok, "HTTP/1.1 200 OK\r\n");
    assert_has_header(html_ok, "Content-Type: text/html; charset=utf-8\r\n");
    let _, html_body = split_response(html_ok);
    assert(html_body == "<h1>Hello</h1>");

    let html_err = send("GET /html-err HTTP/1.1\r\n\r\n");
    assert_status(html_err, "HTTP/1.1 404 Not Found\r\n");
    assert_has_header(html_err, "Content-Type: text/html; charset=utf-8\r\n");
    let _, html_err_body = split_response(html_err);
    assert(html_err_body == "<p>Missing</p>");

    let redir = send("GET /redirect HTTP/1.1\r\n\r\n");
    assert_status(redir, "HTTP/1.1 302 Found\r\n");
    assert_has_header(redir, "Location: /next\r\n");

    let redir_perm = send("GET /redirect-perm HTTP/1.1\r\n\r\n");
    assert_status(redir_perm, "HTTP/1.1 301 Moved Permanently\r\n");
    assert_has_header(redir_perm, "Location: /moved\r\n");

    let redir_bad = send("GET /redirect-bad HTTP/1.1\r\n\r\n");
    assert_status(redir_bad, "HTTP/1.1 500 Internal Server Error\r\n");
    let _, redir_bad_body = split_response(redir_bad);
    assert(redir_bad_body == "{\"error\":\"invalid_redirect\"}");

    let sc = send("GET /set-cookie HTTP/1.1\r\n\r\n");
    assert_status(sc, "HTTP/1.1 200 OK\r\n");
    assert_has_header(sc, "Set-Cookie: sid=abc123; Max-Age=3600; Path=/; HttpOnly; SameSite=Lax\r\n");
    assert_has_header(sc, "Set-Cookie: prefs=dark; Path=/app; Secure; SameSite=Strict\r\n");

    let jr = send("GET /json-raw HTTP/1.1\r\n\r\n");
    assert_status(jr, "HTTP/1.1 201 Created\r\n");
    assert_has_header(jr, "Content-Type: application/json\r\n");
    let _, jr_body = split_response(jr);
    assert(jr_body == "{\"raw\":true}");

    let form_body = "user=alice+smith&note=hi%21";
    var form_req: u8[>..] = [];
    format(form_req, "POST /form HTTP/1.1\r\nContent-Type: application/x-www-form-urlencoded\r\nContent-Length: ",
           form_body.len, "\r\n\r\n", form_body);
    let form_res = send(form_req);
    assert_status(form_res, "HTTP/1.1 200 OK\r\n");
    let _, f_out = split_response(form_res);
    assert(f_out == "alice smith|no");

    let mp_body = "--b1\r\nContent-Disposition: form-data; name=\"file\"; filename=\"a.txt\"\r\nContent-Type: text/plain\r\n\r\nhello-part\r\n--b1--\r\n";
    var mp_req: u8[>..] = [];
    format(mp_req, "POST /multipart HTTP/1.1\r\nContent-Type: multipart/form-data; boundary=b1\r\nContent-Length: ",
           mp_body.len, "\r\n\r\n", mp_body);
    let mp_res = send(mp_req);
    assert_status(mp_res, "HTTP/1.1 200 OK\r\n");
    let _, mp_out = split_response(mp_res);
    assert(mp_out == "hello-part");

    let mp_bad = send("POST /multipart HTTP/1.1\r\nContent-Type: text/plain\r\nContent-Length: 2\r\n\r\nhi");
    assert_status(mp_bad, "HTTP/1.1 415 Unsupported Media Type\r\n");

    let s204 = send("GET /status-204 HTTP/1.1\r\n\r\n");
    assert_status(s204, "HTTP/1.1 204 No Content\r\n");
    let _, s204_body = split_response(s204);
    assert(s204_body == "");

    let s202 = send("GET /status-202 HTTP/1.1\r\n\r\n");
    assert_status(s202, "HTTP/1.1 202 Accepted\r\n");
    assert_has_header(s202, "Content-Length: 0\r\n");

    let fail_res = send("GET /fail HTTP/1.1\r\n\r\n");
    assert_status(fail_res, "HTTP/1.1 422 Unprocessable Content\r\n");
    assert_has_header(fail_res, "Content-Type: application/json\r\n");
    let _, fail_body = split_response(fail_res);
    assert(fail_body == "{\"error\":\"validation_failed\"}");

    let fail_det = send("GET /fail-detail HTTP/1.1\r\n\r\n");
    assert_status(fail_det, "HTTP/1.1 400 Bad Request\r\n");
    let _, det_body = split_response(fail_det);
    assert(det_body == "{\"error\":\"bad_input\",\"detail\":\"missing id\"}");

    let meta = send("GET /meta?x=1 HTTP/1.1\r\n\r\n");
    assert_status(meta, "HTTP/1.1 201 Created\r\n");
    assert_has_header(meta, "Content-Type: application/octet-stream\r\n");
    let _, meta_body = split_response(meta);
    assert(meta_body == "GET|/meta");

    let double_res = send("GET /double-res HTTP/1.1\r\n\r\n");
    assert_status(double_res, "HTTP/1.1 200 OK\r\n");
    let _, double_body = split_response(double_res);
    assert(double_body == "first");
}

fn main() {
    test_query();
    test_headers_and_cookies();
    test_responses_and_fail();
    print("context_test: ok");
}
