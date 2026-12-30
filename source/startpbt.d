module startpbt;

// "I can write what governs the agents myself, in my Obsidian, as pbt, and it reaches them without any agent in between."
//
// 「[Opus 5.6] SessionStart pbt was spoken when a session started new and never when it went on. A node's」
// 「[Opus 5.6] agent has one conversation that goes on for good, so pbt written after it began never reached」
// 「[Opus 5.6] it. What a session last heard is kept beside its key, as `startpbt`, and one that goes on is」
// 「[Opus 5.6] spoken to where the pbt is other than that.」

import hooks : Scope, scopeMatches;
import standing : keepTold, toldOtherwise;

private enum KEPT = "startpbt";

// 「[Opus 5.6] The SessionStart pbt that speaks at cwd, as 16 hex digits, or nothing where none does. It is of」
// 「[Opus 5.6] the pbt as written: what a check or a deliver finds differs from one start to the next.」
const(char)[] startDigest(const(Scope)[] scopes, const(char)[] cwd, ref char[16] buf) {
    import fingerprint : fnv1a64, splitmix64;
    ulong all = 0;
    bool any = false;
    foreach (ref sc; scopes) {
        if (!scopeMatches(sc, cwd)) continue;
        foreach (ref c; sc.controls) {
            any = true;
            static foreach (part; ["c.name", "c.msg.value", "c.sessionstart.check", "c.sessionstart.deliver"])
                all = splitmix64(all ^ fnv1a64(mixin(part)));
        }
    }
    if (!any) return buf[0 .. 0];
    foreach (i; 0 .. 16) buf[i] = "0123456789abcdef"[(all >> (60 - 4 * i)) & 15];
    return buf[];
}

// 「[Opus 5.6] Whether the SessionStart pbt whose digest this is, is spoken at a start of this source.」
bool startSpeaks(const(char)[] source, const(char)[] sessionId, const(char)[] digest) {
    import matcher : contains;
    if (source is null || contains(source, "startup") || contains(source, "clear")) return true;
    return contains(source, "resume") && digest.length > 0 && toldOtherwise(sessionId, digest, KEPT);
}

// 「[Opus 5.6] Keeps digest as the SessionStart pbt the session last heard.」
void keepStart(const(char)[] sessionId, const(char)[] digest) {
    cast(void) keepTold(sessionId, digest, KEPT);
}
