module firstline_test;

// "but we interop with UCAN with our DSL"

import firstline;
import zbuf : ZBuf;
import signed : Key, keyOf, SEED_BYTES;
import sacred_error : SacredError;

// 「[Opus 5.6] BOB is read of ROBERT by ROBERT, byte for byte as laye (crates/laye-said/src/names.rs) and QNTX」
// 「[Opus 5.6] (ats/ucan/testdata/1-bob-by-robert.cbor) hold it.」
enum AGREED = "glhAtHoQMHuF5B3lWrnyVjukwYDCzP4FRi0smk7evL3ZjA97scryyWYmO38YN9h8zOdEGJEeBUyWu6NecHN4pbseAqJhaEg0Ae0B7QETcXN1Y2FuL2RsZ0AxLjAuMC1yYy4xp2NhdWR4OGRpZDprZXk6ejZNa285aFRnZ013alNURWFKYVBVZkU2dHFjeTJ4dlU2Qm5OcTNlM284cVZCaXlIY2NtZGUvcmVhZGNleHD2Y2lzc3g4ZGlkOmtleTp6Nk1rdlJYTlljRTdNTWR1eW5XVGdlS2JEYVQxaWlqRFNDOHBacVhaYzhySFByZjJjcG9sgGNzdWJ4OGRpZDprZXk6ejZNa3ZSWE5ZY0U3TU1kdXluV1RnZUtiRGFUMWlpakRTQzhwWnFYWmM4ckhQcmYyZW5vbmNlTAcHBwcHBwcHBwcHBw==";
enum BOB = "did:key:z6Mko9hTggMwjSTEaJaPUfE6tqcy2xvU6BnNq3e3o8qVBiyH";

private Key robert() {
    ubyte[SEED_BYTES] seed = 3;
    SacredError why;
    auto key = keyOf(seed, why);
    assert(key.held);
    return key;
}

unittest {
    auto key = robert();
    ubyte[NONCE_BYTES] nonce = 7;
    ZBuf line;
    SacredError why;
    assert(putFirstLineAt(line, key, BOB, nonce, why));
    assert(line.slice() == AGREED, line.slice());
}

// 「[Opus 5.6] Each is a line of its own: signed twice, it is not the same one.」
unittest {
    auto key = robert();
    ZBuf one, two;
    SacredError why;
    assert(putFirstLine(one, key, BOB, why) && putFirstLine(two, key, BOB, why));
    assert(one.slice().length == AGREED.length, one.slice());
    assert(one.slice() != two.slice());
}

// 「[Opus 5.6] Who is no did:key this can hold gets no line, and it is said why.」
unittest {
    auto key = robert();
    ZBuf line;
    SacredError why;
    scope (exit) why.release();
    char[300] long_ = 'z';
    assert(!putFirstLine(line, key, long_[], why));
    assert(line.slice().length == 0 && why.made);
}
