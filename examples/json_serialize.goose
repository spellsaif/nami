import std;
import http from "github.com/kaitk/goose-http@v0.5.20";
import nami from "..";

struct Character {
    id: i64,
    name: const u8[:],
}

struct Secret {
    label: const u8[:],
    token: const u8[:],
}

// Override Nami's compile-time JSON serializer for a specific type.
fn nami::to_json(v: const Secret&, out: u8[>..]&) {
    out.append("{\"label\":");
    http::json_string(out, v.label);
    out.append(",\"token\":\"[redacted]\"}");
}

struct Anime {
    id: i64,
    name: const u8[:],
    watched: bool,
    character: Character,
    secret: Secret,
}

inline fn routes(app: nami::App&) {
    app.get("/anime") { c =>
        c.json(Anime {
            id: 1,
            name: "Moonlit Fantasy",
            watched: true,
            character: Character {
                id: 1,
                name: "Mio",
            },
            secret: Secret {
                label: "api",
                token: "super-secret",
            },
        });
    };

    app.get("/list") { c =>
        let anime_list = ["Naruto", "One Piece", "Death Note", "Attack on Titan", "ReLife", "Oregairu"];
        c.json(anime_list);
    };
}

fn main() {
    let anime_res = nami::serve_one("GET /anime HTTP/1.1\r\n\r\n") { app => routes(app); };
    let list_res = nami::serve_one("GET /list HTTP/1.1\r\n\r\n") { app => routes(app); };
    print(anime_res);
    print(list_res);
}