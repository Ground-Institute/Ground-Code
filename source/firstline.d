module firstline;

// "Every person participant,"
// "has their own network/cluster of named agents"
// "kept by the same laye, (like `lgi`)"
//
// 「[Opus 5.6] An agent's first line: who lets it in is read of it, by itself. Every chain of lines that is of the」
// 「[Opus 5.6] agent begins with this one. laye keeps it (crates/laye-said/src/first.rs) and QNTX reads it (ats/ucan).」
//
// "but we interop with UCAN with our DSL"
// 「[Opus 5.6] It is a UCAN delegation (https://github.com/ucan-wg/delegation): the agent is iss and sub, who lets it」
// 「[Opus 5.6] in is aud, and cmd is /read.」

import zbuf : ZBuf;
import signed : Key;
import sacred_error : SacredError;

enum NONCE_BYTES = 12;

// 「[Opus 5.6] The varsig header: ed25519 over DAG-CBOR.」
private immutable ubyte[8] ED25519_DAG_CBOR = [0x34, 0x01, 0xed, 0x01, 0xed, 0x01, 0x13, 0x71];
// 「[Opus 5.6] As go-ucan, which QNTX reads it with, has it at v1.2.1.」
private enum DELEGATION = "ucan/dlg@1.0.0-rc.1";

// 「[Opus 5.6] The line in base64, signed by the agent's key now, for person's did:key. Nothing is put where it was」
// 「[Opus 5.6] not signed, and why says so.」
bool putFirstLine(ref ZBuf out_, ref const Key agent, const(char)[] person, ref SacredError why) {
    import dq.sign : randombytes_buf;
    ubyte[NONCE_BYTES] nonce = void;
    randombytes_buf(nonce.ptr, nonce.length);
    return putFirstLineAt(out_, agent, person, nonce, why);
}

// 「[Opus 5.6] putFirstLine, with its nonce given.」
bool putFirstLineAt(ref ZBuf out_, ref const Key agent, const(char)[] person, ref const ubyte[NONCE_BYTES] nonce,
        ref SacredError why) {
    import dq.sign : crypto_sign_detached, didOf;
    import fingerprint : putBase64;
    import signed : not;

    enum NOT_SIGNED = "the agent's first line was not signed";
    enum HEAD = 3, SIGNATURE = 64;
    Cbor!512 line;
    line.raw(0x82, 0x58, SIGNATURE);
    line.len += SIGNATURE;

    char[64] didBuf = void;
    auto did = didOf(didBuf, agent.public_);
    // 「[Opus 5.6] DAG-CBOR has a map's keys by their length, then by their letters.」
    line.raw(0xa2);
    line.text("h"); line.bytes(ED25519_DAG_CBOR[]);
    line.text(DELEGATION);
    line.raw(0xa7);
    line.text("aud"); line.text(person);
    line.text("cmd"); line.text("/read");
    line.text("exp"); line.raw(0xf6);
    line.text("iss"); line.text(did);
    line.text("pol"); line.raw(0x80);
    line.text("sub"); line.text(did);
    line.text("nonce"); line.bytes(nonce[]);
    if (line.over) return not(why, NOT_SIGNED, "who it is for is longer than a did:key");

    auto over = line.data[HEAD + SIGNATURE .. line.len];
    if (crypto_sign_detached(line.data.ptr + HEAD, null, over.ptr, over.length, agent.key.secret.ptr) != 0)
        return not(why, NOT_SIGNED, "crypto_sign_detached failed");
    putBase64(out_, line.data[0 .. line.len]);
    return true;
}

// 「[Opus 5.6] As much CBOR as the line is. What does not fit is not written, and `over` says so.」
private struct Cbor(size_t N) {
    ubyte[N] data;
    size_t len;
    bool over;

    void raw(scope const(ubyte)[] said...) {
        if (over || said.length > N - len) {
            over = true;
            return;
        }
        foreach (b; said) data[len++] = b;
    }

    void text(const(char)[] said) { held(0x60, cast(const(ubyte)[]) said); }

    void bytes(const(ubyte)[] said) { held(0x40, said); }

    private void held(ubyte major, const(ubyte)[] said) {
        if (said.length < 24) raw(cast(ubyte)(major | said.length));
        else if (said.length < 256) raw(cast(ubyte)(major | 24), cast(ubyte) said.length);
        else over = true;
        raw(said);
    }
}
