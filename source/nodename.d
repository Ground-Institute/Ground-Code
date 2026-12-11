module nodename;

// "it felt like we should have the qntx block be named like project is"
// "i say no two Nodes may hold the same name"
// "A node's name is carried with it"
// "A node's name is tied to it's identity"
//
// 「[Opus 5.5] A qntx block names no node by hand: the node says its name on its agent card,」
// 「[Opus 5.5] signed by its key, and ground reads it there. A card whose signature is not the」
// 「[Opus 5.5] key it names says no name, and one name said by two keys is held by neither.」

import zbuf : ZBuf;

extern (C) nothrow @nogc int crypto_sign_verify_detached(const(ubyte)* sig, const(ubyte)* m, ulong mlen, const(ubyte)* pk);

enum BOOK_COMMAND = q"EOS
# the name each node this ground names says of itself, on the card its key signed:
ground node
EOS";

// 「[Opus 5.5] The extension on a QNTX card that names its key (QNTX server/a2a_card.go).」
enum nodeExtension = "https://github.com/teranos/QNTX/blob/main/docs/adr/ADR-039-sigils.md#the-node-extension-v1";

// 「[Opus 5.5] What a card says of its node, once its signature is the key it names.」
struct Said {
    ZBuf name;
    ZBuf did;
    ZBuf why; // set when the card says no name
    bool named() { return why.len == 0; }
}

private immutable string b58 = "123456789ABCDEFGHJKLMNPQRSTUVWXYZabcdefghijkmnopqrstuvwxyz";

// 「[Opus 5.5] The ed25519 key a did:key names, or false.」
bool keyOf(const(char)[] did, ref ubyte[32] key) nothrow @nogc {
    enum prefix = "did:key:z";
    if (did.length <= prefix.length || did[0 .. prefix.length] != prefix) return false;
    ubyte[40] bytes; // big-endian, right-aligned
    foreach (c; did[prefix.length .. $]) {
        int v = -1;
        foreach (i, a; b58) if (a == c) { v = cast(int) i; break; }
        if (v < 0) return false;
        uint carry = v;
        foreach_reverse (ref b; bytes) {
            carry += cast(uint) b * 58;
            b = cast(ubyte)(carry & 0xff);
            carry >>= 8;
        }
        if (carry != 0) return false;
    }
    // 「[Opus 5.5, Sonnet 5.5, Fable 5.2] 34 bytes: 0xed 0x01, then the key.」
    foreach (b; bytes[0 .. 6]) if (b != 0) return false;
    if (bytes[6] != 0xed || bytes[7] != 0x01) return false;
    foreach (i; 0 .. 32) key[i] = bytes[8 + i];
    return true;
}

private int b64val(char c) nothrow @nogc {
    if (c >= 'A' && c <= 'Z') return c - 'A';
    if (c >= 'a' && c <= 'z') return c - 'a' + 26;
    if (c >= '0' && c <= '9') return c - '0' + 52;
    if (c == '-') return 62;
    if (c == '_') return 63;
    return -1;
}

// 「[Opus 5.5] base64url without padding, decoded into dest; the bytes written, or -1.」
long b64urlDecode(const(char)[] s, ubyte[] dest) nothrow @nogc {
    size_t n;
    uint acc;
    int bits;
    foreach (c; s) {
        const v = b64val(c);
        if (v < 0) return -1;
        acc = (acc << 6) | v;
        bits += 6;
        if (bits >= 8) {
            bits -= 8;
            if (n >= dest.length) return -1;
            dest[n++] = cast(ubyte)((acc >> bits) & 0xff);
        }
    }
    return n;
}

private immutable string b64chars = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_";

// 「[Opus 5.5] base64url without padding, written into dest; the chars written, or -1.」
long b64urlEncode(const(ubyte)[] data, char[] dest) nothrow @nogc {
    size_t n;
    uint acc;
    int bits;
    foreach (b; data) {
        acc = (acc << 8) | b;
        bits += 8;
        while (bits >= 6) {
            bits -= 6;
            if (n >= dest.length) return -1;
            dest[n++] = b64chars[(acc >> bits) & 63];
        }
    }
    if (bits > 0) {
        if (n >= dest.length) return -1;
        dest[n++] = b64chars[(acc << (6 - bits)) & 63];
    }
    return n;
}

// 「[Opus 5.5] The card as signed: its bytes as served, which QNTX serves in JCS, without its」
// 「[Opus 5.5] signatures member. Null when the card carries none.」
const(char)[] unsigned(const(char)[] card, char[] dest) nothrow @nogc {
    enum key = `"signatures":[`;
    size_t at = size_t.max;
    for (size_t i = 0; i + key.length <= card.length; i++)
        if (card[i .. i + key.length] == key) { at = i; break; }
    if (at == size_t.max) return null;
    size_t end = at + key.length;
    int depth = 1;
    bool inString;
    for (; end < card.length && depth > 0; end++) {
        const c = card[end];
        if (inString) {
            if (c == '\\') end++;
            else if (c == '"') inString = false;
        } else if (c == '"') inString = true;
        else if (c == '[') depth++;
        else if (c == ']') depth--;
    }
    if (depth != 0) return null;
    size_t from = at, to = end;
    if (from > 0 && card[from - 1] == ',') from--;
    else if (to < card.length && card[to] == ',') to++;
    const n = from + (card.length - to);
    if (n > dest.length) return null;
    foreach (i; 0 .. from) dest[i] = card[i];
    foreach (i; to .. card.length) dest[from + i - to] = card[i];
    return dest[0 .. n];
}

// 「[Opus 5.5] What card says of its node: its name and key, once one of its signatures is that」
// 「[Opus 5.5] key's over the card as signed. Otherwise why says what is missing.」
void readCard(const(char)[] card, ref Said said) {
    import libjsonc : json_object, json_object_put, json_object_get_string, json_object_get_string_len,
        json_object_array_length, json_object_array_get_idx, jsonField, parseJson;

    said.name.reset();
    said.did.reset();
    said.why.reset();
    auto root = parseJson(card);
    if (root is null) { said.why.put("the card is not JSON"); return; }
    scope (exit) json_object_put(root);

    const(char)[] str(json_object* v) {
        if (v is null) return null;
        auto p = json_object_get_string(v);
        return p is null ? null : p[0 .. json_object_get_string_len(v)];
    }

    const name = str(jsonField(root, "name"));
    if (name.length == 0) { said.why.put("the card says no name"); return; }

    const(char)[] did;
    auto exts = jsonField(jsonField(root, "capabilities"), "extensions");
    if (exts !is null)
        foreach (i; 0 .. json_object_array_length(exts)) {
            auto e = json_object_array_get_idx(exts, i);
            if (str(jsonField(e, "uri")) != nodeExtension) continue;
            did = str(jsonField(jsonField(e, "params"), "did"));
        }
    ubyte[32] key;
    if (did.length == 0 || !keyOf(did, key)) { said.why.put("the card names no key of its node"); return; }

    __gshared char[1 << 16] asSigned;
    const signedOver = unsigned(card, asSigned[]);
    if (signedOver is null) { said.why.put("the card carries no signature"); return; }

    auto sigs = jsonField(root, "signatures");
    const n = sigs is null ? 0 : json_object_array_length(sigs);
    foreach (i; 0 .. n) {
        auto s = json_object_array_get_idx(sigs, i);
        const protected_ = str(jsonField(s, "protected"));
        ubyte[64] sig;
        if (protected_.length == 0 || b64urlDecode(str(jsonField(s, "signature")), sig[]) != 64) continue;
        __gshared char[1 << 17] over;
        if (protected_.length + 1 >= over.length) continue;
        foreach (k, c; protected_) over[k] = c;
        over[protected_.length] = '.';
        const enc = b64urlEncode(cast(const(ubyte)[]) signedOver, over[protected_.length + 1 .. $]);
        if (enc < 0) { said.why.put("the card is longer than ground reads"); return; }
        const overLen = protected_.length + 1 + cast(size_t) enc;
        if (crypto_sign_verify_detached(sig.ptr, cast(const(ubyte)*) over.ptr, overLen, key.ptr) == 0) {
            said.name.put(name);
            said.did.put(did);
            return;
        }
    }
    said.why.put("no signature on the card is the key it names, ");
    said.why.put(did);
}

// 「[Opus 5.5] ground node: each node this ground names, as its card says it. 1 when one says」
// 「[Opus 5.5] no name, or when two keys say one name.」
int handleNode(int argc, const(char)** argv) {
    import core.stdc.stdio : stdout, stderr, fputs;
    import controls : qntxNode;
    import nodeconfig : NodeConfig, loadNodes;
    import http : httpGet;

    enum most = 9;
    const(char)[][most] urls;
    size_t count;
    if (qntxNode().present && qntxNode().url.length > 0) urls[count++] = qntxNode().url;
    __gshared NodeConfig nodes;
    loadNodes(nodes);
    foreach (i; 0 .. nodes.count) {
        const u = cast(const(char)[]) nodes.nodes[i].url;
        bool seen;
        foreach (held; urls[0 .. count]) if (held == u) seen = true;
        if (!seen && count < most) urls[count++] = u;
    }
    if (count == 0) {
        fputs("ground node: this ground names no node: qntx { url: }, or nodes.pbt\n", stderr);
        return 1;
    }

    __gshared Said[most] said;
    __gshared char[1 << 16] reply;
    int failed;
    foreach (i, url; urls[0 .. count]) {
        __gshared ZBuf at;
        at.reset();
        const(char)[] base = url;
        while (base.length > 0 && base[$ - 1] == '/') base = base[0 .. $ - 1];
        at.put(base);
        at.put("/.well-known/agent-card.json");
        auto r = httpGet(at.slice(), cast(const(char)[]) null, reply[], 10);
        if (r.status != 200) {
            said[i].why.reset();
            if (r.status > 0) {
                said[i].why.put("its card answered ");
                said[i].why.putUint(r.status);
            } else {
                said[i].why.put("its card was not reached: ");
                said[i].why.put(r.why());
            }
            continue;
        }
        readCard(reply[0 .. r.len], said[i]);
    }

    __gshared ZBuf line;
    foreach (i, url; urls[0 .. count]) {
        line.reset();
        line.put(url);
        line.put(": ");
        if (!said[i].named()) {
            line.put(said[i].why.slice());
            line.put("\n");
            fputs(line.ptr(), stderr);
            failed = 1;
            continue;
        }
        const(char)[] other;
        foreach (j; 0 .. count)
            if (j != i && said[j].named() && said[j].name.slice() == said[i].name.slice()
                    && said[j].did.slice() != said[i].did.slice())
                other = said[j].did.slice();
        if (other.length) {
            line.put(said[i].name.slice());
            line.put(", which ");
            line.put(other);
            line.put(" says too: no two nodes hold one name, so neither is called it\n");
            fputs(line.ptr(), stderr);
            failed = 1;
            continue;
        }
        line.put(said[i].name.slice());
        line.put(", held by ");
        line.put(said[i].did.slice());
        line.put(", whose key signed the card\n");
        fputs(line.ptr(), stdout);
    }
    return failed;
}
