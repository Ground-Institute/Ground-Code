module signed;

// "A signature proves the key, and nothing reusable leaves the node."
//
// "Tokens are to be removed from QNTX except for third-party OAuth clients"
//
// Ground speaks to its node as a key of its own: an ed25519 seed kept in
// ~/.qntx/key, named by its did:key, which the node knows from the sign-in the
// person said yes to (QNTX server/auth/device.go). Each request carries a JWT
// signed for that one request and that one node (QNTX server/auth/signed.go):
// what crosses the wire is spent once, and the key never does.

import zbuf : ZBuf;
// 「[Opus 5.5] dq signs, and reads the key (teranos/dq, kept here at the commit dq/sign.rev names).」
static import dq.sign;
import dq.sign : Fault;

extern (C) nothrow @nogc {
    int sodium_init();
    void randombytes_buf(void* buf, size_t size);
    // mkdirat, which nothing else in ground or ug declares: mkdir is declared twice over, with
    // Darwin's 16-bit mode_t by druntime and as uint by db, and a binary links one of them.
    int mkdirat(int fd, const(char)* path, uint mode);
}

// The directory a relative path is made in: the working one (fcntl.h's AT_FDCWD).
version (OSX) private enum AT_FDCWD = -2;
else private enum AT_FDCWD = -100;

enum SEED_BYTES = 32;

// 「[Opus 5.5] A key, and whether one is held.」
struct Key {
    dq.sign.Key key;
    bool held;
    ref const(ubyte[32]) public_() const return nothrow @nogc { return key.public_; }
}

// The key a seed is: what libsodium derives, as QNTX's ed25519.NewKeyFromSeed does.
Key keyOf(ref const ubyte[SEED_BYTES] seed) {
    Key k;
    k.held = dq.sign.keyOf(seed, k.key) == Fault.none;
    return k;
}

// 「[Opus 5.5] The did:key a public key is, as QNTX's access.EncodeDIDKey writes it.」
void putDID(ref ZBuf out_, ref const ubyte[32] public_) {
    char[64] buf = void;
    out_.put(dq.sign.didOf(buf, public_));
}

// 「[Opus 5.5] What ground's key calls itself: the name a node holds it under, said in」
// 「[Opus 5.5] every signature, and the name its grant is labelled with when the person」
// 「[Opus 5.5] signs ground in (code/login.d). A node told of a key it holds nothing for」
// 「[Opus 5.5] hands laye this name, and a key with no name was refused admission at q」
// 「[Opus 5.5] on 2026-11-28 at 09:03:34, with QNTX's words:」
// "person, peer, did and label are each named"
enum LABEL = "ground code";

// 「[Opus 5.5] The Authorization line a request to url goes with, signed by key now, for」
// 「[Opus 5.5] the url's origin. Nothing is put where dq names a fault.」
Fault putSigned(ref ZBuf out_, const(char)[] url, ref const Key key) {
    char[2048] buf = void;
    char[] value;
    auto fault = dq.sign.authorization(buf[], url, LABEL, key.key, value);
    if (fault != Fault.none) return fault;
    out_.put("Authorization: ");
    out_.put(value);
    return fault;
}

// The file ground's key is kept in: ~/.qntx/key, beside the token every
// ground used to read. Null when there is no home.
const(char)* keyFile() {
    import core.stdc.stdlib : getenv;
    __gshared ZBuf path;
    path.reset();
    auto home = getenv("HOME\0".ptr);
    if (home is null) return null;
    size_t n = 0;
    while (home[n] != 0) n++;
    path.put(home[0 .. n]);
    path.put("/.qntx/key");
    return path.ptr();
}

// 「[Opus 5.5] The key kept in file, and why when it is not held.」
Key keptKey(const(char)* file, ref Fault fault) {
    Key k;
    fault = file is null ? Fault.noHome : dq.sign.readKey(file, k.key);
    k.held = fault == Fault.none;
    return k;
}

Key keptKey(const(char)* file) {
    Fault fault;
    return keptKey(file, fault);
}

// The key in file, made and kept there first when there is none: a seed of
// random bytes, written readable by its owner alone.
Key keepKey(const(char)* file) {
    Fault fault;
    cast(void) keptKey(file, fault);
    if (fault == Fault.keyMissing) makeKey(file);
    return keptKey(file);
}

private void makeKey(const(char)* file) {
    import core.sys.posix.fcntl : open, O_WRONLY, O_CREAT, O_EXCL;
    import core.sys.posix.unistd : write, close;
    if (sodium_init() < 0) return;
    ubyte[SEED_BYTES] seed;
    randombytes_buf(seed.ptr, seed.length);
    // Every directory on the way, as mkdir -p makes them, each its owner's alone.
    __gshared ZBuf dir;
    dir.reset();
    size_t n = 0;
    while (file[n] != 0) n++;
    auto path = file[0 .. n];
    size_t slash = path.length;
    while (slash > 0 && path[slash - 1] != '/') slash--;
    if (slash > 1) {
        dir.put(path[0 .. slash - 1]);
        auto d = cast(char*) dir.ptr();
        foreach (i; 1 .. dir.len + 1) {
            if (d[i] != '/' && d[i] != 0) continue;
            auto was = d[i];
            d[i] = 0;
            mkdirat(AT_FDCWD, d, 448); // 0700
            d[i] = was;
            if (was == 0) break;
        }
    }
    auto fd = open(file, O_WRONLY | O_CREAT | O_EXCL, 384); // 0600
    if (fd < 0) return;
    enum hex = "0123456789abcdef";
    char[2 * SEED_BYTES + 1] text;
    foreach (i, b; seed) {
        text[2 * i] = hex[b >> 4];
        text[2 * i + 1] = hex[b & 15];
    }
    text[2 * SEED_BYTES] = '\n';
    auto wrote = write(fd, text.ptr, text.length);
    auto closed = close(fd);
    if (wrote != text.length || closed != 0) {
        // A seed half written is no key, and O_EXCL would keep the next sign-in
        // from making one: what this attempt made goes.
        import core.sys.posix.unistd : unlink;
        unlink(file);
    }
}

// The Authorization line for a request to url. To a node (signs), a signature
// by the key kept in ~/.qntx/key, and nothing when no key is kept. Anywhere
// else, the far end's own token as a bearer, or nothing. An absent line is an
// absent header.
//
// 「[Opus 5.5] What kept a node's line from being signed is returned.」
Fault authLine(ref ZBuf line, const(char)[] url, const(char)[] token, bool signs, const(char)* keyAt = null) {
    import token : trimToken;
    line.reset();
    if (!signs) {
        auto tok = trimToken(token);
        if (tok.length == 0) return Fault.none;
        line.put("Authorization: Bearer ");
        line.put(tok);
        return Fault.none;
    }
    Fault fault;
    auto key = keptKey(keyAt is null ? keyFile() : keyAt, fault);
    return key.held ? putSigned(line, url, key) : fault;
}
