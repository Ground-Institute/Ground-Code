module spend_test;

// "we can know many percent we have expended towards rituals"
// "knowing how much i spend on rituals compared to the rest of the spend is interesting to me"

import spend : nanoOf, shareTenths, SPENT_SQL, SEEN_SQL, SHARE_SQL;
import db : sqlite3, sqlite3_stmt, sqlite3_open, sqlite3_close, sqlite3_exec, sqlite3_prepare_v2, sqlite3_step,
            sqlite3_finalize, sqlite3_bind_text, sqlite3_bind_int64, sqlite3_column_int64, applySchema,
            SQLITE_OK, SQLITE_ROW, SQLITE_DONE, SQLITE_TRANSIENT;

// 「[Fable 5.2] Dollars as Claude Code writes them, in billionths.」
static assert(nanoOf("0.01234") == 12_340_000);
static assert(nanoOf("0") == 0);
static assert(nanoOf("12") == 12_000_000_000L);
static assert(nanoOf("1.5") == 1_500_000_000L);
static assert(nanoOf("0.9958867") == 995_886_700);
// 「[Fable 5.2] Past the ninth place nothing is kept.」
static assert(nanoOf("0.0000000019") == 1);
// 「[Fable 5.2] A number small enough is written with an exponent.」
static assert(nanoOf("1e-7") == 100);
static assert(nanoOf("2.5e-7") == 250);
static assert(nanoOf("1.2E+1") == 12_000_000_000L);
// 「[Fable 5.2] What is no number is none, not zero dollars.」
static assert(nanoOf("") == -1);
static assert(nanoOf("-1.5") == -1);
static assert(nanoOf("1.2.3") == -1);
static assert(nanoOf("abc") == -1);
static assert(nanoOf("1e") == -1);

static assert(shareTenths(100, 12) == 120);
static assert(shareTenths(40_000_000_000L, 10_000_000_000L) == 250);
static assert(shareTenths(0, 0) == 0);
static assert(shareTenths(10, 0) == 0);
static assert(shareTenths(10, 10) == 1000);

// 「[Fable 5.2] One frame of a session, as ug runs it: what it has cost so far, at a second.」
private void frame(sqlite3* db, string session, long nano, long now) {
    static immutable string[2] statements = [SPENT_SQL, SEEN_SQL];
    foreach (i, text; statements) {
        sqlite3_stmt* ins;
        assert(sqlite3_prepare_v2(db, text.ptr, cast(int) text.length, &ins, null) == SQLITE_OK);
        sqlite3_bind_text(ins, 1, session.ptr, cast(int) session.length, SQLITE_TRANSIENT);
        sqlite3_bind_int64(ins, 2, nano);
        if (i == 0) sqlite3_bind_int64(ins, 3, now - now % 3600);
        else sqlite3_bind_int64(ins, 4, now);
        assert(sqlite3_step(ins) == SQLITE_DONE);
        sqlite3_finalize(ins);
    }
}

private struct Share { long all; long rituals; long first; }

private Share shareFrom(sqlite3* db, long from) {
    sqlite3_stmt* st;
    assert(sqlite3_prepare_v2(db, SHARE_SQL.ptr, cast(int) SHARE_SQL.length, &st, null) == SQLITE_OK);
    sqlite3_bind_int64(st, 1, from);
    assert(sqlite3_step(st) == SQLITE_ROW);
    auto s = Share(sqlite3_column_int64(st, 0), sqlite3_column_int64(st, 1), sqlite3_column_int64(st, 2));
    sqlite3_finalize(st);
    return s;
}

private sqlite3* store() {
    sqlite3* db;
    assert(sqlite3_open(":memory:\0".ptr, &db) == SQLITE_OK);
    assert(applySchema(db));
    return db;
}

unittest {
    // 「[Fable 5.2] A session ug sees for the first time spends nothing: what it cost before is not this hour's.」
    auto db = store();
    frame(db, "person", 5_000_000_000L, 7200);
    assert(shareFrom(db, 0) == Share(0, 0, 0));
    // 「[Fable 5.2] The next frames add what it spent since, into the hour they were seen in.」
    frame(db, "person", 5_000_000_000L, 7201);
    frame(db, "person", 6_000_000_000L, 7300);
    frame(db, "person", 6_500_000_000L, 10900);
    assert(shareFrom(db, 0) == Share(1_500_000_000L, 0, 7200));
    assert(shareFrom(db, 10800) == Share(500_000_000L, 0, 10800));
    sqlite3_close(db);
}

unittest {
    // 「[Fable 5.2] A session whose count began again counts whole from there.」
    auto db = store();
    frame(db, "person", 0, 7200);
    frame(db, "person", 3_000_000_000L, 7300);
    frame(db, "person", 1_000_000_000L, 7400);
    frame(db, "person", 1_250_000_000L, 7500);
    assert(shareFrom(db, 0).all == 4_250_000_000L);
    sqlite3_close(db);
}

unittest {
    // 「[Fable 5.2] The session of an agent started with a performance is a ritual's. A」
    // 「[Fable 5.2] performance with no agent holds the session that started in its tree」
    // 「[Fable 5.2] first, a person's own: that one is not.」
    auto db = store();
    enum performed = "INSERT INTO ritual_position (id, repo, ritual, current, states, state, session, agent) VALUES "
        ~ "('browse-1', '/r', 'browse', 0, '', 'done', 'agent', 'agent'), "
        ~ "('willow-1', '/r', 'willow', 0, '', 'done', 'walker', '')\0";
    assert(sqlite3_exec(db, performed.ptr, null, null, null) == SQLITE_OK);
    frame(db, "agent", 0, 7200);
    frame(db, "person", 0, 7200);
    frame(db, "walker", 0, 7200);
    frame(db, "agent", 1_000_000_000L, 7300);
    frame(db, "person", 2_000_000_000L, 7300);
    frame(db, "walker", 1_000_000_000L, 7300);
    auto s = shareFrom(db, 0);
    assert(s == Share(4_000_000_000L, 1_000_000_000L, 7200));
    assert(shareTenths(s.all, s.rituals) == 250);
    sqlite3_close(db);
}
