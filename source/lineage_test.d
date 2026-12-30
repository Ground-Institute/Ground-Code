module lineage_test;

// "maybe i want that session to inherit the name and not you"
// A fork's transcript is the parent's messages copied, uuid for uuid. The one
// holding the parent's last message goes on as the parent; the one that stops
// before it branched.

version (Posix):

import lineage;

enum PARENT = `{"type":"user","uuid":"aaaaaaaa-0000-0000-0000-000000000001"}` ~ "\n"
    ~ `{"type":"assistant","uuid":"aaaaaaaa-0000-0000-0000-000000000002"}` ~ "\n"
    ~ `{"type":"user","uuid":"aaaaaaaa-0000-0000-0000-000000000003","message":"/fork"}` ~ "\n";
// Copied whole, the /fork row with it.
enum GOES_ON = PARENT;
// Copied before the /fork row.
enum BRANCH = `{"type":"user","uuid":"aaaaaaaa-0000-0000-0000-000000000001"}` ~ "\n"
    ~ `{"type":"assistant","uuid":"aaaaaaaa-0000-0000-0000-000000000002"}` ~ "\n";
enum STRANGER = `{"type":"user","uuid":"bbbbbbbb-0000-0000-0000-000000000001"}` ~ "\n";

unittest {
    assert(lastUuid(PARENT) == "aaaaaaaa-0000-0000-0000-000000000003");
    assert(lastUuid(`{"type":"mode"}`).length == 0, "no uuid is none");
}

unittest {
    assert(lineOf(GOES_ON, PARENT) == Line.continues);
    assert(lineOf(BRANCH, PARENT) == Line.branches);
    assert(lineOf(STRANGER, PARENT) == Line.none, "a transcript the parent never held came from elsewhere");
    assert(lineOf("", PARENT) == Line.none);
}

// "yes,"
// A branch is shown by the title Claude Code gives it, past its ⑂: what the
// person asked the fork to do.
unittest {
    enum T = `{"type":"agent-name","agentName":"Granite name setup ⑂ mycelia on k","sessionId":"x"}` ~ "\n"
        ~ `{"type":"user","uuid":"aaaaaaaa-0000-0000-0000-000000000001"}` ~ "\n";
    assert(titleOf(T) == "mycelia on k");
    assert(titleOf(`{"type":"agent-name","agentName":"Slate","sessionId":"x"}`) == "Slate", "a title with no ⑂ is all of it");
    assert(titleOf(`{"type":"user"}`).length == 0);
}

// "i dont thin that ux is good"
// A branch alive in another window cannot be switched to here: Claude Code
// keeps a file for each live session, its pid and its session id.
unittest {
    enum FILE = `{"pid":62251,"sessionId":"fa8a1589-576c-4ecb-84c8-f7d0f357b448","cwd":"/x","kind":"bg"}`;
    assert(pidFor(FILE, "fa8a1589-576c-4ecb-84c8-f7d0f357b448") == 62251);
    assert(pidFor(FILE, "573b42a2-ba1d-41b1-9bf8-52750e6e8cfc") == 0, "another session's file says nothing of this one");
    assert(pidFor(`{"sessionId":"fa8a1589-576c-4ecb-84c8-f7d0f357b448"}`, "fa8a1589-576c-4ecb-84c8-f7d0f357b448") == 0, "no pid is no process");
}

// "if the forked session hasnt been active for a while, i dont want to see this line linger anymore."
// A branch stands as a row while it runs, or while it was written to within
// QUIET seconds; after that it is gone from the row.
unittest {
    enum now = 100_000L;
    assert(shown(true, now - 10 * QUIET, now), "a branch that runs stands");
    assert(shown(false, now - QUIET + 1, now), "one stopped a moment ago stands");
    assert(!shown(false, now - QUIET - 1, now), "one quiet for longer is gone");
    assert(!shown(false, -1, now), "one whose transcript is not there is gone");
}

// "so, if i pdk fork Cumulus, the new session would be eligible to receive Cumulus's messages, even though it's name may not be Cumulus."
// 「[Fable 5.2] A copy made by pdk fork, of a session nobody wrote to for days: where it came from is」
// 「[Fable 5.2] kept, and it takes no key and no name. A stranger came from nowhere here.」
unittest {
    import core.stdc.stdio : fopen, fwrite, fread, fclose;
    import core.stdc.string : strlen;
    import core.sys.posix.stdlib : mkdtemp, setenv, getenv;
    import core.sys.posix.sys.stat : stat, stat_t;
    import errors : mkdir;
    import zbuf : ZBuf;

    char[64] home = 0;
    home[0 .. 22] = "/tmp/ground-lineage-XX";
    home[22 .. 26] = "XXXX";
    assert(mkdtemp(home.ptr) !is null);
    auto was = getenv("HOME");
    setenv("HOME", home.ptr, 1);
    scope (exit) setenv("HOME", was is null ? "/" : was, 1);

    ZBuf at;
    const(char)* under(const(char)[] rest) {
        at.reset();
        at.put(home[0 .. strlen(home.ptr)]);
        at.put(rest);
        return at.ptr();
    }
    void write(const(char)[] rest, const(char)[] text) {
        auto f = fopen(under(rest), "wb");
        assert(f !is null);
        fwrite(text.ptr, 1, text.length, f);
        fclose(f);
    }
    foreach (d; ["/.qntx", "/.qntx/sessions", "/.qntx/sessions/cumulus-id", "/.qntx/sessions/stranger-id", "/t"])
        mkdir(under(d), 448);
    write("/.qntx/sessions/cumulus-id/key", "k");
    write("/.qntx/sessions/cumulus-id/name", "Cumulus\n");
    write("/.qntx/sessions/stranger-id/key", "k");
    write("/t/cumulus-id.jsonl", PARENT);
    write("/t/stranger-id.jsonl", STRANGER);
    write("/t/copy-id.jsonl", BRANCH);
    write("/t/new-id.jsonl", `{"type":"user","uuid":"cccccccc-0000-0000-0000-000000000001"}` ~ "\n");

    ZBuf path, said;
    void starts(const(char)[] rest) { path.reset(); under(rest); path.put(at.slice()); }

    starts("/t/copy-id.jsonl");
    cameFrom("copy-id", path.slice(), said);
    assert(said.slice() == "This session was copied from cumulus-id (Cumulus), and takes a key and name of its own");
    char[64] kept = 0;
    auto f = fopen(under("/.qntx/sessions/copy-id/from"), "rb");
    assert(f !is null, "where it came from is kept");
    auto n = fread(kept.ptr, 1, kept.length, f);
    fclose(f);
    assert(kept[0 .. n] == "cumulus-id\n");
    stat_t st;
    assert(stat(under("/.qntx/sessions/copy-id/key"), &st) != 0, "the key of the one it came from stays there");

    starts("/t/new-id.jsonl");
    cameFrom("new-id", path.slice(), said);
    assert(said.len == 0, "a session of its own came from nowhere");
    assert(stat(under("/.qntx/sessions/new-id/from"), &st) != 0);
}
