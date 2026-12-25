module stream_turn_test;

// "its really important the stream ground produces stops hammering the box"
// 「[Opus 5.6] On l on 2026-12-25, 45 skies each sent for themselves: 4498 lines went to q in 1637 posts」
// 「[Opus 5.6] from 10:00 to 11:00 UTC, and an outage was asked after by each sky on its own.」

import stream : streamTurn, Turn, Pass;
import db : sqlite3, storeDir, mkdirP;
import zbuf : ZBuf;

private enum SKIES = 45;
private enum WAKES = 5; // 「[Opus 5.6] sky.d's PASS_SEC」

// 「[Opus 5.6] The node and the store, as counts: lines that wait, posts it was sent, whether it is away.」
private __gshared long waiting, posts, landed;
private __gshared bool away;

private Pass counted(sqlite3*, const(char)[], long, long, long take, ref long posted) {
    Pass p;
    p.ok = true;
    auto claimed = waiting < take ? waiting : take;
    if (claimed == 0) return p;
    p.sent = true;
    posts++;
    if (away) {
        p.ok = false;
        p.status = 502;
        return p;
    }
    waiting -= claimed;
    landed += claimed;
    posted += claimed;
    p.grow = claimed == take;
    return p;
}

private void fresh() {
    import core.stdc.stdio : remove;
    __gshared ZBuf at;
    at.reset();
    at.put(storeDir());
    mkdirP(at.slice());
    at.put("/stream-turn");
    remove(at.ptr());
    waiting = posts = landed = 0;
    away = false;
}

// 「[Opus 5.6] Every sky that wakes in this second, each with what it alone remembers.」
private void second(Turn[] skies, long now) {
    foreach (i, ref turn; skies) {
        if ((now + i) % WAKES != 0) continue;
        long posted;
        Pass pass;
        cast(void) streamTurn!counted(null, "http://node", 1000 + i, now, turn, posted, pass);
    }
}

unittest {
    // 「[Opus 5.6] An hour of lines, in bursts as sessions write them.」
    fresh();
    Turn[SKIES] skies;
    enum START = 1_800_000_000L;
    long written;
    uint seed = 1;
    foreach (s; 0 .. 3600) {
        seed = seed * 1_103_515_245 + 12_345;
        auto burst = (seed >> 16) % 4 == 0 ? (seed >> 18) % 10 : 0;
        written += burst;
        waiting += burst;
        second(skies[], START + s);
    }
    foreach (s; 3600 .. 3660) second(skies[], START + s);
    assert(waiting == 0 && landed == written, "every line landed");
    assert(posts <= 3600 / 5 + 1, "one sky sends at a time, every 5 s");
}

unittest {
    // 「[Opus 5.6] Ten minutes the node is away: one wait, 60 s doubling to 300, held by all the skies.」
    fresh();
    Turn[SKIES] skies;
    enum START = 1_800_000_000L;
    waiting = 400;
    away = true;
    foreach (s; 0 .. 600) second(skies[], START + s);
    assert(waiting == 400, "nothing is lost while it is away");
    assert(posts <= 4, "the node is asked once a wait, not once a sky");

    // 「[Opus 5.6] Back again, the lines land without a sky having to start over.」
    away = false;
    foreach (s; 600 .. 1200) second(skies[], START + s);
    assert(waiting == 0, "what waited lands when the node is back");
}

unittest {
    // 「[Opus 5.6] A turn as it is kept, and what is not one: that is due, so no line waits on a torn file.」
    import stream : turnOf, turnDue;
    auto t = turnOf("1800000005 8 0\n");
    assert(t.next == 1_800_000_005 && t.pace.take == 8 && t.pace.wait == 0);
    assert(!turnDue(t, 1_800_000_004) && turnDue(t, 1_800_000_005));
    foreach (torn; ["", "18000", "1800000005 8", "1800000005 8 0", "1800000005 0 0\n", "1800000005 999 0\n",
                    "1800000005 8 0\nx", "99999999999999999999999 8 0\n"]) {
        auto u = turnOf(torn);
        assert(u.next == 0 && u.pace.take == 1 && turnDue(u, 1), torn);
    }
    // 「[Opus 5.6] A clock set back an hour leaves no sky waiting an hour.」
    assert(turnDue(t, 1_800_000_005 - 3600));
}

unittest {
    // 「[Opus 5.6] While one sky is sending, another sends nothing.」
    import core.sys.posix.fcntl : open, O_CREAT, O_RDWR;
    import core.sys.posix.unistd : close;
    fresh();
    waiting = 3;
    __gshared ZBuf at;
    at.reset();
    at.put(storeDir());
    at.put("/stream-turn");
    auto held = open(at.ptr(), O_CREAT | O_RDWR, 420);
    assert(held >= 0 && flock(held, 2) == 0);
    Turn turn;
    long posted;
    Pass pass;
    assert(!streamTurn!counted(null, "http://node", 1, 1_800_000_000, turn, posted, pass) && posts == 0);
    close(held);
    assert(streamTurn!counted(null, "http://node", 1, 1_800_000_000, turn, posted, pass) && posts == 1);
}

// 「[Opus 5.6] The rows a post carried, in the order it carried them, claimed and landed as a sky's are.」
private __gshared long[64] carried;
private __gshared size_t carriedLen;

private Pass carrying(sqlite3* db, const(char)[], long pid, long now, long take, ref long posted) {
    import stream : claimStream, nextClaimed, rowResolved, claimReleased, Claimed;
    Pass p;
    p.ok = true;
    auto claimed = claimStream(db, pid, take);
    if (claimed == 0) return p;
    p.sent = true;
    posts++;
    if (away) {
        claimReleased(db, pid);
        p.ok = false;
        p.status = 502;
        return p;
    }
    __gshared Claimed c;
    long after = 0;
    while (nextClaimed(db, pid, after, c)) {
        after = c.rowid;
        carried[carriedLen++] = c.rowid;
        rowResolved(db, c.rowid, 201, true, now);
    }
    p.grow = claimed == take;
    return p;
}

unittest {
    import db : sqlite3_open, sqlite3_close, applySchema, attestEventAt, SQLITE_OK;
    fresh();
    carriedLen = 0;
    sqlite3* db;
    assert(sqlite3_open(":memory:\0".ptr, &db) == SQLITE_OK);
    assert(applySchema(db));
    enum T = 1_800_000_000L;
    long n = 0;
    void line(string event, string attributes) {
        n++;
        attestEventAt(db, event, "/tmp", "sess-o", attributes, "2026-12-25T10:00:00Z", n);
    }
    Turn one, two;
    long posted;
    Pass pass;
    bool sky(long pid, long now) {
        return streamTurn!carrying(db, "http://node", pid, now, pid == 71 ? one : two, posted, pass);
    }
    enum edit = `{"session_id":"sess-o","tool_name":"Edit","tool_input":{"file_path":"/tmp/a"}}`;
    enum push = `{"session_id":"sess-o","tool_name":"Bash","tool_input":{"command":"git push origin a"}}`;

    // 「[Opus 5.6] A session's lines leave in the order they were written, whichever sky sends them.」
    foreach (i; 0 .. 9) line("PostToolUse", edit);
    foreach (s; 0 .. 40) {
        if (s == 12) foreach (i; 0 .. 4) line("PostToolUse", edit);
        cast(void) sky(71 + s % 2, T + s);
    }
    assert(carriedLen == 13, "all of them landed");
    foreach (i; 1 .. carriedLen) assert(carried[i] > carried[i - 1], "none before one written earlier");

    // 「[Opus 5.6] A line waits for the turn; a push, or a turn's end, does not, and takes what waits with it.」
    auto at = T + 100;
    line("PostToolUse", edit);
    assert(sky(71, at) && carriedLen == 14);
    line("PostToolUse", edit);
    assert(!sky(72, at + 1), "an edit waits");
    line("PreToolUse", push);
    assert(sky(72, at + 1) && carriedLen == 16, "a push does not");
    line("Stop", `{"session_id":"sess-o","stop_hook_active":false}`);
    assert(sky(71, at + 2) && carriedLen == 17, "nor a turn's end");

    // 「[Opus 5.6] While the node is away a push waits as the rest does.」
    away = true;
    line("PreToolUse", push);
    assert(sky(71, at + 3) && !pass.ok);
    auto asked = posts;
    foreach (s; 4 .. 60) assert(!sky(72, at + s));
    assert(posts == asked, "the node is not asked before the wait is over");
    away = false;
    assert(sky(72, at + 63) && carriedLen == 18);
    sqlite3_close(db);
}

private extern (C) int flock(int fd, int operation);
