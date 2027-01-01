module outbox;

// 「[Opus 5.5] What a hook has to say to sentry, left in the store as a finished log item,」
// 「[Opus 5.5] or, for an error, as a finished event (level 'event').」
// A hook opens no socket: it writes the row and exits, and the watcher of its
// session posts what is pending in one envelope per pass.

import db : sqlite3;
import sentry : Item;

// One row. The item is complete JSON, so the reader wraps and never parses.
// "i want to know on a time series if Fable, or Opus or Sonnet was active"
// "and effort as well"
// This is the one place every item passes with the store open, so the
// session's model and effort, as ug wrote them down, are stamped on here;
// a session ug never saw leaves its item as it came.
bool leave(I)(sqlite3* db, const(char)[] session, const(char)[] level, ref const I it, long now) {
    import db : sqlite3_prepare_v2, sqlite3_step, sqlite3_finalize, sqlite3_bind_text,
                sqlite3_bind_int64, sqlite3_stmt, SQLITE_OK, SQLITE_DONE, SQLITE_TRANSIENT, modelOf;

    __gshared I stamped;
    stamped = it;
    auto m = modelOf(db, session);
    stamped.stamp("model", m.model());
    stamped.stamp("effort", m.effort());

    auto text = stamped.text();
    if (text.length == 0) return false;
    enum sql = "INSERT INTO outbox (session, level, item, at) VALUES (?1, ?2, ?3, ?4)\0";
    sqlite3_stmt* stmt;
    if (sqlite3_prepare_v2(db, sql.ptr, -1, &stmt, null) != SQLITE_OK) return false;
    sqlite3_bind_text(stmt, 1, session.ptr, cast(int) session.length, SQLITE_TRANSIENT);
    sqlite3_bind_text(stmt, 2, level.ptr, cast(int) level.length, SQLITE_TRANSIENT);
    sqlite3_bind_text(stmt, 3, text.ptr, cast(int) text.length, SQLITE_TRANSIENT);
    sqlite3_bind_int64(stmt, 4, now);
    auto rc = sqlite3_step(stmt);
    sqlite3_finalize(stmt);
    return rc == SQLITE_DONE;
}

// How many items one pass takes. The envelope holds a quarter megabyte, and an
// item is under four kilobytes.
enum TAKE = 60;

// A watcher passes every five seconds and waits a minute after a post that did
// not land, so an item its own watcher ships is gone well inside five minutes.
enum STRAY_SEC = 300;

// A claim is a negative shipped_at: the pid of the watcher that took the rows.
// An item nobody's session wrote, or one STRAY_SEC old whose watcher never
// came, goes with whichever watcher claims first; one update is one claimant.
// 「[Opus 5.6] Errors and the rest go to two places, so each is claimed by itself: errors」
// 「[Opus 5.6] that wait for the node hold up no log that sentry would take.」
enum Lot { logs, errors }

long claimOutbox(Lot lot = Lot.logs)(sqlite3* db, const(char)[] session, long pid, long now) {
    import db : sqlite3_prepare_v2, sqlite3_step, sqlite3_finalize, sqlite3_bind_text,
                sqlite3_bind_int64, sqlite3_changes, sqlite3_stmt, SQLITE_OK, SQLITE_TRANSIENT;

    enum sql = "UPDATE outbox SET shipped_at = -?2 WHERE id IN (SELECT id FROM outbox "
        ~ "WHERE shipped_at = 0 AND level " ~ (lot == Lot.errors ? "=" : "<>") ~ " 'event' "
        ~ "AND (session = ?1 OR session = '' OR at <= ?4) ORDER BY id LIMIT ?3)\0";
    sqlite3_stmt* stmt;
    if (sqlite3_prepare_v2(db, sql.ptr, -1, &stmt, null) != SQLITE_OK) return 0;
    sqlite3_bind_text(stmt, 1, session.ptr, cast(int) session.length, SQLITE_TRANSIENT);
    sqlite3_bind_int64(stmt, 2, pid);
    sqlite3_bind_int64(stmt, 3, TAKE);
    sqlite3_bind_int64(stmt, 4, now - STRAY_SEC);
    sqlite3_step(stmt);
    sqlite3_finalize(stmt);
    return sqlite3_changes(db);
}

// The claimed items, oldest first, into the batch.
size_t claimedInto(B)(sqlite3* db, long pid, ref B batch) {
    import db : sqlite3_prepare_v2, sqlite3_step, sqlite3_finalize, sqlite3_bind_int64,
                sqlite3_column_text, sqlite3_stmt, SQLITE_OK, SQLITE_ROW;

    enum sql = "SELECT item FROM outbox WHERE shipped_at = -?1 AND level <> 'event' ORDER BY id\0";
    sqlite3_stmt* stmt;
    if (sqlite3_prepare_v2(db, sql.ptr, -1, &stmt, null) != SQLITE_OK) return 0;
    sqlite3_bind_int64(stmt, 1, pid);

    size_t rows = 0;
    while (sqlite3_step(stmt) == SQLITE_ROW) {
        auto text = sqlite3_column_text(stmt, 0);
        if (text is null) continue;
        size_t n = 0;
        while (text[n] != 0) n++;
        if (!batch.fits(n)) break;
        batch.add(text[0 .. n]);
        rows++;
    }
    sqlite3_finalize(stmt);
    return rows;
}

// "errors should go to sentry as errors"
// 「[Opus 5.6] The claimed errors, oldest first, each handed to `post` alone and answered by」
// 「[Opus 5.6] itself, which is its HTTP status: one that was taken is shipped then and there.」
// 「[Opus 5.6] One that was refused is `refused`'s, and is not asked again, since asking」
// 「[Opus 5.6] changes nothing. The first that was not served ends the pass, and it and those」
// 「[Opus 5.6] behind it are handed back. False when any was. One posted twice is one error,」
// 「[Opus 5.6] its id the Error's.」
bool shipErrors(alias post, alias refused)(sqlite3* db, long pid, long now) {
    import http : unserved;
    import db : sqlite3_prepare_v2, sqlite3_step, sqlite3_finalize, sqlite3_bind_int64,
                sqlite3_column_text, sqlite3_column_int64, sqlite3_stmt, SQLITE_OK, SQLITE_ROW;

    enum next = "SELECT id, item FROM outbox WHERE shipped_at = -?1 AND level = 'event' AND id > ?2 ORDER BY id LIMIT 1\0";
    enum done = "UPDATE outbox SET shipped_at = ?2 WHERE id = ?1\0";
    long after = 0;
    while (true) {
        sqlite3_stmt* stmt;
        if (sqlite3_prepare_v2(db, next.ptr, -1, &stmt, null) != SQLITE_OK) break;
        sqlite3_bind_int64(stmt, 1, pid);
        sqlite3_bind_int64(stmt, 2, after);
        if (sqlite3_step(stmt) != SQLITE_ROW) {
            sqlite3_finalize(stmt);
            return true;
        }
        after = sqlite3_column_int64(stmt, 0);
        auto text = sqlite3_column_text(stmt, 1);
        size_t n = 0;
        if (text !is null) while (text[n] != 0) n++;
        auto item = text is null ? null : text[0 .. n];
        int status = item.length == 0 ? 400 : post(item);
        auto later = unserved(status);
        if (!later && (status < 200 || status >= 300)) refused(item, status);
        sqlite3_finalize(stmt);
        if (later) break;
        if (sqlite3_prepare_v2(db, done.ptr, -1, &stmt, null) != SQLITE_OK) break;
        sqlite3_bind_int64(stmt, 1, after);
        sqlite3_bind_int64(stmt, 2, now);
        sqlite3_step(stmt);
        sqlite3_finalize(stmt);
    }
    claimResolved(db, pid, false, now);
    return false;
}

// A claim held by a pid that is gone is nobody's, in this table, in timing
// and in the attestations stream, which claim the same way in their own
// column. The rows freed are counted.
// The <= 0 term is what lets the partial index on attestations answer this;
// the planner does not read < 0 as implying it.
enum HOLDERS_SQL(string table, string column) =
    "SELECT DISTINCT -" ~ column ~ " FROM " ~ table ~ " WHERE " ~ column ~ " <= 0 AND " ~ column ~ " < 0\0";

long releaseDead(string table, string column = "shipped_at")(sqlite3* db, bool function(long) alive) {
    import db : sqlite3_prepare_v2, sqlite3_step, sqlite3_finalize, sqlite3_bind_int64,
                sqlite3_column_int64, sqlite3_changes, sqlite3_stmt, SQLITE_OK, SQLITE_ROW;

    long[64] dead;
    size_t n = 0;
    enum holders = HOLDERS_SQL!(table, column);
    sqlite3_stmt* stmt;
    if (sqlite3_prepare_v2(db, holders.ptr, -1, &stmt, null) != SQLITE_OK) return 0;
    while (n < dead.length && sqlite3_step(stmt) == SQLITE_ROW) {
        auto pid = sqlite3_column_int64(stmt, 0);
        if (!alive(pid)) dead[n++] = pid;
    }
    sqlite3_finalize(stmt);

    long freed = 0;
    enum free_ = "UPDATE " ~ table ~ " SET " ~ column ~ " = 0 WHERE " ~ column ~ " <= 0 AND " ~ column ~ " = -?1\0";
    foreach (pid; dead[0 .. n]) {
        if (sqlite3_prepare_v2(db, free_.ptr, -1, &stmt, null) != SQLITE_OK) continue;
        sqlite3_bind_int64(stmt, 1, pid);
        sqlite3_step(stmt);
        sqlite3_finalize(stmt);
        freed += sqlite3_changes(db);
    }
    return freed;
}

long releaseDeadClaims(sqlite3* db, bool function(long) alive) {
    return releaseDead!"outbox"(db, alive);
}

// The claim resolved: shipped at `now`, or handed back for the next pass.
void claimResolved(sqlite3* db, long pid, bool landed, long now) {
    import db : sqlite3_prepare_v2, sqlite3_step, sqlite3_finalize,
                sqlite3_bind_int64, sqlite3_stmt, SQLITE_OK;

    enum sql = "UPDATE outbox SET shipped_at = ?2 WHERE shipped_at = -?1\0";
    sqlite3_stmt* stmt;
    if (sqlite3_prepare_v2(db, sql.ptr, -1, &stmt, null) != SQLITE_OK) return;
    sqlite3_bind_int64(stmt, 1, pid);
    sqlite3_bind_int64(stmt, 2, landed ? now : 0);
    sqlite3_step(stmt);
    sqlite3_finalize(stmt);
}

unittest {
    import db : sqlite3_open, sqlite3_close, applySchema, SQLITE_OK;
    import sentry : openItem, Batch;
    sqlite3* db;
    assert(sqlite3_open(":memory:\0".ptr, &db) == SQLITE_OK);
    assert(applySchema(db));

    assert(claimOutbox(db, "sess-o", 111, 0) == 0, "nothing left is nothing pending");

    auto a = openItem(1000, "sess-o", "info", "control x fired"); a.close();
    auto b = openItem(1001, "sess-o", "warn", "over budget"); b.close();
    auto c = openItem(1002, "sess-p", "info", "somebody else's"); c.close();
    assert(leave(db, "sess-o", "info", a, 1000));
    assert(leave(db, "sess-o", "warn", b, 1001));
    assert(leave(db, "sess-p", "info", c, 1002));

    // One session's items, oldest first, and not another session's.
    Batch!8192 batch;
    assert(claimOutbox(db, "sess-o", 111, 0) == 2);
    assert(claimedInto(db, 111, batch) == 2);
    assert(batch.count == 2);

    // Not shipped until the post landed: handed back, they are claimed again.
    claimResolved(db, 111, false, 1004);
    assert(claimOutbox(db, "sess-o", 111, 0) == 2);
    claimResolved(db, 111, true, 1005);
    assert(claimOutbox(db, "sess-o", 111, 0) == 0, "shipped is shipped");

    // The other session's item is still its watcher's to take.
    assert(claimOutbox(db, "sess-p", 222, 0) == 1);

    // An item that did not fit its buffer is not left: half an item is not JSON.
    Item over;
    over.over = true;
    assert(!leave(db, "sess-o", "info", over, 1006));
    sqlite3_close(db);
}

unittest {
    // "We don't want to send to Sentry directly if Q is down."
    // 「[Opus 5.6] book: outbox-shipErrors」
    // 「[Opus 5.6] An error is not a log: each is claimed without the other, so an error the node cannot take」
    // 「[Opus 5.6] holds up no log, and each error is answered by itself.」
    import db : sqlite3_open, sqlite3_close, applySchema, SQLITE_OK;
    import sentry : openItem, eventOf, Batch;
    import scan : scanFor = contains;
    sqlite3* db;
    assert(sqlite3_open(":memory:\0".ptr, &db) == SQLITE_OK);
    assert(applySchema(db));

    static immutable string[3] ids = ["ground-x-1", "ground-x-2", "ground-x-3"];
    static immutable string[3] whole = [`{"id":"ground-x-1"}`, `{"id":"ground-x-2"}`, `{"id":"ground-x-3"}`];
    foreach (i; 0 .. ids.length) {
        auto ev = eventOf!4096(1003, "sess-o", ids[i], "error", "it broke", "here", whole[i]);
        assert(leave(db, "sess-o", "event", ev, 1003));
    }
    auto d = openItem(1004, "sess-o", "info", "after it"); d.close();
    assert(leave(db, "sess-o", "info", d, 1004));

    static __gshared int[3] says;
    static __gshared size_t asked, no;
    static int post(const(char)[] e) {
        assert(scanFor(e, `"sacred_error":{"id":"ground-x`));
        return says[asked++];
    }
    static void refused(const(char)[], int) { no++; }

    // 「[Opus 5.6] The node is away: nothing is lost, and the log goes all the same.」
    assert(claimOutbox!(Lot.errors)(db, "sess-o", 444, 0) == 3);
    says = [0, 0, 0]; asked = no = 0;
    assert(!shipErrors!(post, refused)(db, 444, 1005));
    assert(asked == 1, "the node that is away was asked once");
    assert(claimOutbox(db, "sess-o", 444, 0) == 1, "the log alone");
    Batch!8192 logs;
    assert(claimedInto(db, 444, logs) == 1);
    claimResolved(db, 444, true, 1005);

    // 「[Opus 5.6] One taken, one refused, one the node has no room for: only the last waits.」
    assert(claimOutbox!(Lot.errors)(db, "sess-o", 444, 0) == 3, "every error still waits");
    says = [200, 400, 429]; asked = no = 0;
    assert(!shipErrors!(post, refused)(db, 444, 1006));
    assert(asked == 3 && no == 1);
    assert(claimOutbox!(Lot.errors)(db, "sess-o", 444, 0) == 1);
    says = [200, 0, 0]; asked = no = 0;
    assert(shipErrors!(post, refused)(db, 444, 1007));
    assert(claimOutbox!(Lot.errors)(db, "sess-o", 444, 0) == 0, "nothing waits");
    sqlite3_close(db);
}

unittest {
    // "i want to know on a time series if Fable, or Opus or Sonnet was active"
    // book: outbox-sqlite3_open
    import db : sqlite3_open, sqlite3_close, applySchema, recordModel, SQLITE_OK,
                sqlite3_prepare_v2, sqlite3_step, sqlite3_finalize, sqlite3_column_text, sqlite3_stmt, SQLITE_ROW;
    import sentry : openItem;
    sqlite3* db;
    assert(sqlite3_open(":memory:\0".ptr, &db) == SQLITE_OK);
    assert(applySchema(db));

    assert(recordModel(db, "sess-m", "claude-opus-5", "high", 1000));
    assert(recordModel(db, "sess-m", "claude-fable-5-1", "high", 1100), "a change of model is a row");
    assert(!recordModel(db, "sess-m", "claude-fable-5-1", "high", 1200), "the same again is not");
    // "and effort as well"
    assert(recordModel(db, "sess-m", "claude-fable-5-1", "max", 1300), "a change of effort is a row");
    assert(recordModel(db, "sess-m", "claude-fable-5-1", "high", 1400));

    auto a = openItem(1300, "sess-m", "info", "control x fired"); a.close();
    auto b = openItem(1300, "sess-n", "info", "control y fired"); b.close();
    assert(leave(db, "sess-m", "info", a, 1300));
    assert(leave(db, "sess-n", "info", b, 1300));

    enum q = "SELECT item FROM outbox ORDER BY id\0";
    sqlite3_stmt* stmt;
    assert(sqlite3_prepare_v2(db, q.ptr, -1, &stmt, null) == SQLITE_OK);
    assert(sqlite3_step(stmt) == SQLITE_ROW);
    auto first = sqlite3_column_text(stmt, 0);
    assert(has(first, `"model":{"value":"claude-fable-5-1","type":"string"},"effort":{"value":"high","type":"string"}}}`),
           "the newest model and effort, not the first");
    assert(sqlite3_step(stmt) == SQLITE_ROW);
    auto second = sqlite3_column_text(stmt, 0);
    assert(!has(second, `"model"`));
    assert(!has(second, `"effort"`));
    sqlite3_finalize(stmt);
    sqlite3_close(db);
}

version (unittest)
private bool has(const(char)* text, const(char)[] needle) {
    size_t n = 0;
    while (text[n] != 0) n++;
    auto hay = (cast(const(char)*) text)[0 .. n];
    if (needle.length > hay.length) return false;
    foreach (i; 0 .. hay.length - needle.length + 1)
        if (hay[i .. i + needle.length] == needle) return true;
    return false;
}

unittest {
    // Seen in sentry 2026-09-18 09:54:22Z: every sessionless item twice. Two
    // watchers each read it as pending before either had marked it, so the
    // taking is a claim by pid, as it is for timing, and a post that did not
    // land hands the claim back.
    import db : sqlite3_open, sqlite3_close, applySchema, SQLITE_OK;
    import sentry : openItem, Batch;
    sqlite3* db;
    assert(sqlite3_open(":memory:\0".ptr, &db) == SQLITE_OK);
    assert(applySchema(db));

    auto a = openItem(1000, "", "warn", "watcher refused"); a.close();
    auto b = openItem(1001, "sess-o", "info", "control x fired"); b.close();
    assert(leave(db, "", "warn", a, 1000));
    assert(leave(db, "sess-o", "info", b, 1001));

    assert(claimOutbox(db, "sess-o", 111, 0) == 2, "its own and the sessionless one");
    assert(claimOutbox(db, "sess-p", 222, 0) == 0, "the sessionless one is taken");

    Batch!8192 batch;
    assert(claimedInto(db, 111, batch) == 2);
    Batch!8192 none;
    assert(claimedInto(db, 222, none) == 0);

    claimResolved(db, 111, false, 2000);
    assert(claimOutbox(db, "sess-p", 222, 0) == 1, "handed back, the sessionless one goes to the next");
    claimResolved(db, 222, true, 2001);
    assert(claimOutbox(db, "sess-o", 111, 0) == 1, "sess-o's own is still pending");

    // A claimant that died mid-post is gone, and its claim with it.
    static bool nobody(long) { return false; }
    assert(releaseDeadClaims(db, &nobody) == 1);
    assert(claimOutbox(db, "sess-o", 333, 0) == 1, "claimable again");
    sqlite3_close(db);
}

// What the watcher says when there is no sentry dsn: the items left here
// have nowhere to go, and how many of them wait.
struct NoDsn {
    char[160] buf = 0;
    size_t len;
    void put(const(char)[] s) { foreach (c; s) if (len < buf.length) buf[len++] = c; }
    const(char)[] text() return { return buf[0 .. len]; }
}

NoDsn noDsnSaid(sqlite3* db) {
    import db : sqlite3_prepare_v2, sqlite3_step, sqlite3_finalize, sqlite3_column_int64,
                sqlite3_stmt, SQLITE_OK, SQLITE_ROW;

    long pending = 0;
    enum sql = "SELECT COUNT(*) FROM outbox WHERE shipped_at = 0\0";
    sqlite3_stmt* stmt;
    if (sqlite3_prepare_v2(db, sql.ptr, -1, &stmt, null) == SQLITE_OK) {
        if (sqlite3_step(stmt) == SQLITE_ROW) pending = sqlite3_column_int64(stmt, 0);
        sqlite3_finalize(stmt);
    }

    NoDsn said;
    said.put("no sentry dsn is set, so ");
    char[20] digits = 0;
    size_t n = 0;
    if (pending == 0) digits[n++] = '0';
    while (pending > 0 && n < digits.length) { digits[n++] = cast(char)('0' + pending % 10); pending /= 10; }
    foreach_reverse (i; 0 .. n) said.put(digits[i .. i + 1]);
    said.put(" items in the outbox will not ship");
    return said;
}

unittest {
    import db : sqlite3_open, sqlite3_close, applySchema, SQLITE_OK;
    import sentry : openItem;
    import matcher : contains;
    sqlite3* db;
    assert(sqlite3_open(":memory:\0".ptr, &db) == SQLITE_OK);
    assert(applySchema(db));
    auto a = openItem(1000, "s", "info", "x"); a.close();
    auto b = openItem(1001, "s", "info", "y"); b.close();
    assert(leave(db, "s", "info", a, 1000));
    assert(leave(db, "s", "info", b, 1001));
    auto said = noDsnSaid(db);
    assert(contains(said.text(), "no sentry dsn"));
    assert(contains(said.text(), "2 items"));
    sqlite3_close(db);
}

unittest {
    // On 2026-10-03, 999 errors filed under sessions with no watcher had never
    // reached sentry, the oldest from 2026-09-18.
    import db : sqlite3_open, sqlite3_close, applySchema, SQLITE_OK;
    import sentry : openItem;
    sqlite3* db;
    assert(sqlite3_open(":memory:\0".ptr, &db) == SQLITE_OK);
    assert(applySchema(db));

    auto e = openItem(1000, "sess-gone", "error", "ritual.drive.gone"); e.close();
    assert(leave(db, "sess-gone", "error", e, 1000));
    assert(claimOutbox(db, "sess-o", 111, 1000 + STRAY_SEC - 1) == 0, "young, its own watcher may still come");
    assert(claimOutbox(db, "sess-o", 111, 1000 + STRAY_SEC) == 1, "stray, the next watcher takes it");
    sqlite3_close(db);
}
