namespace nami;

import std;
import http from "github.com/kaitk/goose-http@v0.5.20";
import .nami;
import .context;

// Inserts Host: localhost into HTTP/1.1 requests lacking a Host header so
// concise test inputs pass http::parse's RFC 9112 Host requirement.
fn normalize_request(text: const u8[:], out: u8[>..]&) -> const u8[:] {
    out.clear();
    let head_end = find(text, "\r\n\r\n");
    guard head_end >= 0 else { return text; }
    let head = text[..head_end];
    var pos = 0;
    while pos + 1 < head.len && head[pos] == '\r' && head[pos + 1] == '\n' { pos += 2; }
    let line_rel = find(head[pos..], "\r\n");
    let req_line = if line_rel >= 0 { head[pos..pos + line_rel] } else { head[pos..] };
    guard ends_with(req_line, " HTTP/1.1") else { return text; }
    var cur = if line_rel >= 0 { pos + line_rel + 2 } else { head.len };
    while cur < head.len {
        let next_rel = find(head[cur..], "\r\n");
        let line = if next_rel >= 0 { head[cur..cur + next_rel] } else { head[cur..] };
        let colon = position(line, ':');
        if colon > 0 && http::same_name(line[..colon], "host") {
            return text;
        }
        if next_rel < 0 { break; }
        cur += next_rel + 2;
    }
    out.append(head);
    out.append("\r\nHost: localhost");
    out.append(text[head_end..]);
    return out;
}

inline fn serve_one<H>(text: const u8[:], cfg: http::Config = http::Config { .. }) -> u8[>..] {
    var norm: u8[>..] = [];
    let raw = normalize_request(text, norm);
    var common: u8[>..] = [];
    if cfg.server.len > 0 {
        http::common_fields(common, cfg.server, 1791633600);
    }
    var out_buf: u8[>..] = [];
    let req, status = http::parse(raw, cfg.max_head, cfg.max_body, cfg.max_line, cfg.max_fields);
    if status == http::INCOMPLETE {
        http::refuse(out_buf, 400, common);
        return out_buf;
    }
    if status != 200 {
        http::refuse(out_buf, status, common);
        return out_buf;
    }

    let rest = raw[req.len..];
    let room = cfg.max_head - req.len;
    var whole = false;
    var whole_body = rest[..0];
    var chunked_copy: u8[>..] = [];

    if req.chunked {
        let wire, cs = http::chunked_len(rest);
        if cs == http::INCOMPLETE {
            http::refuse(out_buf, 400, common);
            return out_buf;
        }
        if cs != 200 {
            http::refuse(out_buf, cs, common);
            return out_buf;
        }
        let _, fs = http::frame_body(rest, req, room);
        if fs == 200 {
            whole = true;
            chunked_copy.append(rest[..wire]);
            let n, _ = http::dechunk(chunked_copy);
            whole_body = chunked_copy[..n];
        }
    } else {
        if rest.len < req.body {
            http::refuse(out_buf, 400, common);
            return out_buf;
        }
        whole = req.body <= room;
        whole_body = rest[..req.body];
    }

    var keep = req.keep_alive;
    var stream = http::Stream { .. };
    var ex = Exchange { .. };
    let reply = http::Reply {
        buf: out_buf,
        common: common,
        keep_alive: keep,
        minor: req.minor,
        head: req.method == "HEAD",
        stream: stream,
    };

    if whole {
        dispatch_request(req, whole_body, false, http::REQUEST, ex, reply) { a => H(a); };
        return out_buf;
    }

    dispatch_request(req, "", true, http::REQUEST, ex, reply) { a => H(a); };
    if (ex.mode & GATHERING) == 0 {
        return out_buf;
    }

    if req.chunked {
        var cur = rest;
        var br = http::BodyReader.ChunkSize;
        var taken: i64 = 0;
        while br != http::BodyReader.None {
            let d0, d1, rs = http::read_body(cur, br);
            if rs != 200 {
                http::release_gather(ex.run);
                ex.mode = ex.mode & ~GATHERING;
                out_buf.clear();
                http::refuse(out_buf, 400, common);
                return out_buf;
            }
            let ended = br == http::BodyReader.None;
            let piece = if ended { cur[d0..d0] } else { cur[d0..d1] };
            cur = cur[d1..];
            taken += piece.len;
            if taken > cfg.max_body {
                http::release_gather(ex.run);
                ex.mode = ex.mode & ~GATHERING;
                write_error(reply, 413, "body_too_large");
                return out_buf;
            }
            if piece.len > 0 && !http::gather_piece(ex.run, piece) {
                http::release_gather(ex.run);
                ex.mode = ex.mode & ~GATHERING;
                write_error(reply, 413, "body_too_large");
                return out_buf;
            }
        }
    } else {
        let total = req.body;
        var off: i64 = 0;
        let step: i64 = 4096;
        while off < total {
            let end = min(off + step, total);
            if !http::gather_piece(ex.run, rest[off..end]) {
                http::release_gather(ex.run);
                ex.mode = ex.mode & ~GATHERING;
                write_error(reply, 413, "body_too_large");
                return out_buf;
            }
            off = end;
        }
    }

    ex.mode = ex.mode & ~GATHERING;
    defer http::release_gather(ex.run);
    let head = ex.run.head;
    let slice = http::gathered[ex.run.at..ex.run.at + ex.run.len];
    let greq, gs = http::parse(slice[..head], head, ex.limit, head, head);
    if gs == 200 {
        dispatch_request(greq, slice[head..], false, http::END, ex, reply) { a => H(a); };
    } else {
        reply.keep_alive = false;
        write_error(reply, 500, "internal_error");
    }
    return out_buf;
}
