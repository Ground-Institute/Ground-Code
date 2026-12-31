module naming;

// "assign yourself a name using signa:i sigil:name if available otherwise retry"
// "I WANT TO MAKE EVERY SESSION BE ABLE TO NAME ITSELF"
// "I WANT A SESSION TO BE ABLE TO GIVE ITSELF AN AVAILABLE NAME, AMONGST ALL PARTICIPANTS IN THE CLUSTER"
// "SO, ONE ALDER"
// "ONE SLATE"
//
// A session has a key of its own, made where it starts and kept in
// ~/.qntx/sessions/<session id>/key. The key the person said yes to, ~/.qntx/key,
// admits it at the node (QNTX /auth/admit, ADR-059), and the session names
// itself with `i name`, signing as itself. A name another agent holds is taken,
// and the session asks for another. What a name is, the node says.

import zbuf : ZBuf;
import code.reply : Reply, putEscaped;
import signed : Key;
import sacred_error : SacredError;

enum BOOK_COMMAND = q"EOS
# the session this ground runs in takes a name at its node, by its own key;
# a name another agent holds is refused, and so is what the node holds to be no name:
ground name Alder

# the Authorization line for one request to a node, signed by ~/.qntx/key,
# for curl -H "$(ground sign <url>)" <url>:
ground sign https://api.q.sbvh.nl/n/l/api/plugins
EOS";

// What a session came to be called, by what DID; or why it was not.
struct Named {
    ZBuf name;
    ZBuf did;
    ZBuf why;
}

// "and it needs to be more clear if a session named itself, or if the User gave it that name]"
// Who gave a session its name: the person, when the name stands in their own
// words to the session; the session itself, when it asked for a name nobody
// said to it; or its harness, when it is what Claude Code calls the session.
enum Giver : string { user = "user", itself = "itself", harness = "harness" }

// The words a session is told its name's giver in.
const(char)[] givenAs(const(char)[] giver) {
    if (giver == Giver.user) return "the name the User gave you";
    if (giver == Giver.harness) return "Claude Code's name for this session";
    if (giver == Giver.itself) return "a name you took yourself";
    return "";
}

// "yes, i want to reach any agent from anywhere"
// 「[Opus 5.6] A session gets its key where it is named, and is named at a node. With none known it has neither,」
// 「[Opus 5.6] and says so where it starts: why is what nodes.pbt was refused for, empty where nothing names one.」
void putKeyless(ref ZBuf o, const(char)[] why, const(char)[] nodesAt) {
    o.put("This session has no key and no name, so nothing sent to it arrives: ");
    if (why.length > 0) { o.put(why); return; }
    o.put("no node is named, by ground's controls or in ");
    o.put(nodesAt);
}

// Whether the person said this name to the session: it stands in a prompt of
// theirs, as ground wrote each one down.
bool userSaid(const(char)[] sessionId, const(char)[] name) {
    import db : openDb, sqlite3_close;
    auto db = openDb();
    if (db is null) return false;
    scope (exit) sqlite3_close(db);
    return userSaidIn(db, sessionId, name);
}

// 「[Opus 5.5] A prompt's first context is its session (session:<id>), and the two are」
// 「[Opus 5.5] idx_attestations_pred_session: the session's prompts are read, not every row.」
enum USER_SAID_SQL = "SELECT 1 FROM attestations WHERE json_extract(predicates, '$[0]') = 'UserPromptSubmit' AND json_extract(contexts, '$[0]') = 'session:' || ?1 AND instr(lower(json_extract(attributes, '$.prompt')), lower(?2)) > 0 LIMIT 1\0";

// 「[Opus 5.5] userSaid, asked of a store already open.」
bool userSaidIn(T)(T* db, const(char)[] sessionId, const(char)[] name) {
    import db : sqlite3_stmt, sqlite3_prepare_v2, sqlite3_step, sqlite3_finalize,
        sqlite3_bind_text, SQLITE_OK, SQLITE_ROW, SQLITE_TRANSIENT;
    sqlite3_stmt* stmt;
    if (sqlite3_prepare_v2(db, USER_SAID_SQL.ptr, -1, &stmt, null) != SQLITE_OK) return false;
    scope (exit) sqlite3_finalize(stmt);
    sqlite3_bind_text(stmt, 1, sessionId.ptr, cast(int) sessionId.length, SQLITE_TRANSIENT);
    sqlite3_bind_text(stmt, 2, name.ptr, cast(int) name.length, SQLITE_TRANSIENT);
    return sqlite3_step(stmt) == SQLITE_ROW;
}

// Where a session's key is kept: ~/.qntx/sessions/<session id>/key. Null when
// there is no home, no id, or the id is no file name.
const(char)* sessionKeyFile(const(char)[] sessionId) {
    import core.stdc.stdlib : getenv;
    __gshared ZBuf path;
    path.reset();
    auto home = getenv("HOME\0".ptr);
    if (home is null || sessionId.length == 0) return null;
    // An id is a file name of its own: letters, digits, a dash, an underscore.
    // A dot would make `..` one, and that is ground's own key.
    foreach (c; sessionId) {
        if (!((c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') || (c >= '0' && c <= '9') || c == '-' || c == '_')) return null;
    }
    size_t n = 0;
    while (home[n] != 0) n++;
    path.put(home[0 .. n]);
    path.put("/.qntx/sessions/");
    path.put(sessionId);
    path.put("/key");
    return path.ptr();
}

// "the name"
// "needs to stick"
// Where the name the node gave is kept: beside the key, as `name`.
private const(char)* nameFile(const(char)* keyAt) {
    __gshared ZBuf path;
    path.reset();
    if (keyAt is null) return null;
    size_t n = 0;
    while (keyAt[n] != 0) n++;
    if (n < 3) return null;
    path.put(keyAt[0 .. n - 3]);
    path.put("name");
    return path.ptr();
}

// Who gave the name kept beside the key at keyAt, as its third line says.
// Empty when none is kept or none is said.
const(char)[] keptGiver(const(char)* keyAt, char[] buf) {
    import core.stdc.stdio : fopen, fread, fclose;
    auto at = nameFile(keyAt);
    if (at is null) return "";
    auto f = fopen(at, "r");
    if (f is null) return "";
    auto got = fread(buf.ptr, 1, buf.length, f);
    fclose(f);
    size_t line = 0, start = 0;
    foreach (i; 0 .. got) {
        if (buf[i] != '\n') continue;
        if (line == 2) return buf[start .. i];
        line++;
        start = i + 1;
    }
    return "";
}

// The name kept beside the key at keyAt, given at node. Null when none is
// kept, or the one kept was another node's: a name is one node's to give.
// 「[Opus 5.5] A name given at before counts as node's too: what q's laye named was」
// 「[Opus 5.5] brought whole to laye's own address, where names are kept now.」
const(char)[] keptName(const(char)* keyAt, const(char)[] node, char[] buf, const(char)[] before = null) {
    import core.stdc.stdio : fopen, fread, fclose;
    auto at = nameFile(keyAt);
    if (at is null) return null;
    auto f = fopen(at, "r");
    if (f is null) return null;
    auto got = fread(buf.ptr, 1, buf.length, f);
    fclose(f);
    // The name on the first line, its node on the second.
    size_t line = 0;
    while (line < got && buf[line] != '\n') line++;
    if (line == 0 || line >= got) return null;
    auto rest = buf[line + 1 .. got];
    size_t end = 0;
    while (end < rest.length && rest[end] != '\n') end++;
    if (rest[0 .. end] != node && (before.length == 0 || rest[0 .. end] != before)) return null;
    return buf[0 .. line];
}

// name, as node gave it, kept beside the key at keyAt: written apart and put
// in place whole, so what was kept before stands until this is. What went
// wrong is put in why.
private void keepName(const(char)* keyAt, const(char)[] name, const(char)[] node, const(char)[] giver, ref ZBuf why) {
    import core.stdc.stdio : fopen, fwrite, fclose, rename, remove;
    import core.stdc.errno : errno;
    import core.stdc.string : strerror;
    auto at = nameFile(keyAt);
    __gshared ZBuf fresh;
    fresh.reset();
    bool kept = false;
    if (at !is null) {
        size_t n = 0;
        while (at[n] != 0) n++;
        fresh.put(at[0 .. n]);
        fresh.put(".new");
        auto f = fopen(fresh.ptr(), "w");
        if (f !is null) {
            kept = fwrite(name.ptr, 1, name.length, f) == name.length
                && fwrite("\n".ptr, 1, 1, f) == 1
                && fwrite(node.ptr, 1, node.length, f) == node.length
                && fwrite("\n".ptr, 1, 1, f) == 1
                && fwrite(giver.ptr, 1, giver.length, f) == giver.length
                && fwrite("\n".ptr, 1, 1, f) == 1;
            if (fclose(f) != 0) kept = false;
            if (kept) kept = rename(fresh.ptr(), at) == 0;
            if (!kept) remove(fresh.ptr());
        }
    }
    if (kept) return;
    auto said = strerror(errno);
    size_t n = 0;
    while (said[n] != 0) n++;
    why.put("the node gave the name ");
    why.put(name);
    why.put(", and it was not kept beside the session's key: ");
    why.put(said[0 .. n]);
}

// "the story of trusting Robert's historical record"
// 「[Opus 5.6] Whose a session is, its agent says itself: the session's own key signs these words and the」
// 「[Opus 5.6] session's id. The words come first, so the signature stands for nothing else that key signs.」
enum SESSION_IS_MINE = "this session is mine: ";

// 「[Opus 5.6] False, and why says so, where the session's key is not held or did not sign.」
bool signSessionIsMine(ref ubyte[64] signature, const(char)[] sessionId, ref SacredError why) {
    import dq.sign : crypto_sign_detached;
    import signed : keptKey, not;
    auto key = keptKey(sessionKeyFile(sessionId), why);
    if (!key.held) return false;
    ZBuf said;
    said.put(SESSION_IS_MINE);
    said.put(sessionId);
    auto over = cast(const(ubyte)[]) said.slice();
    if (crypto_sign_detached(signature.ptr, null, over.ptr, over.length, key.key.secret.ptr) != 0)
        return not(why, "the session was not signed for by its agent", "crypto_sign_detached failed");
    return true;
}

// "I agree that the Name should resolve to it's corresponding last known session id"
// "1 is approved, but it goes for all that ground operates on. Including this chat"
//
// 「[Opus 5.5] A session the node named says so in a row of its own, Named, under the」
// 「[Opus 5.5] session: the name, the DID it is held by, who gave it and at which node. The」
// 「[Opus 5.5] stream takes it to the node with every other row, so the node that holds a」
// 「[Opus 5.5] session's record finds the session a name was last given to. True when the」
// 「[Opus 5.5] row is in the store.」
// 「[Opus 5.6] mine is signSessionIsMine's signature in base64, checked with the did beside it; none, and the row has none.」
bool attestNamed(T)(T* db, const(char)[] sessionId, const(char)[] cwd, const(char)[] name, const(char)[] did,
        const(char)[] giver, const(char)[] node, const(char)[] ts, int pid, const(char)[] mine = null) {
    import db : attestEventAt;
    Reply payload;
    scope (exit) payload.dispose();
    payload.add(`{"session_id":"`);
    putEscaped(payload, sessionId);
    payload.add(`","name":"`);
    putEscaped(payload, name);
    payload.add(`","did":"`);
    putEscaped(payload, did);
    payload.add(`","given":"`);
    putEscaped(payload, giver);
    payload.add(`","node":"`);
    putEscaped(payload, node);
    if (mine.length > 0) {
        payload.add(`","signed":"`);
        putEscaped(payload, mine);
    }
    payload.add(`"}`);
    return attestEventAt(db, "Named", cwd, sessionId, payload.slice(), ts, pid);
}

// 「[Opus 5.5] The same, written now into ground's store; what went wrong is put in why.」
void attestNamedNow(const(char)[] sessionId, const(char)[] cwd, ref Named named, const(char)[] giver, const(char)[] node) {
    import db : openDb, sqlite3_close, formatTimestamp;
    import core.sys.posix.unistd : getpid;
    import fingerprint : putBase64;
    import signed : putError;
    ZBuf mine;
    {
        SacredError unsigned;
        scope (exit) unsigned.release();
        ubyte[64] signature;
        if (signSessionIsMine(signature, sessionId, unsigned)) putBase64(mine, signature[]);
        else putError(named.why, unsigned);
    }
    auto db = openDb();
    if (db is null) {
        named.why.put("the name was not written down for the node: ground's store did not open");
        return;
    }
    scope (exit) sqlite3_close(db);
    if (!attestNamed(db, sessionId, cwd, named.name.slice(), named.did.slice(), giver, node, formatTimestamp(), getpid(), mine.slice()))
        named.why.put("the name was not written down for the node: ground's store refused the row");
}

// application/x-www-form-urlencoded, as code/login.d writes a form.
private void putForm(ref Reply r, const(char)[] s) {
    enum hex = "0123456789ABCDEF";
    foreach (c; s) {
        if ((c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') || (c >= '0' && c <= '9') || c == '-' || c == '.' || c == '_' || c == '~') {
            char[1] one = [c];
            r.add(one[]);
        } else if (c == ' ') r.add("+");
        else {
            char[3] e = ['%', hex[(c >> 4) & 0xf], hex[c & 0xf]];
            r.add(e[]);
        }
    }
}

// 「[Opus 5.6] For each key laye's answer names under "also", the agent's first line for it, as the form carries it.」
private bool putAlso(ref Reply form, ref const Key agent, const(char)[] answer, ref SacredError why) {
    import firstline : putFirstLine;
    import matcher : indexOf;
    import signed : not;
    enum NAMED = `"also":[`;
    auto at = indexOf(answer, NAMED);
    if (at < 0) return true;
    auto rest = answer[at + NAMED.length .. $];
    while (rest.length > 0 && rest[0] == '"') {
        rest = rest[1 .. $];
        auto end = indexOf(rest, `"`);
        if (end < 0) break;
        ZBuf line;
        if (!putFirstLine(line, agent, rest[0 .. end], why)) return false;
        form.add("&also=");
        putForm(form, line.slice());
        rest = rest[end + 1 .. $];
        if (rest.length > 0 && rest[0] == ',') rest = rest[1 .. $];
    }
    if (rest.length > 0 && rest[0] == ']') return true;
    return not(why, "the keys laye names for the agent's first line do not read", answer);
}

// What a request to the node came to, when it did not come to a yes.
private void putStatus(ref ZBuf why, const(char)[] url, int status, int code, const(char)[] said, const(char)[] body_) {
    why.put(url);
    if (status > 0) {
        why.put(" answered ");
        why.putUint(status);
        why.put(": ");
        why.put(body_);
    } else {
        why.put(" was not reached: ");
        why.put(said);
        why.put(" (libcurl ");
        why.putUint(code);
        why.put(")");
    }
}

// The session's key, admitted by ground's at node; then the session named at
// node as wanted. 1 named; -1 not, and why says.
int nameSession(const(char)[] node, const(char)* keyAt, const(char)[] wanted, const(char)[] giver, ref Named out_) {
    import sacred_error : SacredError;
    import signed : keepKey, keptKey, keyFile, putDID, putError;
    import firstline : putFirstLine;
    import http : httpPostInto, ToNode;
    import parse : extractJsonString;
    import matcher : indexOf;

    out_.name.reset();
    out_.did.reset();
    out_.why.reset();
    if (keyAt is null) {
        out_.why.put("no place for a session's key: no HOME, or no session id");
        return -1;
    }
    SacredError unkept;
    scope (exit) unkept.release();
    auto key = keepKey(keyAt, unkept);
    if (!key.held) {
        putError(out_.why, unkept);
        return -1;
    }
    putDID(out_.did, key.public_);

    __gshared ZBuf url;
    __gshared char[8192] reply;

    // The key the person said yes to admits this one. Already held is admitted.
    // 「[Opus 5.6] The line that lets it read this one goes with it: kept where this one was admitted before, too.」
    {
        ZBuf person, line;
        Reply also;
        scope (exit) also.dispose();
        auto letsIn = keptKey(keyFile(), unkept);
        if (letsIn.held) {
            putDID(person, letsIn.public_);
            if (!putFirstLine(line, key, person.slice(), unkept)) {
                putError(out_.why, unkept);
                return -1;
            }
        }
        url.reset();
        url.put(node);
        url.put("/auth/admit");
        foreach (again; 0 .. 2) {
            Reply form;
            scope (exit) form.dispose();
            form.add("did=");
            putForm(form, out_.did.slice());
            form.add("&label=");
            putForm(form, wanted);
            // 「[Opus 5.6] Where nobody signed in there is no key it would be for: the node says so, asked unsigned.」
            if (line.len > 0) {
                form.add("&ucan=");
                putForm(form, line.slice());
            }
            form.add(also.slice());
            auto r = httpPostInto(url.slice(), form.slice(), ToNode(), reply[], 2, "application/x-www-form-urlencoded");
            if (r.status != 200 && r.status != 409) {
                putStatus(out_.why, url.slice(), r.status, r.code, r.why(), reply[0 .. r.len]);
                return -1;
            }
            // "the story of Bob being OK with Alice looking at the transcripts of its named Agent: Robert"
            // 「[Opus 5.6] A person has more keys than their machine's. laye names those it has no line for yet」
            // 「[Opus 5.6] (cflaye/src/said.rs), and each gets one: asked once more, with them.」
            if (again || !letsIn.held) break;
            if (!putAlso(also, key, reply[0 .. r.len], unkept)) {
                putError(out_.why, unkept);
                return -1;
            }
            if (also.slice().length == 0) break;
        }
    }

    // The name wanted.
    url.reset();
    url.put(node);
    url.put("/i/name");
    Reply body_;
    scope (exit) body_.dispose();
    body_.add(`{"name":"`);
    putEscaped(body_, wanted);
    if (giver.length > 0) {
        body_.add(`","given":"`);
        putEscaped(body_, giver);
    }
    body_.add(`"}`);
    auto r = httpPostInto(url.slice(), body_.slice(), ToNode(keyAt), reply[], 2);
    auto answer = reply[0 .. r.len];
    if (r.status == 403 && indexOf(answer, "is taken") >= 0) {
        out_.why.put(wanted);
        out_.why.put(" is taken: another agent holds it");
        return -1;
    }
    if (r.status != 200) {
        putStatus(out_.why, url.slice(), r.status, r.code, r.why(), answer);
        return -1;
    }
    char[256] nameBuf;
    auto name = extractJsonString(answer, `"name"`, nameBuf.ptr, nameBuf.length);
    // The whole name, closed by its quote: an answer cut short, or a name
    // longer than is read here, is no name.
    __gshared ZBuf whole;
    whole.reset();
    if (name !is null) {
        whole.put(`"`);
        whole.put(name);
        whole.put(`"`);
    }
    if (name is null || name.length + 1 >= nameBuf.length || indexOf(answer, whole.slice()) < 0) {
        out_.why.put("the node named this session, and its answer carries no whole name: ");
        out_.why.put(answer);
        return -1;
    }
    out_.name.put(name);
    keepName(keyAt, name, node, giver, out_.why);
    return 1;
}

// 「[Fable 5.2] What Claude Code keeps of the session whose process is pid, as it stands:」
// 「[Opus 5.5] $CLAUDE_CONFIG_DIR/sessions/<pid>.json, else ~/.claude/sessions/<pid>.json,」
// 「[Opus 5.5] where Claude Code keeps it. Null when there is none.」
const(char)[] harnessFile(int pid, char[] into) {
    import core.stdc.stdlib : getenv;
    import core.stdc.stdio : fopen, fread, fclose;
    auto base = getenv("CLAUDE_CONFIG_DIR\0".ptr);
    const(char)[] tail = "/sessions/";
    if (base is null || base[0] == 0) {
        base = getenv("HOME\0".ptr);
        tail = "/.claude/sessions/";
    }
    if (base is null) return null;
    size_t n = 0;
    while (base[n] != 0) n++;
    __gshared ZBuf path;
    path.reset();
    path.put(base[0 .. n]);
    path.put(tail);
    path.putUint(cast(ulong) pid);
    path.put(".json");
    auto f = fopen(path.ptr(), "r");
    if (f is null) return null;
    auto got = fread(into.ptr, 1, into.length, f);
    fclose(f);
    return into[0 .. got];
}

// What Claude Code calls the session whose process is pid: `name` in that file.
const(char)[] harnessName(int pid, char[] buf) {
    import parse : extractJsonString;
    __gshared char[8192] json;
    auto kept = harnessFile(pid, json[]);
    return kept is null ? null : extractJsonString(kept, `"name"`, buf.ptr, buf.length);
}

// ground name <name>: the session this ground runs in names itself, at the
// node it is signed in to. Its key is kept by its CLAUDE_CODE_SESSION_ID.
int handleName(int argc, const(char)** argv) {
    import core.stdc.stdio : stdout, stderr, fputs;
    import core.stdc.stdlib : getenv;
    import hookrun : argLen;
    import nodeconfig : nodeHere;
    if (argc < 3) {
        fputs("ground name <name>: the session names itself at its node\n", stderr);
        return 2;
    }
    auto wanted = argv[2][0 .. argLen(argv[2])];
    auto sid = getenv("CLAUDE_CODE_SESSION_ID\0".ptr);
    if (sid is null) {
        fputs("ground name: CLAUDE_CODE_SESSION_ID is not set, so this is no session's\n", stderr);
        return 1;
    }
    size_t n = 0;
    while (sid[n] != 0) n++;
    auto here = nodeHere();
    if (here.saidAt.length == 0) {
        fputs("ground name: ", stderr);
        fputs(here.why().length > 0 ? here.said.ptr() : "no node to be named at\0".ptr, stderr);
        fputs("\n", stderr);
        return 1;
    }
    __gshared Named named;
    auto giver = userSaid(sid[0 .. n], wanted) ? cast(const(char)[]) Giver.user : cast(const(char)[]) Giver.itself;
    if (nameSession(here.saidAt, sessionKeyFile(sid[0 .. n]), wanted, giver, named) != 1) {
        fputs("ground name: ", stderr);
        fputs(named.why.ptr(), stderr);
        fputs("\n", stderr);
        return 1;
    }
    {
        import core.sys.posix.unistd : getcwd;
        char[4096] cwdBuf;
        auto at = getcwd(cwdBuf.ptr, cwdBuf.length);
        size_t c = 0;
        if (at !is null) while (cwdBuf[c] != 0) c++;
        attestNamedNow(sid[0 .. n], cwdBuf[0 .. c], named, giver, here.saidAt);
    }
    if (named.why.len > 0) {
        fputs("ground name: ", stderr);
        fputs(named.why.ptr(), stderr);
        fputs("\n", stderr);
        return 1;
    }
    __gshared ZBuf line;
    line.put("You are ");
    line.put(named.name.slice());
    line.put(", ");
    line.put(givenAs(giver));
    line.put(" (");
    line.put(named.did.slice());
    line.put(") at ");
    line.put(here.saidAt);
    line.put("\n");
    fputs(line.ptr(), stdout);
    return 0;
}

// ground sign <url>: the Authorization line a request to url goes with, signed
// by ~/.qntx/key for that one request, on stdout; for curl -H "$(ground sign
// <url>)". The signature is spent once at the node and lasts a minute; the key
// never leaves the file.
int handleSign(int argc, const(char)** argv) {
    import core.stdc.stdio : stdout, stderr, fputs, fwrite;
    import hookrun : argLen;
    import sacred_error : SacredError;
    import signed : authLine, putError;
    if (argc < 3) {
        fputs("ground sign <url>: the Authorization line for one request to url\n", stderr);
        return 2;
    }
    auto url = argv[2][0 .. argLen(argv[2])];
    __gshared ZBuf line;
    SacredError unsigned;
    scope (exit) unsigned.release();
    if (!authLine(line, url, "", true, unsigned)) {
        static struct Err {
            void put(const(char)[] s) { fwrite(s.ptr, 1, s.length, stderr); }
        }
        Err err;
        fputs("ground sign: ", stderr);
        putError(err, unsigned);
        fputs("\n", stderr);
        return 1;
    }
    fputs(line.ptr(), stdout);
    fputs("\n", stdout);
    return 0;
}
