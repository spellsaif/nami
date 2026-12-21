# JSON Serialization & Parsing

Nami includes a zero-dependency, compile-time JSON serializer and parser in `json.goose` powered by Goose's `const for <N, A> in fields<T>` reflection and `http::json_string`.

## Serializing Responses (`c.json`)

```goose
struct Tag {
    key: const u8[:],
    score: i64,
}

struct Profile {
    id: i64,
    handle: const u8[:],
    tags: Tag[>..],
}

app.get("/profile") { c =>
    var tags: Tag[>..] = [];
    tags.push(Tag { key: "goose", score: 10 });
    c.json(Profile { id: 1, handle: "kai", tags: copy(tags) });
};
```

Supported types:
- Integers: `i8`, `i16`, `i32`, `i64`, `u8`, `u16`, `u32`, `u64`
- Floats: `f32`, `f64` (`NaN` and `Inf` serialize as `null`, `-0.0` as `-0.0`)
- `bool` (`true` / `false`)
- Strings: `const u8[:]`, `u8[..N]`, `u8[>..]` (escaped via `http::json_string`)
- Arrays/slices of any supported type
- Nested structs

## Custom Serialization (`nami::to_json`)

Override serialization for any type by defining `fn nami::to_json(v: const MyType&, out: u8[>..]&)`:

```goose
struct Secret {
    label: const u8[:],
    token: const u8[:],
}

fn nami::to_json(v: const Secret&, out: u8[>..]&) {
    out.append("{\"label\":");
    http::json_string(out, v.label);
    out.append(",\"token\":\"[redacted]\"}");
}
```

See [examples/json_serialize.goose](https://github.com/spellsaif/nami/blob/master/examples/json_serialize.goose) for a runnable example.

## Parsing Requests (`c.req_json`)

For flat structs (or nested structs without `[>..]` fields):

```goose
struct CreateUser {
    name: const u8[:] = "",
    age: i64 = 18,
    active: bool = false,
}

app.post("/users") { c =>
    let input = c.req_json<CreateUser>();
    c.json(input, 201);
};
```

For **top-level arrays** or structs containing **`[>..]` dynamic array/string fields**, pass `out` by reference:

```goose
struct BatchInput {
    title: const u8[:] = "",
    counts: i64[>..] = [],
}

app.post("/batch") { c =>
    var input = BatchInput { .. };
    c.req_json(input);
    c.json(copy(input));
};
```

## Parser Guarantees

- Strict RFC 8259 numbers: rejects leading zeros (`01`), trailing/leading dots (`1.`, `.1`), `+1`, trailing commas, and integer/float mismatches.
- Exact range checks for `i8`, `i16`, `i32`, `i64`, `u8`, `u16`, `u32`, and `u64` (including `i64::MIN` and `u64::MAX`).
- Decodes `\uXXXX` escapes in both keys and values, rejecting invalid/truncated hex and lone/reversed UTF-16 surrogates.
- Skips unknown keys iteratively (handles deep nesting without stack overflow) while still validating skipped values and escapes.
- Duplicate keys use last-write-wins semantics.
- Rejects trailing input after the root JSON value.
- Any parse failure unwinds with `400 {"error":"invalid_json"}`.
