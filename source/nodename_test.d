module nodename_test;

// "A node's name is tied to it's identity"
//
// 「[Opus 5.5] l's card as l served it on 2026-12-06: its name is read once the signature is the」
// 「[Opus 5.5] key it names, and a card changed after it was signed says no name.」

import nodename : Said, readCard, keyOf, b64urlDecode, b64urlEncode, unsigned;

unittest {
    enum card = import("source/nodename_card.json");
    __gshared Said said;
    readCard(card, said);
    assert(said.named(), said.why.slice());
    assert(said.name.slice() == "l", said.name.slice());
    assert(said.did.slice() == "did:key:z6MkfvbCFgdjRCDcz4Urph5uTLjfThZUUxkQ4ekRhmSscSu2", said.did.slice());

    // 「[Opus 5.5, Sonnet 5.5, Fable 5.2] The same card with its name changed after it was signed.」
    __gshared char[1 << 16] changed;
    size_t n;
    bool done;
    for (size_t i = 0; i < card.length; i++) {
        if (!done && i + 10 <= card.length && card[i .. i + 10] == `"name":"l"`) {
            foreach (c; `"name":"K"`) changed[n++] = c;
            i += 9;
            done = true;
            continue;
        }
        changed[n++] = card[i];
    }
    assert(done);
    readCard(changed[0 .. n], said);
    assert(!said.named(), "a card changed after it was signed said a name");
}

unittest {
    ubyte[32] key;
    assert(keyOf("did:key:z6MkfvbCFgdjRCDcz4Urph5uTLjfThZUUxkQ4ekRhmSscSu2", key));
    assert(!keyOf("did:web:example.com", key));
    ubyte[8] raw;
    char[16] enc;
    const e = b64urlEncode(cast(const(ubyte)[]) "hi?>", enc[]);
    assert(enc[0 .. e] == "aGk_Pg", enc[0 .. e]);
    assert(b64urlDecode("aGk_Pg", raw[]) == 4 && cast(char[]) raw[0 .. 4] == "hi?>");

    char[64] dest;
    assert(unsigned(`{"a":1,"signatures":[{"p":"]"}],"z":2}`, dest[]) == `{"a":1,"z":2}`);
    assert(unsigned(`{"a":1}`, dest[]) is null);
}
