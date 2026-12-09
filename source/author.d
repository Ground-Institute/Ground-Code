module author;

// "so each agent session should get it's own key an identity? so they also stop comitting as me?"
//
// 「[Fable 5.2] A commit made in a session is by the session. Claude Code hands a hook at」
// 「[Fable 5.2] session start a file (CLAUDE_ENV_FILE) whose lines every Bash command of that」
// 「[Fable 5.2] session runs first, and ground writes git's author and committer there: the」
// 「[Fable 5.2] session's name, at the address its DID is at the host it was named at, as」
// 「[Fable 5.2] QNTX's Node Agent's is (QNTX server/claude_git.go, ADR-048 "Its git").」
// 「[Fable 5.2] A commit the person makes in a shell of their own runs no such file, and is theirs.」

import zbuf : ZBuf;
import matcher : indexOf;

// 「[Fable 5.2] The line ground's own are found by, so a session that starts again is written once.」
enum MARK = "# ground: this session's commits are by the session";

// 「[Fable 5.2] The host a node answers on, out of its address; localhost for none, as QNTX says it.」
const(char)[] hostOfNode(const(char)[] node) {
    auto s = node;
    auto at = indexOf(s, "://");
    if (at >= 0) s = s[at + 3 .. $];
    size_t end = 0;
    while (end < s.length && s[end] != '/' && s[end] != ':' && s[end] != '?') end++;
    return end == 0 ? "localhost" : s[0 .. end];
}

// 「[Fable 5.2] One word to a shell, whatever stands in it.」
private void putQuoted(ref ZBuf o, const(char)[] s) {
    o.put("'");
    foreach (c; s) {
        if (c == '\'') o.put(`'\''`);
        else o.putChar(c);
    }
    o.put("'");
}

// "why would ground ask for a rename, its the same session"
// 「[Fable 5.2] The lines a shell runs: the name is read where ground keeps it (naming.d), each」
// 「[Fable 5.2] time, so a session that takes another name commits by that one. With no name」
// 「[Fable 5.2] kept, git is told nothing.」
void putAuthorLines(ref ZBuf o, const(char)[] nameAt, const(char)[] did, const(char)[] node) {
    enum prefix = "did:key:";
    auto of = did.length > prefix.length && did[0 .. prefix.length] == prefix ? did[prefix.length .. $] : did;
    __gshared ZBuf email;
    email.reset();
    email.put(of);
    email.put("@");
    email.put(hostOfNode(node));

    o.put(MARK);
    o.put("\n__ground_by=\"$(head -n 1 ");
    putQuoted(o, nameAt);
    o.put(" 2>/dev/null)\"\nif [ -n \"$__ground_by\" ]; then\n");
    o.put("  export GIT_AUTHOR_NAME=\"$__ground_by\" GIT_COMMITTER_NAME=\"$__ground_by\"\n");
    o.put("  export GIT_AUTHOR_EMAIL=");
    putQuoted(o, email.slice());
    o.put(" GIT_COMMITTER_EMAIL=");
    putQuoted(o, email.slice());
    o.put("\nfi\nunset __ground_by\n");
}

// 「[Fable 5.2] The session whose key is kept at keyAt, named at node, is written into the file」
// 「[Fable 5.2] at envAt as who its commits are by: once, beside what other hooks wrote there.」
// 「[Fable 5.2] A harness that hands no file is asked nothing. What was not written is put in why.」
void keepAuthor(const(char)* keyAt, const(char)[] node, const(char)[] envAt, ref ZBuf why) {
    import core.stdc.errno : errno;
    import core.stdc.stdio : fopen, fread, fwrite, fclose;
    import core.stdc.string : strerror;
    import sacred_error : SacredError;
    import signed : keptKey, putDID, putError;

    if (envAt.length == 0 || keyAt is null) return;

    enum NOT = "this session's commits are not by the session: ";
    SacredError unkept;
    scope (exit) unkept.release();
    auto key = keptKey(keyAt, unkept);
    if (!key.held) {
        why.put(NOT);
        putError(why, unkept);
        return;
    }
    __gshared ZBuf did;
    did.reset();
    putDID(did, key.public_);

    // 「[Fable 5.2] The name is kept beside the key, as `name` (naming.d).」
    size_t kl = 0;
    while (keyAt[kl] != 0) kl++;
    if (kl < 3) return;
    __gshared ZBuf nameAt;
    nameAt.reset();
    nameAt.put(keyAt[0 .. kl - 3]);
    nameAt.put("name");

    __gshared ZBuf at;
    at.reset();
    at.put(envAt);

    __gshared char[65536] held = void;
    auto was = fopen(at.ptr(), "r");
    if (was !is null) {
        auto got = fread(held.ptr, 1, held.length, was);
        fclose(was);
        if (indexOf(held[0 .. got], MARK) >= 0) return;
    }

    __gshared ZBuf lines;
    lines.reset();
    putAuthorLines(lines, nameAt.slice(), did.slice(), node);
    auto f = fopen(at.ptr(), "a");
    bool written = false;
    if (f !is null) {
        written = fwrite(lines.ptr(), 1, lines.len, f) == lines.len;
        if (fclose(f) != 0) written = false;
    }
    if (written) return;
    auto said = strerror(errno);
    size_t n = 0;
    while (said[n] != 0) n++;
    why.put(NOT);
    why.put(envAt);
    why.put(" was not written: ");
    why.put(said[0 .. n]);
}
