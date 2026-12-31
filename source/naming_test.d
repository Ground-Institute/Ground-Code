module naming_test;

// "I WANT A SESSION TO BE ABLE TO GIVE ITSELF AN AVAILABLE NAME, AMONGST ALL PARTICIPANTS IN THE CLUSTER"

version (Posix):

import naming;
import fakenode : node, heardAll, http;
import matcher : indexOf;

enum ADMITTED = http!("200 OK", `{"did":"did:key:z6Mk","token_type":"Signed","expires_in":3600}`);
enum TAKEN = http!("403 Forbidden", `{"why":"not allowed","says":"\"Alder\" is taken: another agent holds it. Ask again with another name."}`);
enum NAMED = http!("200 OK", `{"name":"Alder","did":"did:key:z6Mk"}`);

// A home of the test's own, with ground's key kept in it.
private void testHome(ref char[256] home, ref char[256] key) {
    import core.stdc.stdio : snprintf;
    import core.sys.posix.stdlib : setenv;
    import core.sys.posix.unistd : getpid;
    import sacred_error : SacredError;
    import signed : keepKey;
    snprintf(home.ptr, home.length, "/tmp/ground-names-%d", getpid());
    snprintf(key.ptr, key.length, "/tmp/ground-names-%d/.qntx/key", getpid());
    setenv("HOME", home.ptr, 1);
    SacredError why;
    assert(keepKey(key.ptr, why).held, "ground's key was not kept");
}

// The session's key is admitted by ground's, signed; the name wanted is asked
// for, signed by the session's own key; and that is the name.
unittest {
    // book: naming-1
    char[256] home, key;
    testHome(home, key);
    auto n = node(ADMITTED, NAMED);
    Named named;
    auto at = sessionKeyFile("ses-1");
    assert(at !is null);
    assert(nameSession(n.url, at, "Alder", Giver.user, named) == 1, named.why.slice());
    assert(named.name.slice() == "Alder", named.name.slice());
    assert(named.did.slice().length > "did:key:z".length, named.did.slice());
    auto heard = heardAll(n);
    assert(indexOf(heard, "POST /auth/admit HTTP/1.1") >= 0, heard);
    assert(indexOf(heard, "Content-Type: application/x-www-form-urlencoded") >= 0, heard);
    assert(indexOf(heard, "Authorization: Signed ") >= 0, heard);
    assert(indexOf(heard, "did=did%3Akey%3Az") >= 0, heard);
    assert(indexOf(heard, "&label=Alder") >= 0, heard);
    // "Every person participant,"
    // "has their own network/cluster of named agents"
    // "kept by the same laye, (like `lgi`)"
    // 「[Opus 5.6] The line it lets itself be read by goes with it, signed by the session's own key.」
    assert(indexOf(heard, "&ucan=glhA") >= 0, heard);
    assert(indexOf(heard, "POST /i/name HTTP/1.1") >= 0, heard);
    // "and it needs to be more clear if a session named itself, or if the User gave it that name]"
    assert(indexOf(heard, `{"name":"Alder","given":"user"}`) >= 0, heard);
    char[256] buf;
    assert(keptGiver(sessionKeyFile("ses-1"), buf[]) == "user", keptGiver(sessionKeyFile("ses-1"), buf[]));
    assert(givenAs("user") == "the name the User gave you");
    assert(givenAs("itself") == "a name you took yourself");
    assert(givenAs("harness") == "Claude Code's name for this session");
}

// "the story of Bob being OK with Alice looking at the transcripts of its named Agent: Robert"
// 「[Opus 5.6] laye names two more keys of the person's: each gets a line, and laye is asked once more, with both.」
unittest {
    char[256] home, key;
    testHome(home, key);
    enum BOB = "did:key:z6Mko9hTggMwjSTEaJaPUfE6tqcy2xvU6BnNq3e3o8qVBiyH";
    enum ALSO = http!("200 OK", `{"did":"did:key:z6Mk","admitted_by":"did:key:z6Mk","also":["` ~ BOB ~ `","` ~ BOB ~ `"]}`);
    auto n = node(ALSO, http!("409 Conflict", `{"title":"the key was not admitted"}`), NAMED);
    Named named;
    assert(nameSession(n.url, sessionKeyFile("ses-also"), "Alder", Giver.user, named) == 1, named.why.slice());
    auto heard = heardAll(n);
    size_t lines, asked;
    for (auto rest = heard; ; asked++) {
        auto at = indexOf(rest, "POST /auth/admit ");
        if (at < 0) break;
        rest = rest[at + 1 .. $];
    }
    for (auto rest = heard; ; lines++) {
        auto at = indexOf(rest, "&also=glhA");
        if (at < 0) break;
        rest = rest[at + 1 .. $];
    }
    assert(asked == 2 && lines == 2, heard);
    assert(indexOf(heard, "POST /i/name HTTP/1.1") >= 0, heard);
}

// "nothing you create is a black box"
// 「[Opus 5.6] An answer that breaks off among the keys is said, whole, and is not taken for one that names fewer.」
unittest {
    char[256] home, key;
    testHome(home, key);
    auto n = node(http!("200 OK", `{"did":"did:key:z6Mk","also":["did:key:z6Mko9`));
    Named named;
    assert(nameSession(n.url, sessionKeyFile("ses-broken"), "Alder", Giver.user, named) == -1);
    heardAll(n);
    assert(indexOf(named.why.slice(), `"also":["did:key:z6Mko9`) >= 0, named.why.slice());
}

// A name another agent holds is taken: the session is told, and no other name
// is asked for in its place.
unittest {
    char[256] home, key;
    testHome(home, key);
    auto n = node(ADMITTED, TAKEN);
    Named named;
    assert(nameSession(n.url, sessionKeyFile("ses-taken"), "Alder", Giver.itself, named) == -1);
    heardAll(n);
    assert(indexOf(named.why.slice(), "Alder is taken") >= 0, named.why.slice());
}

// "the name"
// "needs to stick"
// The name the node gave is kept beside the session's key, so the session
// asks for that one again and for no other.
unittest {
    // 「[Opus 5.5] book: naming-2」
    char[256] home, key;
    testHome(home, key);
    auto n = node(ADMITTED, NAMED);
    Named named;
    auto at = sessionKeyFile("ses-kept");
    char[256] buf;
    assert(keptName(at, n.url, buf[]) is null, "a session never named keeps no name");
    assert(nameSession(n.url, at, "Alder", Giver.user, named) == 1, named.why.slice());
    heardAll(n);
    assert(named.why.len == 0, named.why.slice());
    assert(keptName(sessionKeyFile("ses-kept"), n.url, buf[]) == "Alder", keptName(sessionKeyFile("ses-kept"), n.url, buf[]));
    // A name is one node's to give: at another node this session keeps none.
    assert(keptName(sessionKeyFile("ses-kept"), "https://another.node", buf[]) is null, "a name one node gave was asked for at another");
    // "so comms stay online, even when working on a QNTX heavily"
    // 「[Opus 5.5] Names kept at the node before are laye's now: asked at laye's address,」
    // 「[Opus 5.5] the name the node gave still stands, and another node's still does not.」
    assert(keptName(sessionKeyFile("ses-kept"), "https://laye.ground.institute", buf[], n.url) == "Alder", "a name the node gave was lost when names moved to laye");
    assert(keptName(sessionKeyFile("ses-kept"), "https://laye.ground.institute", buf[], "https://another.node") is null, "a name was taken from a node that never gave it");
}

// A node that will not admit the key says so, and no name is asked for.
unittest {
    char[256] home, key;
    testHome(home, key);
    auto n = node(http!("403 Forbidden", `{"error":"only a key the person said yes to admits a session's key"}`));
    Named named;
    assert(nameSession(n.url, sessionKeyFile("ses-2"), "Alder", Giver.itself, named) == -1);
    heardAll(n);
    assert(indexOf(named.why.slice(), "/auth/admit answered 403") >= 0, named.why.slice());
    assert(indexOf(named.why.slice(), "only a key the person said yes to") >= 0, named.why.slice());
}

// 「[Opus 5.6] On a machine nobody signed in on there is no key to be let in by, and so nobody the line would be for.」
// 「[Opus 5.6] The node is asked all the same, and what it answers is what the session reads.」
unittest {
    import core.stdc.stdio : snprintf;
    import core.sys.posix.stdlib : setenv;
    import core.sys.posix.unistd : getpid;
    char[256] home = 0;
    snprintf(home.ptr, home.length, "/tmp/ground-names-nobody-%d", getpid());
    setenv("HOME", home.ptr, 1);
    auto n = node(http!("401 Unauthorized", `{"error":"a key admits a session's key by signing"}`));
    Named named;
    assert(nameSession(n.url, sessionKeyFile("ses-3"), "Alder", Giver.itself, named) == -1);
    auto heard = heardAll(n);
    assert(indexOf(named.why.slice(), "/auth/admit answered 401") >= 0, named.why.slice());
    assert(indexOf(heard, "POST /auth/admit HTTP/1.1") >= 0 && indexOf(heard, "&ucan=") < 0, heard);
}

// The session's key path is its id's, under ~/.qntx/sessions.
unittest {
    char[256] home, key;
    testHome(home, key);
    auto at = sessionKeyFile("abc");
    size_t n = 0;
    while (at[n] != 0) n++;
    assert(indexOf(at[0 .. n], "/.qntx/sessions/abc/key") >= 0, at[0 .. n]);
    assert(sessionKeyFile("a/b") is null, "a slash in an id is no path of ours");
    // `..` would be ~/.qntx/key, the key the person said yes to.
    assert(sessionKeyFile("..") is null, "two dots as an id reach ground's own key");
    assert(sessionKeyFile(".") is null);
    assert(sessionKeyFile("s%") is null);
}

// An answer cut short, with no quote closing the name, names nobody.
unittest {
    char[256] home, key;
    testHome(home, key);
    auto n = node(ADMITTED, http!("200 OK", `{"name":"Ald`));
    Named named;
    assert(nameSession(n.url, sessionKeyFile("ses-cut"), "Alder", Giver.itself, named) == -1);
    heardAll(n);
    assert(indexOf(named.why.slice(), "no whole name") >= 0, named.why.slice());
    char[256] buf;
    assert(keptName(sessionKeyFile("ses-cut"), n.url, buf[]) is null, "half a name was kept");
}

// 「[Opus 5.5] Claude Code keeps a session's record under $CLAUDE_CONFIG_DIR when it is set,」
// 「[Opus 5.5] and under ~/.claude when it is not: the name it gave is read where it is kept.」
unittest {
    import core.stdc.stdio : snprintf, fopen, fputs, fclose;
    import core.sys.posix.stdlib : setenv, unsetenv;
    import db : mkdir;
    import core.sys.posix.unistd : getpid;
    char[256] home, config, dir, file;
    snprintf(home.ptr, home.length, "/tmp/ground-harness-home-%d", getpid());
    snprintf(config.ptr, config.length, "/tmp/ground-harness-config-%d", getpid());
    mkdir(home.ptr, 448);
    mkdir(config.ptr, 448);
    snprintf(dir.ptr, dir.length, "%s/sessions", config.ptr);
    mkdir(dir.ptr, 448);
    snprintf(file.ptr, file.length, "%s/sessions/4242.json", config.ptr);
    auto f = fopen(file.ptr, "w");
    assert(f !is null);
    fputs(`{"pid":4242,"sessionId":"s","name":"Birch"}`, f);
    fclose(f);
    setenv("HOME", home.ptr, 1);
    setenv("CLAUDE_CONFIG_DIR", config.ptr, 1);
    char[64] buf;
    assert(harnessName(4242, buf[]) == "Birch", "the name under CLAUDE_CONFIG_DIR was not read");
    unsetenv("CLAUDE_CONFIG_DIR");
    assert(harnessName(4242, buf[]) is null, "with CLAUDE_CONFIG_DIR unset, ~/.claude is read, and holds none");
}

// "a session needs a name"
// 「[Opus 5.5] Whether the person said the name was asked by reading every row ground」
// 「[Opus 5.5] holds: on k, ground.db is 915 MB on a spinning disk, and `ground name Wren`」
// 「[Opus 5.5] stood over nine minutes in disk sleep (2026-11-28 20:45). A prompt's first」
// 「[Opus 5.5] context is its session, and the predicate with it is one index.」
unittest {
    import db : sqlite3, sqlite3_open, sqlite3_close, applySchema, sqlite3_exec, sqlite3_prepare_v2,
        sqlite3_step, sqlite3_finalize, sqlite3_stmt, sqlite3_column_text, SQLITE_OK, SQLITE_ROW;
    import matcher : contains;
    sqlite3* db;
    assert(sqlite3_open(":memory:\0".ptr, &db) == SQLITE_OK);
    scope (exit) sqlite3_close(db);
    assert(applySchema(db));

    enum plan = "EXPLAIN QUERY PLAN " ~ USER_SAID_SQL;
    sqlite3_stmt* s;
    assert(sqlite3_prepare_v2(db, plan.ptr, -1, &s, null) == SQLITE_OK);
    bool bySession;
    while (sqlite3_step(s) == SQLITE_ROW) {
        auto d = sqlite3_column_text(s, 3);
        size_t n = 0;
        while (d[n] != 0) n++;
        if (contains(d[0 .. n], "idx_attestations_pred_session")) bySession = true;
    }
    sqlite3_finalize(s);
    assert(bySession, "whether the person said a name is found in the session's prompts by index, not by reading every row");

    // 「[Opus 5.5] The prompts are as ground writes them: the session first among the contexts.」
    enum rows = "INSERT INTO attestations (id, subjects, predicates, contexts, actors, timestamp, attributes) VALUES "
        ~ "('p1', '[\"ses-a\"]', '[\"UserPromptSubmit\"]', '[\"session:ses-a\",\"origin:o\"]', '[\"u\"]', '2026-11-28', '{\"session_id\":\"ses-a\",\"prompt\":\"your name is wren\"}'), "
        ~ "('p2', '[\"ses-b\"]', '[\"UserPromptSubmit\"]', '[\"session:ses-b\",\"origin:o\"]', '[\"u\"]', '2026-11-28', '{\"session_id\":\"ses-b\",\"prompt\":\"hello\"}')\0";
    assert(sqlite3_exec(db, rows.ptr, null, null, null) == SQLITE_OK);
    assert(userSaidIn(db, "ses-a", "Wren"), "the name stands in ses-a's prompt");
    assert(!userSaidIn(db, "ses-b", "Wren"), "ses-b's prompts do not say it");
    assert(!userSaidIn(db, "ses-a", "Alder"), "ses-a's prompts do not say Alder");
}

// "I agree that the Name should resolve to it's corresponding last known session id"
// "1 is approved, but it goes for all that ground operates on. Including this chat"
// 「[Opus 5.5] A session the node named says so in a row of its own, which the stream takes」
// 「[Opus 5.5] to the node as it takes every row: the name, the DID it is held by, who gave」
// 「[Opus 5.5] it and at which node, under the session.」
unittest {
    // 「[Opus 5.5] book: naming-streams-the-name」
    import db : sqlite3, sqlite3_open, sqlite3_close, applySchema, SQLITE_OK;
    import stream : claimStream, nextClaimed, Claimed;
    sqlite3* db;
    assert(sqlite3_open(":memory:\0".ptr, &db) == SQLITE_OK);
    scope (exit) sqlite3_close(db);
    assert(applySchema(db));

    assert(attestNamed(db, "ses-n", "/tmp", "Maria", "did:key:z6MkMaria", Giver.user, "https://api.k.sbvh.nl",
        "2026-12-09T10:00:00Z", 41));
    assert(claimStream(db, 7, 10) == 1, "the name goes to the node like every row");
    __gshared Claimed c;
    assert(nextClaimed(db, 7, 0, c));
    auto body_ = c.body_.slice();
    assert(indexOf(body_, `"predicates":["Named"]`) >= 0, body_);
    assert(indexOf(body_, `"contexts":["session:ses-n"`) >= 0, body_);
    assert(indexOf(body_, `"name":"Maria"`) >= 0, body_);
    assert(indexOf(body_, `"did":"did:key:z6MkMaria"`) >= 0, body_);
    assert(indexOf(body_, `"given":"user"`) >= 0, body_);
    assert(indexOf(body_, `"node":"https://api.k.sbvh.nl"`) >= 0, body_);

    // 「[Opus 5.5] A name is what the node said it is: a quote in it stays inside its string.」
    assert(attestNamed(db, "ses-q", "/tmp", `Ma"ria`, "did:key:z6MkQ", Giver.itself, "https://n", "2026-12-09T10:00:01Z", 42));
    assert(claimStream(db, 7, 10) == 1);
    assert(nextClaimed(db, 7, c.rowid, c));
    assert(indexOf(c.body_.slice(), `"name":"Ma\"ria"`) >= 0, c.body_.slice());
}

// "the story of trusting Robert's historical record"
// 「[Opus 5.6] Whose a session is, its agent says itself: the session's own key signs that it is its, and whoever」
// 「[Opus 5.6] reads the Named row checks it with the did and the session_id standing in that row.」
unittest {
    import db : sqlite3, sqlite3_open, sqlite3_close, applySchema, SQLITE_OK;
    import dq.sign : crypto_sign_verify_detached;
    import fingerprint : putBase64;
    import sacred_error : SacredError;
    import signed : keepKey, putDID;
    import stream : claimStream, nextClaimed, Claimed;
    import zbuf : ZBuf;
    char[256] home, ground;
    testHome(home, ground);
    SacredError why;
    scope (exit) why.release();
    auto key = keepKey(sessionKeyFile("ses-mine"), why);
    assert(key.held);

    ubyte[64] signature;
    assert(signSessionIsMine(signature, "ses-mine", why));
    bool holds(const(char)[] said) {
        return crypto_sign_verify_detached(signature.ptr, cast(const(ubyte)*) said.ptr, said.length, key.public_.ptr) == 0;
    }
    assert(holds("this session is mine: ses-mine"));
    assert(!holds("this session is mine: ses-other"), "one session's signature stood for another");

    // 「[Opus 5.6] It goes to the node in the row, beside the did it is checked with.」
    ZBuf did, text, field;
    putDID(did, key.public_);
    putBase64(text, signature[]);
    field.put(`"signed":"`);
    field.put(text.slice());
    field.put(`"`);
    sqlite3* db;
    assert(sqlite3_open(":memory:\0".ptr, &db) == SQLITE_OK);
    scope (exit) sqlite3_close(db);
    assert(applySchema(db));
    assert(attestNamed(db, "ses-mine", "/tmp", "Robert", did.slice(), Giver.user, "https://n", "2026-12-31T20:00:00Z", 43, text.slice()));
    assert(claimStream(db, 7, 10) == 1);
    __gshared Claimed c;
    assert(nextClaimed(db, 7, 0, c));
    assert(indexOf(c.body_.slice(), field.slice()) >= 0, c.body_.slice());
    assert(indexOf(c.body_.slice(), did.slice()) >= 0, c.body_.slice());

    // 「[Opus 5.6] Unsigned, the row stands as before, and carries no empty signature.」
    assert(attestNamed(db, "ses-bare", "/tmp", "Robert", did.slice(), Giver.user, "https://n", "2026-12-31T20:00:01Z", 44));
    assert(claimStream(db, 7, 10) == 1);
    assert(nextClaimed(db, 7, c.rowid, c));
    assert(indexOf(c.body_.slice(), `"signed"`) < 0, c.body_.slice());
}

// 「[Opus 5.6] A session with no key kept signs nothing, and it is said why; no key is made for it here.」
unittest {
    import sacred_error : SacredError;
    import signed : keptKey;
    char[256] home, ground;
    testHome(home, ground);
    SacredError why;
    scope (exit) why.release();
    ubyte[64] signature;
    assert(!signSessionIsMine(signature, "ses-keyless", why));
    assert(why.made);
    assert(!keptKey(sessionKeyFile("ses-keyless"), why).held, "a key was made for a session that had none");
}

// "yes, i want to reach any agent from anywhere"
// 「[Opus 5.6] On t, 2026-12-20, five sessions started where nothing named a node. None got a key, and nothing said so.」
unittest {
    import zbuf : ZBuf;
    ZBuf o;
    putKeyless(o, "", "/h/.local/share/ground/nodes.pbt");
    assert(o.slice() == "This session has no key and no name, so nothing sent to it arrives: "
        ~ "no node is named, by ground's controls or in /h/.local/share/ground/nodes.pbt", o.slice());

    // 「[Opus 5.6] A nodes.pbt that does not read is why, in its own words.」
    o.reset();
    putKeyless(o, "nodes.pbt line 3: only qntx blocks name nodes here", "/h/nodes.pbt");
    assert(o.slice() == "This session has no key and no name, so nothing sent to it arrives: "
        ~ "nodes.pbt line 3: only qntx blocks name nodes here", o.slice());
}
