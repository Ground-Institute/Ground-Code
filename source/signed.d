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
import sacred_error : Origin, SacredError;

// 「[Opus 5.5] ground, as what makes an Error here. errored.d's own is not linked into ug.」
private __gshared Origin here = Origin("ground", &clock);

private size_t clock(char[] into) @nogc nothrow {
    import core.stdc.time : time, strftime, time_t, tm;
    import core.sys.posix.time : gmtime_r;
    time_t now = time(null);
    tm t;
    if (into.length == 0 || gmtime_r(&now, &t) is null) return 0;
    return strftime(into.ptr, into.length, "%Y-%m-%dT%H:%M:%SZ", &t);
}

enum SEED_BYTES = 32;

// 「[Opus 5.5] A key, and whether one is held.」
struct Key {
    dq.sign.Key key;
    bool held;
    ref const(ubyte[32]) public_() const return nothrow @nogc { return key.public_; }
}

// The key a seed is: what libsodium derives, as QNTX's ed25519.NewKeyFromSeed does.
Key keyOf(ref const ubyte[SEED_BYTES] seed, ref SacredError why) {
    Key k;
    k.held = dq.sign.keyOf(seed, k.key, why);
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
// 「[Opus 5.5] the url's origin. Nothing is put where dq did not sign, and why says so.」
bool putSigned(ref ZBuf out_, const(char)[] url, ref const Key key, ref SacredError why) {
    char[2048] buf = void;
    char[] value;
    if (!dq.sign.authorization(buf[], url, LABEL, key.key, value, why)) return false;
    out_.put("Authorization: ");
    out_.put(value);
    return true;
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
Key keptKey(const(char)* file, ref SacredError why) {
    Key k;
    k.held = placed(file, why) && dq.sign.readKey(file, k.key, why);
    return k;
}

// The key in file, made and kept there first when there is none: a seed of
// random bytes, written readable by its owner alone.
Key keepKey(const(char)* file, ref SacredError why) {
    Key k;
    k.held = placed(file, why) && dq.sign.keepKey(file, k.key, why);
    return k;
}

// 「[Opus 5.5] No file is named where there is no HOME or no session: ground's own Error.」
private bool placed(const(char)* file, ref SacredError why) {
    if (file !is null) return true;
    return not(why, "where the key is kept is not known", "there is no HOME, or no session");
}

// 「[Opus 5.6] Puts ground's own Error in why, and answers false.」
bool not(ref SacredError why, const(char)[] title, const(char)[] said) {
    import sacred_error : Severity, What;
    What what;
    what.severity = Severity.error;
    what.context.surface = "ground";
    what.title = title;
    what.why = said;
    why.release();
    why = here.make(what);
    return false;
}

// 「[Opus 5.5] The Error in one line, as a terminal shows it.」
void putError(Into)(ref Into out_, ref const SacredError e) {
    if (!e.made) {
        out_.put("there was no memory to say why");
        return;
    }
    out_.put(e.context.surface);
    out_.put(": ");
    out_.put(e.title);
    out_.put(": ");
    out_.put(e.why);
}

// The Authorization line for a request to url. To a node (signs), a signature
// by the key kept in ~/.qntx/key, and nothing when no key is kept. Anywhere
// else, the far end's own token as a bearer, or nothing. An absent line is an
// absent header.
//
// 「[Opus 5.5] What kept a node's line from being signed is returned.」
bool authLine(ref ZBuf line, const(char)[] url, const(char)[] token, bool signs, ref SacredError why,
              const(char)* keyAt = null) {
    import token : trimToken;
    line.reset();
    if (!signs) {
        auto tok = trimToken(token);
        if (tok.length == 0) return true;
        line.put("Authorization: Bearer ");
        line.put(tok);
        return true;
    }
    auto key = keptKey(keyAt is null ? keyFile() : keyAt, why);
    return key.held && putSigned(line, url, key, why);
}
