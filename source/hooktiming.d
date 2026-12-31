module hooktiming;

// Every hook run, shipped to sentry as the metric it is: the duration, and
// each phase of it, with the event, the project, the exit and the build.
// The rows are the timing table's, which every hook already writes.

import db : sqlite3;
import sentry : Envelope;

// "there is a very high likelyhood that the data would not get that muchworse if we sampled like, the industry normally does"
// "we dont need to do it so freaking much."
// 「[Opus 5.6] A run of SLOW_US or more is always sent; of the others one in KEEP_ONE_IN. Each」
// 「[Opus 5.6] item says its rate, and sentry counts it for as many as it stands for. The row says」
// 「[Opus 5.6] which, so one handed back is chosen again. The store and the node have every run.」
enum KEEP_ONE_IN = 10;
enum SLOW_US = 1_000_000;
enum RATE = "sentry.client_sample_rate";

// 「[Opus 5.6] The rate a run is sent at, as sentry spells it; empty when it is not sent.」
string rateOf(long id, long tookUs) {
    import fingerprint : splitmix64;
    static assert(KEEP_ONE_IN == 10, "the rate below is one in ten");
    if (tookUs >= SLOW_US) return "1.0";
    return splitmix64(cast(ulong) id) % KEEP_ONE_IN == 0 ? "0.1" : "";
}

// How many rows one pass takes. A row is up to nine metrics of a few hundred
// bytes, and the envelope holds a quarter megabyte.
enum TAKE = 100;

// What a claim came to: the rows taken, and sqlite's answer to the taking.
// A claim the store refused is not zero rows. 2026-09-25 between 20:10 and
// 20:18 the timing index went malformed; every claim answered 11 and was read
// as nothing to ship, and every hook lost its row the same way, for forty
// minutes with no word from either. "fix both"
struct TimingClaim {
    long rows;
    int rc;   // SQLITE_DONE when the claim ran
}

unittest {
    import db : sqlite3_open, sqlite3_close, sqlite3_exec, applySchema, SQLITE_OK, SQLITE_DONE;
    sqlite3* db;
    assert(sqlite3_open(":memory:\0".ptr, &db) == SQLITE_OK);
    assert(applySchema(db));
    auto fine = claimTiming(db, 1);
    assert(fine.rc == SQLITE_DONE && fine.rows == 0, "an empty queue is a claim that ran");
    sqlite3_exec(db, "DROP TABLE timing\0".ptr, null, null, null);
    auto refused = claimTiming(db, 1);
    assert(refused.rc != SQLITE_DONE, "a store that refused the claim says so in its code");
    assert(refused.rows == 0);
    sqlite3_close(db);
}

unittest {
    // The hook's own row, the same way: sqlite's answer, not silence.
    import db : sqlite3_open, sqlite3_close, sqlite3_exec, applySchema, SQLITE_OK, SQLITE_DONE;
    sqlite3* db;
    assert(sqlite3_open(":memory:\0".ptr, &db) == SQLITE_OK);
    assert(applySchema(db));
    assert(insertTiming(db, 1234, "PreToolUse", "ground", "parse=1us") == SQLITE_DONE);
    sqlite3_exec(db, "DROP TABLE timing\0".ptr, null, null, null);
    assert(insertTiming(db, 1234, "PreToolUse", "ground", "parse=1us") != SQLITE_DONE,
           "a row the store refused is refused out loud");
    sqlite3_close(db);
}

// A claim is a negative shipped_at: the pid of the watcher that took the rows.
// Two sessions' watchers share this queue, and a row claimed is not taken twice.
TimingClaim claimTiming(sqlite3* db, long pid) {
    import db : sqlite3_prepare_v2, sqlite3_step, sqlite3_finalize,
                sqlite3_bind_int64, sqlite3_changes, sqlite3_stmt, SQLITE_OK, SQLITE_DONE;

    enum sql = "UPDATE timing SET shipped_at = -?1 WHERE id IN "
        ~ "(SELECT id FROM timing WHERE shipped_at = 0 ORDER BY id LIMIT ?2)\0";
    sqlite3_stmt* stmt;
    TimingClaim c;
    c.rc = sqlite3_prepare_v2(db, sql.ptr, -1, &stmt, null);
    if (c.rc != SQLITE_OK) return c;
    sqlite3_bind_int64(stmt, 1, pid);
    sqlite3_bind_int64(stmt, 2, TAKE);
    c.rc = sqlite3_step(stmt);
    sqlite3_finalize(stmt);
    if (c.rc == SQLITE_DONE) c.rows = sqlite3_changes(db);
    return c;
}

// One hook's row. Sqlite's answer comes back whole: SQLITE_DONE when the row
// is in, its code when the store would not take it.
int insertTiming(sqlite3* db, long elapsedUs, const(char)[] hookEvent,
                 const(char)[] project, const(char)[] phases) {
    import db : sqlite3_prepare_v2, sqlite3_bind_int64, sqlite3_bind_text, sqlite3_step,
                sqlite3_finalize, sqlite3_stmt, SQLITE_OK, SQLITE_TRANSIENT;

    enum sql = "INSERT INTO timing (duration_us, hook_event, project, phases) VALUES (?1, ?2, ?3, ?4)\0";
    sqlite3_stmt* stmt;
    auto rc = sqlite3_prepare_v2(db, sql.ptr, -1, &stmt, null);
    if (rc != SQLITE_OK) return rc;
    sqlite3_bind_int64(stmt, 1, elapsedUs);
    if (hookEvent.length > 0)
        sqlite3_bind_text(stmt, 2, hookEvent.ptr, cast(int) hookEvent.length, SQLITE_TRANSIENT);
    if (project.length > 0)
        sqlite3_bind_text(stmt, 3, project.ptr, cast(int) project.length, SQLITE_TRANSIENT);
    if (phases.length > 0)
        sqlite3_bind_text(stmt, 4, phases.ptr, cast(int) phases.length, SQLITE_TRANSIENT);
    rc = sqlite3_step(stmt);
    sqlite3_finalize(stmt);
    return rc;
}

// A claim held by a pid that is gone is nobody's. A watcher killed between its
// claim and its post left the rows claimed forever; every watcher frees those
// on its way in, and the rows are counted.
long releaseDeadClaims(sqlite3* db, bool function(long) alive) {
    import outbox : releaseDead;
    return releaseDead!"timing"(db, alive);
}

// The exit label a phases string ends with, or empty.
const(char)[] exitOf(const(char)[] phases) {
    enum key = "exit=";
    if (phases.length < key.length) return "";
    foreach_reverse (i; 0 .. phases.length - key.length + 1) {
        if (phases[i .. i + key.length] != key) continue;
        size_t e = i + key.length;
        while (e < phases.length && phases[e] != ' ') e++;
        return phases[i + key.length .. e];
    }
    return "";
}

// A hook the store refused, as the measurement it is: how long it waited on
// the store, in microseconds, with the code the store answered. Posted by the
// hook itself, since the row that would have carried it is the refused one.
//
// "i dont mean sentry errors, because we already use those too much, i say a measurement or span or something like that, something that makes sense for timing and sqlite"
Envelope refusedEnvelope(const(char)[] dsn, long unixSeconds, const(char)[] project,
                         const(char)[] event, const(char)[] phases, int code) {
    import phases : parsePhases, PhaseEntry;
    import sentry : Batch, envelopeInto, metricItem, METRIC_CONTENT, METRIC_TYPE;

    // The wait is the lock when the store opened, the open when it would not.
    PhaseEntry[32] e;
    auto n = parsePhases(phases, e);
    long waited;
    foreach (i; 0 .. n)
        if (!e[i].isSub && (e[i].key == "lock" || e[i].key == "open") && e[i].val > waited)
            waited = e[i].val;

    Batch!(2048) b;
    auto m = metricItem(unixSeconds, project, "ground.hook.store.refused", waited, "microsecond");
    m.str("event", event);
    m.str("project", project);
    m.num("code", code);
    m.close();
    b.add(m.text());
    Envelope env;
    env.len = envelopeInto(b, dsn, METRIC_CONTENT, METRIC_TYPE, env.buf[]);
    env.over = b.over || env.len == 0;
    return env;
}

unittest {
    import matcher : contains;
    auto env = refusedEnvelope("https://k@o.ingest.sentry.io/1", 1_793_372_283, "teranos/ramen", "Stop",
                               "stdin=35us open=1096us write=5036943us lock=5000532us close=94us", 5);
    auto text = env.buf[0 .. env.len];
    assert(contains(text, `"name":"ground.hook.store.refused","value":5000532,"unit":"microsecond"`), text);
    assert(contains(text, `"event":{"value":"Stop","type":"string"}`));
    assert(contains(text, `"code":{"value":5,"type":"integer"}`), text);
    // A store that would not open: the open is the wait.
    auto shut = refusedEnvelope("https://k@o.ingest.sentry.io/1", 1_793_372_283, "teranos/ramen", "Stop",
                                "stdin=40us open=5031661us write=0us lock=0us", 5);
    assert(contains(shut.buf[0 .. shut.len], `"value":5031661,`));
}

// 「[Opus 5.6] One claimed row that is sent, as the store holds it.」
struct Run {
    long id;
    long took;
    long at;
    const(char)[] event, project, phases, version_;
    string rate;
}

// 「[Opus 5.6] Every claimed row that is sent, given to `each` until it says no. Sqlite's answer:」
// 「[Opus 5.6] SQLITE_DONE when all were given, SQLITE_ROW when `each` stopped it, else its refusal.」
private int eachSent(sqlite3* db, long pid, const(char)[] version_, scope bool delegate(ref const Run) each) {
    import db : sqlite3_prepare_v2, sqlite3_step, sqlite3_finalize, sqlite3_bind_int64,
                sqlite3_column_int64, sqlite3_stmt, SQLITE_OK, SQLITE_ROW;

    enum sql = "SELECT duration_us, COALESCE(hook_event, ''), COALESCE(project, ''), "
        ~ "COALESCE(phases, ''), CAST(strftime('%s', created_at) AS INTEGER), id "
        ~ "FROM timing WHERE shipped_at = -?1 ORDER BY id\0";
    sqlite3_stmt* stmt;
    auto rc = sqlite3_prepare_v2(db, sql.ptr, -1, &stmt, null);
    if (rc != SQLITE_OK) return rc;
    sqlite3_bind_int64(stmt, 1, pid);

    static const(char)[] col(sqlite3_stmt* s, int i) {
        import db : sqlite3_column_text;
        auto t = sqlite3_column_text(s, i);
        if (t is null) return "";
        size_t n = 0;
        while (t[n] != 0) n++;
        return t[0 .. n];
    }

    // The version file ends in a newline, and that is not part of the version.
    auto ver = version_;
    while (ver.length > 0 && (ver[$ - 1] == '\n' || ver[$ - 1] == '\r')) ver = ver[0 .. $ - 1];

    while ((rc = sqlite3_step(stmt)) == SQLITE_ROW) {
        Run r;
        r.took = sqlite3_column_int64(stmt, 0);
        r.id = sqlite3_column_int64(stmt, 5);
        r.rate = rateOf(r.id, r.took);
        if (r.rate.length == 0) continue;
        r.event = col(stmt, 1);
        r.project = col(stmt, 2);
        r.phases = col(stmt, 3);
        r.at = sqlite3_column_int64(stmt, 4);
        r.version_ = ver;
        if (!each(r)) break;
    }
    sqlite3_finalize(stmt);
    return rc;
}

// 「[Opus 5.6] The claimed rows that are sent, as metrics, into the batch.」
size_t claimedInto(B)(sqlite3* db, long pid, const(char)[] version_, ref B batch) {
    import phases : parsePhases, PhaseEntry;
    import sentry : metricItem;

    size_t rows = 0;
    bool add(ref const Run r) {
        auto m = metricItem(r.at, r.project, "ground.hook.duration", r.took, "microsecond");
        m.real_(RATE, r.rate);
        m.str("event", r.event);
        m.str("project", r.project);
        m.str("exit", exitOf(r.phases));
        m.str("version", r.version_);
        m.close();
        batch.add(m.text());

        PhaseEntry[32] e;
        auto n = parsePhases(r.phases, e);
        foreach (i; 0 .. n) {
            if (e[i].isSub) continue;
            auto p = metricItem(r.at, r.project, "ground.hook.phase", e[i].val, "microsecond");
            p.real_(RATE, r.rate);
            p.str("event", r.event);
            p.str("project", r.project);
            p.str("phase", e[i].key);
            p.str("version", r.version_);
            p.close();
            batch.add(p.text());
        }
        rows++;
        return true;
    }
    eachSent(db, pid, version_, &add);
    return rows;
}

// "check if ground sends spans to sentry"
// 「[Opus 5.6] The same rows, each as the span it is: one hook run, with its phases on it in」
// 「[Opus 5.6] microseconds. Each is posted by itself, until one does not land; eachSent's answer.」
int claimedSpans(alias post)(sqlite3* db, long pid, const(char)[] version_, const(char)[] dsn) {
    import phases : parsePhases, PhaseEntry;
    import sentry : hostName, spanItem, spanEnvelope;

    bool send(ref const Run r) {
        // 「[Opus 5.6] The row's id is one machine's, so the trace is named by the machine too.」
        char[320] named = 0;
        size_t n;
        void put(const(char)[] s) { foreach (c; s) if (n < named.length) named[n++] = c; }
        put("hook ");
        for (long v = r.id; v > 0; v /= 10) { char[1] d = [cast(char)('0' + v % 10)]; put(d[]); }
        put(" ");
        put(hostName());

        auto s = spanItem(r.at, r.took, named[0 .. n], "hook", r.event, r.version_);
        s.real_(RATE, r.rate);
        s.str("event", r.event);
        s.str("project", r.project);
        s.str("exit", exitOf(r.phases));
        s.str("version", r.version_);
        PhaseEntry[32] e;
        auto k = parsePhases(r.phases, e);
        foreach (i; 0 .. k) {
            if (e[i].isSub) continue;
            enum of = "phase.";
            char[of.length + 512] key = 0;   // the hook's phases are 512 at the most
            key[0 .. of.length] = of;
            size_t to = of.length;
            foreach (c; e[i].key) if (to < key.length) key[to++] = c;
            s.num(key[0 .. to], e[i].val);
        }
        s.close();
        auto envelope = spanEnvelope(dsn, named[0 .. n], r.rate, s);
        return post(envelope.text());
    }
    return eachSent(db, pid, version_, &send);
}

// The claim resolved: shipped at `now`, or handed back for the next pass.
void claimResolved(sqlite3* db, long pid, bool landed, long now) {
    import db : sqlite3_prepare_v2, sqlite3_step, sqlite3_finalize,
                sqlite3_bind_int64, sqlite3_stmt, SQLITE_OK;

    enum sql = "UPDATE timing SET shipped_at = ?2 WHERE shipped_at = -?1\0";
    sqlite3_stmt* stmt;
    if (sqlite3_prepare_v2(db, sql.ptr, -1, &stmt, null) != SQLITE_OK) return;
    sqlite3_bind_int64(stmt, 1, pid);
    sqlite3_bind_int64(stmt, 2, landed ? now : 0);
    sqlite3_step(stmt);
    sqlite3_finalize(stmt);
}

unittest {
    // Recorded 2026-09-18 10:56: 600 rows claimed by watchers a Stop had killed
    // mid-post, and nothing gave them back. A claim whose pid is gone is free.
    import db : sqlite3_open, sqlite3_close, sqlite3_exec, applySchema, SQLITE_OK;
    sqlite3* db;
    assert(sqlite3_open(":memory:\0".ptr, &db) == SQLITE_OK);
    assert(applySchema(db));
    enum a = "INSERT INTO timing (duration_us, hook_event, shipped_at) VALUES (1, 'Stop', -111)\0";
    enum b = "INSERT INTO timing (duration_us, hook_event, shipped_at) VALUES (2, 'Stop', -222)\0";
    enum c = "INSERT INTO timing (duration_us, hook_event, shipped_at) VALUES (3, 'Stop', 500)\0";
    sqlite3_exec(db, a.ptr, null, null, null);
    sqlite3_exec(db, b.ptr, null, null, null);
    sqlite3_exec(db, c.ptr, null, null, null);

    static bool onlyTwoTwoTwo(long pid) { return pid == 222; }
    assert(releaseDeadClaims(db, &onlyTwoTwoTwo) == 1, "111 is gone, its row is free again");
    assert(claimTiming(db, 333).rows == 1, "and claimable");
    assert(claimTiming(db, 444).rows == 0, "222 keeps its claim, and 500 was shipped");
    sqlite3_close(db);
}

unittest {
    assert(exitOf("stdin=11us attest=2201us total=678us exit=bash-none") == "bash-none");
    assert(exitOf("parse=1us exit=deny") == "deny");
    assert(exitOf("parse=1us") == "");
    assert(exitOf("") == "");
}

unittest {
    // "well, sampled, like i said right,"
    // 「[Opus 5.6] book: hooktiming-rateOf」
    size_t sent;
    foreach (id; 1 .. 100_001) {
        auto rate = rateOf(id, 5_000);
        assert(rate == "" || rate == "0.1");
        if (rate.length > 0) sent++;
        assert(rate == rateOf(id, SLOW_US - 1), "the row says which, not its time");
        assert(rateOf(id, SLOW_US) == "1.0", "a slow run is always sent");
    }
    assert(sent > 9_700 && sent < 10_300, "one in ten of the rest");
}

version (unittest) {
    // 「[Opus 5.6] The first row at or past `from` that is sent, or is not.」
    private long rowThat(bool sent, long from) {
        while ((rateOf(from, 5_000).length > 0) != sent) from++;
        return from;
    }
    private __gshared char[8192] g_spans = 0;
    private __gshared size_t g_spansLen;
    private __gshared size_t g_spansPosted;
    private __gshared size_t g_spansTaken;
    private bool takeSpan(const(char)[] envelope) {
        g_spansPosted++;
        if (g_spansPosted > g_spansTaken) return false;
        foreach (c; envelope) g_spans[g_spansLen++] = c;
        return true;
    }
}

unittest {
    // "ok, but i want to know this based on recorded metrics in sentry"
    // book: hooktiming-sqlite3_open
    import db : sqlite3_open, sqlite3_close, sqlite3_exec, sqlite3_prepare_v2, sqlite3_bind_int64, sqlite3_step,
                sqlite3_finalize, sqlite3_stmt, applySchema, SQLITE_OK, SQLITE_DONE, SQLITE_ROW;
    import sentry : Batch;
    import matcher : contains;
    sqlite3* db;
    assert(sqlite3_open(":memory:\0".ptr, &db) == SQLITE_OK);
    assert(applySchema(db));

    void row(long id, const(char)* sql) {
        sqlite3_stmt* stmt;
        assert(sqlite3_prepare_v2(db, sql, -1, &stmt, null) == SQLITE_OK);
        sqlite3_bind_int64(stmt, 1, id);
        assert(sqlite3_step(stmt) == SQLITE_DONE);
        sqlite3_finalize(stmt);
    }
    auto quick = rowThat(true, 1);
    auto left = rowThat(false, quick + 1);
    auto slow = rowThat(false, left + 1);
    row(quick, "INSERT INTO timing (id, duration_us, hook_event, project, phases, created_at) VALUES (?1, "
        ~ "5769, 'PreToolUse', 'teranos/QNTX', 'stdin=13us attest=2513us handler=3243us total=3078us exit=bash-none', '2026-09-18 07:55:50')\0");
    row(left, "INSERT INTO timing (id, duration_us, hook_event, project, phases, created_at) VALUES (?1, "
        ~ "777, 'SessionEnd', 'teranos/left', 'stdin=11us exit=allow', '2026-09-18 07:55:50')\0");
    row(slow, "INSERT INTO timing (id, duration_us, hook_event, project, phases, created_at) VALUES (?1, "
        ~ "1500001, 'PreToolUse', 'teranos/ground', 'stdin=11us attest=1492201us total=678us exit=deny', '2026-09-18 07:55:51')\0");

    // One watcher claims; a second finds nothing left to claim.
    assert(claimTiming(db, 111).rows == 3);
    assert(claimTiming(db, 222).rows == 0);

    Batch!65536 batch;
    assert(claimedInto(db, 111, "v0.19.1\n", batch) == 2, "the one that is not sent is claimed with them");
    // A duration each, and the phases that are not total or exit.
    assert(batch.count == 2 + 3 + 2);
    auto text = batch.buf[0 .. batch.len];
    assert(contains(text, `"name":"ground.hook.duration","value":5769,"unit":"microsecond"`));
    assert(contains(text, `"phase":{"value":"attest","type":"string"}`));
    assert(contains(text, `"exit":{"value":"deny","type":"string"}`));
    assert(contains(text, `"version":{"value":"v0.19.1","type":"string"}`), "no newline in the version");
    assert(contains(text, `"timestamp":1789718150,`), "created_at as unix seconds");
    assert(contains(text, `"sentry.client_sample_rate":{"value":0.1,"type":"double"}`));
    assert(contains(text, `"sentry.client_sample_rate":{"value":1.0,"type":"double"}`));
    assert(!contains(text, "teranos/left"));

    // 「[Opus 5.6] The same two as spans, each in an envelope of its own.」
    enum dsn = "https://key123@o1.ingest.example/42";
    g_spansLen = g_spansPosted = 0;
    g_spansTaken = 1;
    assert(claimedSpans!takeSpan(db, 111, "v0.19.1\n", dsn) == SQLITE_ROW, "one that did not land stops it");
    assert(g_spansPosted == 2);
    g_spansLen = g_spansPosted = 0;
    g_spansTaken = 2;
    assert(claimedSpans!takeSpan(db, 111, "v0.19.1\n", dsn) == SQLITE_DONE);
    assert(g_spansPosted == 2);
    auto spans = g_spans[0 .. g_spansLen];
    assert(contains(spans, `{"dsn":"https://key123@o1.ingest.example/42","trace":{"trace_id"`));
    assert(contains(spans, `","public_key":"key123","sample_rate":"0.1","sampled":"true"}}` ~ "\n"));
    assert(contains(spans, `","public_key":"key123","sample_rate":"1.0","sampled":"true"}}` ~ "\n"));
    assert(contains(spans, `"name":"PreToolUse","status":"ok","is_segment":true,`
        ~ `"start_timestamp":1789718149.994231,"end_timestamp":1789718150.000000,`));
    assert(contains(spans, `"start_timestamp":1789718149.499999,"end_timestamp":1789718151.000000,`));
    assert(contains(spans, `"phase.attest":{"value":2513,"type":"integer"}`));
    assert(contains(spans, `"exit":{"value":"deny","type":"string"}`));
    assert(!contains(spans, "phase.total") && !contains(spans, "teranos/left"));

    // 「[Opus 5.6] A store that refuses the read says so in its code, not as a post that did not land.」
    sqlite3_exec(db, "ALTER TABLE timing RENAME TO away\0".ptr, null, null, null);
    auto refused = claimedSpans!takeSpan(db, 111, "v0.19.1\n", dsn);
    assert(refused != SQLITE_DONE && refused != SQLITE_ROW);
    sqlite3_exec(db, "ALTER TABLE away RENAME TO timing\0".ptr, null, null, null);

    // A post that did not land hands the rows back; one that did keeps them.
    claimResolved(db, 111, false, 5000);
    assert(claimTiming(db, 333).rows == 3, "handed back, so claimable again");
    claimResolved(db, 333, true, 5001);
    assert(claimTiming(db, 444).rows == 0, "shipped is shipped, and so is one that is not sent");
    sqlite3_close(db);
}
