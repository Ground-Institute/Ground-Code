module signed_test;

// "A signature proves the key, and nothing reusable leaves the node."

import signed;
import zbuf : ZBuf;
import dq.sign : badUrl, crypto_sign_verify_detached, authorizationAt, isCode, jtiBytes, keyMissing, keyNotAFile, keyOpenToOthers, originOf;
import sacred_error : SacredError;

// The DID a seed is, as QNTX's access.EncodeDIDKey writes it for the same key.
unittest {
    ubyte[SEED_BYTES] zero;
    SacredError why;
    auto key = keyOf(zero, why);
    assert(key.held, "libsodium made no key of the zero seed");
    ZBuf did;
    putDID(did, key.public_);
    assert(did.slice() == "did:key:z6MkiTBz1ymuepAQ4HEHYSF1H8quG5GLVVQR3djdX3mDooWp", did.slice());
}

// A node signs for its origin, and a path is not part of it.
unittest {
    assert(originOf("https://api.q.sbvh.nl/api/attestations") == "https://api.q.sbvh.nl");
    assert(originOf("http://127.0.0.1:8770") == "http://127.0.0.1:8770");
    assert(originOf("http://127.0.0.1:41234/mcp?x=1") == "http://127.0.0.1:41234");
}

// 「[Opus 5.5] Base64url without padding, read back: how many bytes, or 0 for what is not it. Phobos' own」
// 「[Opus 5.5] throws, and ground is built with no exceptions.」
private size_t unBase64Url(const(char)[] text, ubyte[] into) {
    uint held;
    int bits;
    size_t n;
    foreach (c; text) {
        uint v;
        if (c >= 'A' && c <= 'Z') v = c - 'A';
        else if (c >= 'a' && c <= 'z') v = c - 'a' + 26;
        else if (c >= '0' && c <= '9') v = c - '0' + 52;
        else if (c == '-') v = 62;
        else if (c == '_') v = 63;
        else return 0;
        held = (held << 6) | v;
        bits += 6;
        if (bits < 8) continue;
        bits -= 8;
        if (n == into.length) return 0;
        into[n++] = cast(ubyte) (held >> bits);
    }
    return n;
}

// What is sent is the scheme and three parts, and the third is the key's
// signature over the first two.
unittest {
    ubyte[SEED_BYTES] zero;
    SacredError why;
    auto key = keyOf(zero, why);
    ubyte[jtiBytes] jti;
    foreach (i; 0 .. jtiBytes) jti[i] = cast(ubyte) i;
    char[2048] buf;
    char[] all;
    assert(authorizationAt(buf[], "https://api.q.sbvh.nl/api/attestations", LABEL, key.key, 1_800_000_000, jti, all, why));
    enum head = "Signed ";
    assert(all.length > head.length && all[0 .. head.length] == head, all);
    auto jwt = all[head.length .. $];
    size_t first = 0, second = 0, dots = 0;
    foreach (i, c; jwt) if (c == '.') { if (dots++ == 0) first = i; else second = i; }
    assert(dots == 2, jwt);

    // 「[Opus 5.5] The claims, read back: who, for which node, until when, its id, and its name.」
    enum claims = `{"iss":"did:key:z6MkiTBz1ymuepAQ4HEHYSF1H8quG5GLVVQR3djdX3mDooWp","sub":"did:key:z6MkiTBz1ymuepAQ4HEHYSF1H8quG5GLVVQR3djdX3mDooWp","aud":["https://api.q.sbvh.nl"],"exp":1800000060,"jti":"000102030405060708090a0b0c0d0e0f","label":"ground code"}`;
    ubyte[claims.length] said;
    assert(unBase64Url(jwt[first + 1 .. second], said[]) == claims.length, jwt[first + 1 .. second]);
    assert(cast(const(char)[]) said[] == claims, jwt[first + 1 .. second]);

    // The signature verifies against the key's public half.
    ubyte[64] sig;
    assert(unBase64Url(jwt[second + 1 .. $], sig[]) == 64);
    auto over = jwt[0 .. second];
    assert(crypto_sign_verify_detached(sig.ptr, cast(const(ubyte)*) over.ptr, over.length, key.key.public_.ptr) == 0,
        "the signature does not verify against the key");
}

// A node is never handed a token: what goes to it is signed, and with no key
// kept, nothing. Anywhere else, the far end's own token goes as a bearer.
unittest {
    import core.sys.posix.stdlib : setenv;
    ZBuf line;
    SacredError why;
    scope (exit) why.release();
    setenv("HOME", "/nonexistent-ground-home\0".ptr, 1);
    authLine(line, "https://api.q.sbvh.nl", "qntx_abc\n", true, why);
    assert(line.slice().length == 0, line.slice());
    authLine(line, "https://api.github.com/repos/teranos/ground", "gh_abc\n", false, why);
    assert(line.slice() == "Authorization: Bearer gh_abc", line.slice());
}

// A key kept signs for a node and for nothing else: GitHub, Sentry and Jev are
// never handed ground's DID.
unittest {
    import core.stdc.stdio : snprintf;
    import core.stdc.string : strlen;
    import core.sys.posix.stdlib : setenv;
    import core.sys.posix.unistd : getpid, unlink, rmdir;
    char[256] home = 0;
    snprintf(home.ptr, home.length, "/tmp/ground-signs-%d\0", getpid());
    char[256] file = 0;
    snprintf(file.ptr, file.length, "/tmp/ground-signs-%d/.qntx/key\0", getpid());
    SacredError why;
    scope (exit) why.release();
    assert(keepKey(file.ptr, why).held, "no key was made");
    setenv("HOME", home.ptr, 1);
    ZBuf line;
    authLine(line, "https://api.github.com/repos/teranos/ground/releases/latest", "", false, why);
    assert(line.slice().length == 0, line.slice());
    authLine(line, "https://api.q.sbvh.nl/api/attestations", "", true, why);
    enum signedLine = "Authorization: Signed ";
    assert(line.slice().length > signedLine.length && line.slice()[0 .. signedLine.length] == signedLine, line.slice());
    unlink(file.ptr);
    file[strlen(file.ptr) - 4] = 0; // .../.qntx
    rmdir(file.ptr);
    rmdir(home.ptr);
}

// A key file that is not its owner's alone is no key: readable by others, or a link.
unittest {
    import core.stdc.stdio : snprintf;
    import core.sys.posix.unistd : getpid, unlink, rmdir, symlink, write, close;
    import core.sys.posix.fcntl : open, O_WRONLY, O_CREAT;
    char[256] dir = 0;
    snprintf(dir.ptr, dir.length, "/tmp/ground-loose-%d\0", getpid());
    char[256] file = 0;
    snprintf(file.ptr, file.length, "/tmp/ground-loose-%d/key\0", getpid());
    char[256] link = 0;
    snprintf(link.ptr, link.length, "/tmp/ground-loose-%d/link\0", getpid());
    SacredError why;
    scope (exit) why.release();
    assert(keepKey(file.ptr, why).held, "no key was made");
    assert(symlink(file.ptr, link.ptr) == 0);
    assert(!keptKey(link.ptr, why).held && isCode(why, keyNotAFile), "a key was read through a link");
    char[256] loose = 0;
    snprintf(loose.ptr, loose.length, "/tmp/ground-loose-%d/loose\0", getpid());
    auto fd = open(loose.ptr, O_WRONLY | O_CREAT, 420); // 0644, as umask 022 leaves it
    assert(fd >= 0);
    enum seed = "0000000000000000000000000000000000000000000000000000000000000000\n";
    assert(write(fd, seed.ptr, seed.length) == seed.length);
    close(fd);
    assert(!keptKey(loose.ptr, why).held && isCode(why, keyOpenToOthers), "a key readable by others was read");
    unlink(loose.ptr);
    unlink(link.ptr);
    unlink(file.ptr);
    rmdir(dir.ptr);
}

// A key is made once, kept owner-only, and read back as the same key.
unittest {
    import core.stdc.stdio : snprintf;
    import core.sys.posix.unistd : getpid, unlink, rmdir;
    import core.sys.posix.sys.stat : stat_t, stat;
    char[256] dir = 0;
    snprintf(dir.ptr, dir.length, "/tmp/ground-key-%d\0", getpid());
    char[256] file = 0;
    snprintf(file.ptr, file.length, "/tmp/ground-key-%d/key\0", getpid());
    SacredError why;
    auto made = keepKey(file.ptr, why);
    assert(made.held, "no key was made");
    auto again = keepKey(file.ptr, why);
    assert(again.held && again.public_ == made.public_, "the key kept is not the key made");
    stat_t st;
    assert(stat(file.ptr, &st) == 0);
    assert((st.st_mode & 511) == 384, // 0777, 0600
           "the key is readable by others than its owner");
    unlink(file.ptr);
    rmdir(dir.ptr);
}

// 「[Opus 5.5] Why a line is not signed is dq's Error, and one line of it is what a terminal shows.」
unittest {
    import core.sys.posix.stdlib : setenv;
    ZBuf line;
    SacredError why;
    scope (exit) why.release();
    setenv("HOME", "/nonexistent-ground-home\0".ptr, 1);
    assert(!authLine(line, "https://api.q.sbvh.nl", "", true, why) && isCode(why, keyMissing));
    assert(why.source == "dq");
    ZBuf said;
    putError(said, why);
    enum start = "/nonexistent-ground-home/.qntx/key: the key was not read: open: ";
    assert(said.slice().length > start.length && said.slice()[0 .. start.length] == start, said.slice());
    ubyte[SEED_BYTES] zero;
    auto key = keyOf(zero, why);
    assert(!putSigned(line, "api.q.sbvh.nl", key, why) && isCode(why, badUrl));
    assert(line.slice().length == 0, line.slice());
}

// 「[Opus 5.5] Where no file is named, it is ground that says so, with its time.」
unittest {
    SacredError why;
    scope (exit) why.release();
    assert(!keptKey(null, why).held && why.made && why.source == "ground" && why.at.length == 20);
    assert(!keepKey(null, why).held && why.made);
}
