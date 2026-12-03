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

struct Primitives {
    a: i8,
    b: i16,
    c: i32,
    d: i64,
    e: u8,
    f: u16,
    g: u32,
    h: u64,
    p: f32,
    q: f64,
    ok: bool,
    text: const u8[:],
}

struct Tag {
    key: const u8[:],
    score: i64,
}

struct Profile {
    id: i64,
    handle: const u8[:],
    scores: i64[..4],
    tags: Tag[>..],
}

struct Secret {
    label: const u8[:],
    token: const u8[:],
}

fn nami::to_json(v: const Secret&, out: u8[>..]&) {
    out.append("{\"label\":");
    http::json_string(out, v.label);
    out.append(",\"token\":\"[redacted]\"}");
}

struct Envelope {
    ok: bool,
    secret: Secret,
}

struct FlatInput {
    name: const u8[:] = "anon",
    age: i64 = 18,
    active: bool = false,
}

struct BatchInput {
    title: const u8[:] = "",
    counts: i64[>..] = [],
}

struct TagBatchInput {
    title: const u8[:] = "",
    tags: const u8[:][>..] = [],
}

struct UintBox {
    id: u64 = 0,
}

struct NameBox {
    name: const u8[:] = "",
}

inline fn app_routes(app: nami::App&) {
    app.get("/primitives") { c =>
        c.json(Primitives {
            a: -8,
            b: -16,
            c: -32,
            d: -64,
            e: 8,
            f: 16,
            g: 32,
            h: 64,
            p: 0.5,
            q: 1.5,
            ok: true,
            text: "0123456789abcdef\"\\\n\t\r\x01",
        });
    };

    app.get("/nested") { c =>
        var tags: Tag[>..] = [];
        tags.push(Tag { key: "go", score: 10 });
        tags.push(Tag { key: "http", score: 20 });
        var scores: i64[..4] = [1, 2, 3];
        c.json(Profile {
            id: 7,
            handle: "kai",
            scores: scores,
            tags: copy(tags),
        }, 201);
    };

    app.get("/custom") { c =>
        c.json(Envelope {
            ok: true,
            secret: Secret { label: "api", token: "super-secret" },
        });
    };

    app.post("/flat") { c =>
        let input = c.req_json<FlatInput>();
        c.json(input);
    };

    app.post("/batch") { c =>
        var input = BatchInput { .. };
        c.req_json(input);
        c.json(copy(input));
    };

    app.post("/tag-batch") { c =>
        var input = TagBatchInput { .. };
        c.req_json(input);
        c.json(copy(input));
    };

    app.post("/u64") { c =>
        let v = c.req_json<UintBox>();
        c.json(v);
    };

    app.post("/escaped-key") { c =>
        let v = c.req_json<NameBox>();
        c.json(v);
    };
}

fn send(raw: const u8[:]) -> u8[>..] {
    return nami::serve_one(raw) { app => app_routes(app); };
}

fn post_json(path: const u8[:], json_body: const u8[:]) -> u8[>..] {
    var req: u8[>..] = [];
    format(req, "POST ", path, " HTTP/1.1\r\nContent-Type: application/json\r\nContent-Length: ",
           json_body.len, "\r\n\r\n", json_body);
    return send(req);
}

fn test_serialize() {
    let prim = send("GET /primitives HTTP/1.1\r\n\r\n");
    assert_status(prim, "HTTP/1.1 200 OK\r\n");
    assert_has_header(prim, "Content-Type: application/json\r\n");
    let _, prim_body = split_response(prim);
    assert(prim_body == "{\"a\":-8,\"b\":-16,\"c\":-32,\"d\":-64,\"e\":8,\"f\":16,\"g\":32,\"h\":64,\"p\":0.5,\"q\":1.5,\"ok\":true,\"text\":\"0123456789abcdef\\\"\\\\\\n\\t\\r\\u0001\"}");

    let nested = send("GET /nested HTTP/1.1\r\n\r\n");
    assert_status(nested, "HTTP/1.1 201 Created\r\n");
    let _, nested_body = split_response(nested);
    assert(nested_body == "{\"id\":7,\"handle\":\"kai\",\"scores\":[1,2,3],\"tags\":[{\"key\":\"go\",\"score\":10},{\"key\":\"http\",\"score\":20}]}");

    let custom = send("GET /custom HTTP/1.1\r\n\r\n");
    assert_status(custom, "HTTP/1.1 200 OK\r\n");
    let _, custom_body = split_response(custom);
    assert(custom_body == "{\"ok\":true,\"secret\":{\"label\":\"api\",\"token\":\"[redacted]\"}}");
}

fn test_parse_and_errors() {
    let flat_full = post_json("/flat", "{\"name\":\"Mio\",\"age\":21,\"active\":true}");
    assert_status(flat_full, "HTTP/1.1 200 OK\r\n");
    let _, flat_body = split_response(flat_full);
    assert(flat_body == "{\"name\":\"Mio\",\"age\":21,\"active\":true}");

    let flat_unknown = post_json("/flat", "{\"extra\":{\"nested\":[1,true,null,\"x\"]},\"name\":\"Bob\\n2\",\"skip_arr\":[1,2,3]}");
    assert_status(flat_unknown, "HTTP/1.1 200 OK\r\n");
    let _, unknown_body = split_response(flat_unknown);
    assert(unknown_body == "{\"name\":\"Bob\\n2\",\"age\":18,\"active\":false}");

    let batch = post_json("/batch", "{\"title\":\"release\",\"unknown\":{\"k\":1},\"counts\":[10,20,30]}");
    assert_status(batch, "HTTP/1.1 200 OK\r\n");
    let _, batch_body = split_response(batch);
    assert(batch_body == "{\"title\":\"release\",\"counts\":[10,20,30]}");

    let tag_batch = post_json("/tag-batch", "{\"title\":\"v0\",\"tags\":[\"alpha\",\"a\\tb\"],\"extra\":[true,false]}");
    assert_status(tag_batch, "HTTP/1.1 200 OK\r\n");
    let _, tag_body = split_response(tag_batch);
    assert(tag_body == "{\"title\":\"v0\",\"tags\":[\"alpha\",\"a\\tb\"]}");

    let bad_syntax = post_json("/flat", "{");
    assert_status(bad_syntax, "HTTP/1.1 400 Bad Request\r\n");
    let _, bad1 = split_response(bad_syntax);
    assert(bad1 == "{\"error\":\"invalid_json\"}");

    let trailing = post_json("/flat", "{\"name\":\"a\"} trailing");
    assert_status(trailing, "HTTP/1.1 400 Bad Request\r\n");
    let _, bad2 = split_response(trailing);
    assert(bad2 == "{\"error\":\"invalid_json\"}");

    let wrong_type = post_json("/flat", "{\"age\":\"not-an-int\"}");
    assert_status(wrong_type, "HTTP/1.1 400 Bad Request\r\n");
    let _, bad3 = split_response(wrong_type);
    assert(bad3 == "{\"error\":\"invalid_json\"}");

    let bad_escape = post_json("/flat", "{\"name\":\"\\q\"}");
    assert_status(bad_escape, "HTTP/1.1 400 Bad Request\r\n");

    let u64_max = post_json("/u64", "{\"id\":18446744073709551615}");
    assert_status(u64_max, "HTTP/1.1 200 OK\r\n");
    let _, u64_max_body = split_response(u64_max);
    assert(u64_max_body == "{\"id\":18446744073709551615}");

    let u64_over = post_json("/u64", "{\"id\":18446744073709551616}");
    assert_status(u64_over, "HTTP/1.1 400 Bad Request\r\n");
    let _, u64_over_body = split_response(u64_over);
    assert(u64_over_body == "{\"error\":\"invalid_json\"}");

    let escaped_key = post_json("/escaped-key", "{\"\\u006eame\":\"Alice\"}");
    assert_status(escaped_key, "HTTP/1.1 200 OK\r\n");
    let _, escaped_key_body = split_response(escaped_key);
    assert(escaped_key_body == "{\"name\":\"Alice\"}");

    let bad_surrogates = [
        "{\"name\":\"\\uD800\"}",
        "{\"name\":\"\\uDC00\"}",
        "{\"name\":\"\\uD800\\u0041\"}",
    ];
    for bad in bad_surrogates {
        let res_bad = post_json("/escaped-key", bad);
        assert_status(res_bad, "HTTP/1.1 400 Bad Request\r\n");
        let _, b_bad = split_response(res_bad);
        assert(b_bad == "{\"error\":\"invalid_json\"}");
    }

    let valid_pair = post_json("/escaped-key", "{\"name\":\"\\uD83D\\uDE00\"}");
    assert_status(valid_pair, "HTTP/1.1 200 OK\r\n");
    let _, pair_body = split_response(valid_pair);
    assert(pair_body == "{\"name\":\"😀\"}");
}

fn main() {
    test_serialize();
    test_parse_and_errors();
    print("json_test: ok");
}
