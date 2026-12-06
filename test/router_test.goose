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

inline fn v1_routes(app: nami::App&) {
    app.use(nami::cors("https://v1.test"));
    app.use(nami::bearer("v1-secret"));

    app.get("/") { c => c.text("v1-root"); };
    app.get("/hello") { c => c.text("v1-hello"); };
}

inline fn app_routes(app: nami::App&) {
    app.get("/ping") { c => c.text("pong"); };

    app.post("/items") { c => c.text("created", 201); };
    app.put("/items/:id") { c =>
        var out: u8[>..] = [];
        format(out, "put:", c.param("id"));
        c.text(out);
    };
    app.del("/items/:id") { c =>
        var out: u8[>..] = [];
        format(out, "del:", c.param("id"));
        c.text(out);
    };
    app.patch("/items/:id") { c =>
        var out: u8[>..] = [];
        format(out, "patch:", c.param("id"));
        c.text(out);
    };

    app.on("OPTIONS", "/explicit-options") { c => c.text("opts-ok"); };
    app.head("/head-only") { c => c.status(200); };
    app.options("/opt-only") { c => c.text("opt-helper"); };
    app.any("/any-method") { c =>
        var out: u8[>..] = [];
        format(out, "any:", c.method());
        c.text(out);
    };

    app.get("/users/:id/posts/:post") { c =>
        var out: u8[>..] = [];
        format(out, c.param("id"), ":", c.param("post"));
        c.text(out);
    };
    app.get("/files/*path") { c => c.text(c.param("path")); };

    app.get("/nums/:id") { c =>
        let n = c.param_int("id");
        var out: u8[>..] = [];
        format(out, n);
        c.text(out);
    };

    app.group("/v1", v1_routes);

    app.group("/inline") { sub =>
        sub.use(nami::cors("*"));
        sub.use() { c =>
            let _ = c.set_header("X-Inline-MW", "yes");
            let blk, has_block = c.header("x-block");
            if has_block && blk == "1" {
                c.fail(403, "blocked_by_mw");
            }
        };
        sub.get("/ok") { c => c.text("inline-ok"); };
    };

    app.get("/public") { c => c.text("public-ok"); };
}

inline fn fallback_routes(app: nami::App&) {
    app.get("/ok") { c => c.text("ok"); };
    app.not_found() { c => c.json_raw("{\"error\":\"custom_not_found\"}", 404); };
}

fn send(raw: const u8[:]) -> u8[>..] {
    return nami::serve_one(raw) { app => app_routes(app); };
}

fn test_methods_and_params() {
    let get_res = send("GET /ping HTTP/1.1\r\n\r\n");
    assert_status(get_res, "HTTP/1.1 200 OK\r\n");
    let _, get_body = split_response(get_res);
    assert(get_body == "pong");

    let head_res = send("HEAD /ping HTTP/1.1\r\n\r\n");
    assert_status(head_res, "HTTP/1.1 200 OK\r\n");
    let _, head_body = split_response(head_res);
    assert(head_body == "");

    let post_res = send("POST /items HTTP/1.1\r\nContent-Length: 0\r\n\r\n");
    assert_status(post_res, "HTTP/1.1 201 Created\r\n");
    let _, post_body = split_response(post_res);
    assert(post_body == "created");

    let put_res = send("PUT /items/7 HTTP/1.1\r\nContent-Length: 0\r\n\r\n");
    assert_status(put_res, "HTTP/1.1 200 OK\r\n");
    let _, put_body = split_response(put_res);
    assert(put_body == "put:7");

    let del_res = send("DELETE /items/7 HTTP/1.1\r\n\r\n");
    assert_status(del_res, "HTTP/1.1 200 OK\r\n");
    let _, del_body = split_response(del_res);
    assert(del_body == "del:7");

    let patch_res = send("PATCH /items/7 HTTP/1.1\r\nContent-Length: 0\r\n\r\n");
    assert_status(patch_res, "HTTP/1.1 200 OK\r\n");
    let _, patch_body = split_response(patch_res);
    assert(patch_body == "patch:7");

    let explicit_opt = send("OPTIONS /explicit-options HTTP/1.1\r\n\r\n");
    assert_status(explicit_opt, "HTTP/1.1 200 OK\r\n");
    let _, opt_body = split_response(explicit_opt);
    assert(opt_body == "opts-ok");

    let head_only = send("HEAD /head-only HTTP/1.1\r\n\r\n");
    assert_status(head_only, "HTTP/1.1 200 OK\r\n");

    let opt_only = send("OPTIONS /opt-only HTTP/1.1\r\n\r\n");
    assert_status(opt_only, "HTTP/1.1 200 OK\r\n");
    let _, opt_only_body = split_response(opt_only);
    assert(opt_only_body == "opt-helper");

    let any_get = send("GET /any-method HTTP/1.1\r\n\r\n");
    let _, any_get_body = split_response(any_get);
    assert(any_get_body == "any:GET");

    let any_put = send("PUT /any-method HTTP/1.1\r\nContent-Length: 0\r\n\r\n");
    let _, any_put_body = split_response(any_put);
    assert(any_put_body == "any:PUT");

    let auto_opt = send("OPTIONS /items/7 HTTP/1.1\r\n\r\n");
    assert_status(auto_opt, "HTTP/1.1 204 No Content\r\n");
    assert_has_header(auto_opt, "Allow: PUT, DELETE, PATCH\r\n");

    let star_opt = send("OPTIONS * HTTP/1.1\r\n\r\n");
    assert_status(star_opt, "HTTP/1.1 204 No Content\r\n");

    let nested_params = send("GET /users/alice/posts/99 HTTP/1.1\r\n\r\n");
    let _, nested_body = split_response(nested_params);
    assert(nested_body == "alice:99");

    let wildcard = send("GET /files/docs/readme.md HTTP/1.1\r\n\r\n");
    let _, wc_body = split_response(wildcard);
    assert(wc_body == "docs/readme.md");

    let int_ok = send("GET /nums/42 HTTP/1.1\r\n\r\n");
    assert_status(int_ok, "HTTP/1.1 200 OK\r\n");
    let _, int_body = split_response(int_ok);
    assert(int_body == "42");

    let int_neg = send("GET /nums/-7 HTTP/1.1\r\n\r\n");
    assert_status(int_neg, "HTTP/1.1 200 OK\r\n");
    let _, neg_body = split_response(int_neg);
    assert(neg_body == "-7");

    let int_bad = send("GET /nums/abc HTTP/1.1\r\n\r\n");
    assert_status(int_bad, "HTTP/1.1 400 Bad Request\r\n");
    let _, bad_body = split_response(int_bad);
    assert(bad_body == "{\"error\":\"invalid_param\"}");
}

fn test_groups_and_isolation() {
    let v1_root = send("GET /v1 HTTP/1.1\r\nOrigin: https://v1.test\r\nAuthorization: Bearer v1-secret\r\n\r\n");
    assert_status(v1_root, "HTTP/1.1 200 OK\r\n");
    assert_has_header(v1_root, "Access-Control-Allow-Origin: https://v1.test\r\n");
    let _, v1_root_body = split_response(v1_root);
    assert(v1_root_body == "v1-root");

    let v1_hello = send("GET /v1/hello HTTP/1.1\r\nOrigin: https://v1.test\r\nAuthorization: Bearer v1-secret\r\n\r\n");
    assert_status(v1_hello, "HTTP/1.1 200 OK\r\n");
    let _, v1_hello_body = split_response(v1_hello);
    assert(v1_hello_body == "v1-hello");

    let v1_unauth = send("GET /v1/hello HTTP/1.1\r\nOrigin: https://v1.test\r\n\r\n");
    assert_status(v1_unauth, "HTTP/1.1 401 Unauthorized\r\n");

    let prefix_boundary = send("GET /v1x HTTP/1.1\r\n\r\n");
    assert_status(prefix_boundary, "HTTP/1.1 404 Not Found\r\n");
    assert_no_header(prefix_boundary, "Access-Control-Allow-Origin:");

    let inline_ok = send("GET /inline/ok HTTP/1.1\r\n\r\n");
    assert_status(inline_ok, "HTTP/1.1 200 OK\r\n");
    assert_has_header(inline_ok, "Access-Control-Allow-Origin: *\r\n");
    assert_has_header(inline_ok, "X-Inline-MW: yes\r\n");
    let _, inline_body = split_response(inline_ok);
    assert(inline_body == "inline-ok");

    let inline_blocked = send("GET /inline/ok HTTP/1.1\r\nX-Block: 1\r\n\r\n");
    assert_status(inline_blocked, "HTTP/1.1 403 Forbidden\r\n");
    let _, blocked_body = split_response(inline_blocked);
    assert(blocked_body == "{\"error\":\"blocked_by_mw\"}");

    let inline_miss = send("GET /inline/missing HTTP/1.1\r\n\r\n");
    assert_status(inline_miss, "HTTP/1.1 404 Not Found\r\n");
    assert_no_header(inline_miss, "Access-Control-Allow-Origin:");

    let pub_res = send("GET /public HTTP/1.1\r\n\r\n");
    assert_status(pub_res, "HTTP/1.1 200 OK\r\n");
    assert_no_header(pub_res, "Access-Control-Allow-Origin:");
    let _, pub_body = split_response(pub_res);
    assert(pub_body == "public-ok");
}

fn test_errors_404_405_and_traversal() {
    let missing = send("GET /unknown HTTP/1.1\r\n\r\n");
    assert_status(missing, "HTTP/1.1 404 Not Found\r\n");

    let method_items = send("GET /items HTTP/1.1\r\n\r\n");
    assert_status(method_items, "HTTP/1.1 405 Method Not Allowed\r\n");
    assert_has_header(method_items, "Allow: POST\r\n");

    let method_ping = send("POST /ping HTTP/1.1\r\nContent-Length: 0\r\n\r\n");
    assert_status(method_ping, "HTTP/1.1 405 Method Not Allowed\r\n");
    assert_has_header(method_ping, "Allow: GET, HEAD\r\n");

    let dotdot = send("GET /files/../secret HTTP/1.1\r\n\r\n");
    assert_status(dotdot, "HTTP/1.1 400 Bad Request\r\n");

    let encoded_dotdot = send("GET /files/%2e%2e/secret HTTP/1.1\r\n\r\n");
    assert_status(encoded_dotdot, "HTTP/1.1 400 Bad Request\r\n");

    let single_dot = send("GET /files/./a HTTP/1.1\r\n\r\n");
    assert_status(single_dot, "HTTP/1.1 400 Bad Request\r\n");

    let group_dotdot = send("GET /v1/../public HTTP/1.1\r\n\r\n");
    assert_status(group_dotdot, "HTTP/1.1 400 Bad Request\r\n");

    let custom_nf = nami::serve_one("GET /missing HTTP/1.1\r\n\r\n") { app => fallback_routes(app); };
    assert_status(custom_nf, "HTTP/1.1 404 Not Found\r\n");
    let _, nf_body = split_response(custom_nf);
    assert(nf_body == "{\"error\":\"custom_not_found\"}");

    let nf_bad_path = nami::serve_one("GET /../secret HTTP/1.1\r\n\r\n") { app => fallback_routes(app); };
    assert_status(nf_bad_path, "HTTP/1.1 400 Bad Request\r\n");
}

fn main() {
    test_methods_and_params();
    test_groups_and_isolation();
    test_errors_404_405_and_traversal();
    print("router_test: ok");
}
