module stream;

// "today we send data to our own sqlite that we also run decay on"
// "tomorrow i want to send the exact same data to both our local sqlite and also qntx at the same time"
// "by default i dont want to send the tooloutput, in the ground sqlite keep keep (fuller) data longer"
//
// Every attestation a hook writes goes to the QNTX node as well, by the sky,
// a pass's rows as one list in one POST, each under ground's own id — the
// node is idempotent on it, so a lost answer is safe to send again. The row
// goes as it is, except the attributes of the three payload-carrying events,
// which go as decay leaves them: tool_name, file_path, command, original_size. The tool output stays
// in the local store for its decay period and never leaves the machine. A
// write's input goes as well (SKELETON_SQL).
//
// A row's place in the stream is qntx_at, the way an outbox item's is
// shipped_at: 0 pending, -pid claimed by that sky, a unix time when the node
// had it. BEFORE_STREAM marks the rows that were there when the stream began;
// they are never claimed. qntx_status is the last answer: the HTTP status, or
// -code for a transfer libcurl could not make.

import db : sqlite3, sqlite3_prepare_v2, sqlite3_step, sqlite3_finalize, sqlite3_bind_int64,
            sqlite3_bind_text, sqlite3_column_text, sqlite3_column_int64, sqlite3_changes,
            sqlite3_stmt, SQLITE_OK, SQLITE_ROW, SQLITE_TRANSIENT, ZBuf;
// 「[Opus 5.5] The store's schema: db stamps the rows there before the stream with it.」
public import db : BEFORE_STREAM;

// The node refuses a request body larger than this: maxAttestationBody in
// QNTX's server/attestation_handlers.go.
enum NODE_BODY_CAP = 10 * 1024 * 1024;

// "4 can wait for longer even, up to 5m, and be gentle with sending at the start until it catches up"
enum STREAM_WAIT_FIRST = 60;
enum STREAM_WAIT_MOST = 300;

// How much a sky sends and how long it waits. A pass takes `take` rows; one
// the node answered doubles it while the pass was full, and one it did not
// answer puts it back to one row and doubles the wait, up to 5m.
struct Pace {
    long take = 1;
    long wait;
}

// The most rows one pass claims: the claim and the answers each rewrite every
// row they touch under the write lock, and every hook waits behind it.
enum STREAM_TAKE_MOST = 256;

void paceLanded(ref Pace p, bool grow) {
    if (grow) p.take = p.take * 2 > STREAM_TAKE_MOST ? STREAM_TAKE_MOST : p.take * 2;
    p.wait = 0;
}

// "Does not need to be told this often, deploy's are commonplace, so this is expected to happen a lot."
// "Error is the wrong category here"
// 「[Opus 5.5] A pass the node did not take waits longer, up to 5m. Waiting out the node is the design,」
// 「[Opus 5.5] and is said nowhere: the node's outage is the node's (saidToSentry).」
void paceFailed(ref Pace p) {
    p.take = 1;
    if (p.wait == 0) p.wait = STREAM_WAIT_FIRST;
    else p.wait = p.wait * 2 > STREAM_WAIT_MOST ? STREAM_WAIT_MOST : p.wait * 2;
}

// A 2xx landed and a 4xx is the row's or the token's, and asking again changes
// neither; the 4xx row stays pending with its status, for a person to read.
// No answer, a code below zero and a 5xx are asked again after the backoff,
// and so is a 429: the node saying come back later.
// "it should be retryable"
enum TOO_MANY = 429;

// What ground says of a row too big for its stream buffer, in the node's own
// terms: a 4xx, so the row is refused and not asked for again. Ground's, not
// the node's; the reason on the row says so.
enum TOO_LARGE = 413;

// Ground's own words for that refusal, on the row: what requeueOutgrown finds.
enum OUTGROWN = "the row did not fit ground's stream buffer and was not sent";

// Rows ground refused for its own buffer, pending again for a sky whose buffer
// may hold them; one that still does not fit is refused again in its pass.
// Asked once as a sky starts. How many went back.
//
// Found by a read and written by rowid: as one UPDATE it scanned every pending
// row under the write lock, 1.4 million of them, and every hook waited up to
// 10s behind it (2026-11-21).
long requeueOutgrown(sqlite3* db) {
    import db : sqlite3_exec;
    enum find = "SELECT rowid FROM attestations WHERE qntx_at <= 0 AND qntx_at = 0 "
        ~ "AND qntx_status = 413 AND qntx_reason = ?1 LIMIT 4096\0";
    __gshared long[4096] rows;
    size_t n = 0;
    sqlite3_stmt* stmt;
    if (sqlite3_prepare_v2(db, find.ptr, -1, &stmt, null) != SQLITE_OK) return 0;
    sqlite3_bind_text(stmt, 1, OUTGROWN.ptr, cast(int) OUTGROWN.length, SQLITE_TRANSIENT);
    while (n < rows.length && sqlite3_step(stmt) == SQLITE_ROW) rows[n++] = sqlite3_column_int64(stmt, 0);
    sqlite3_finalize(stmt);
    if (n == 0) return 0;

    enum put = "UPDATE attestations SET qntx_status = 0, qntx_reason = '' "
        ~ "WHERE rowid = ?1 AND qntx_at = 0 AND qntx_status = 413\0";
    if (sqlite3_prepare_v2(db, put.ptr, -1, &stmt, null) != SQLITE_OK) return 0;
    import db : sqlite3_reset;
    long back = 0;
    sqlite3_exec(db, "BEGIN IMMEDIATE\0".ptr, null, null, null);
    foreach (r; rows[0 .. n]) {
        sqlite3_bind_int64(stmt, 1, r);
        sqlite3_step(stmt);
        back += sqlite3_changes(db);
        sqlite3_reset(stmt);
    }
    sqlite3_exec(db, "COMMIT\0".ptr, null, null, null);
    sqlite3_finalize(stmt);
    return back;
}

// stream.hold beside the store; NUL-terminated past its length.
const(char)[] holdPath() {
    import db : storeDir;
    __gshared char[4200] buf = 0;
    auto dir = storeDir();
    size_t n = 0;
    foreach (c; dir) if (n < 4096) buf[n++] = c;
    foreach (c; "/stream.hold") buf[n++] = c;
    buf[n] = 0;
    return buf[0 .. n];
}

// Whether the stream is held: the file stands, so no sky sends a row.
bool streamHeld() {
    import core.sys.posix.sys.stat : stat_t, stat;
    stat_t st;
    return stat(holdPath().ptr, &st) == 0;
}

// 「[Opus 5.5] What the node did not serve is asked again: the one classification, http.d's.」
bool retryable(int status) {
    import http : unserved;
    return unserved(status);
}

public import db : REFUSED_SQL;

// The attributes a row is posted with, in the same words decay uses on the
// local copy, so what the node holds and what the store keeps after seven
// days are one shape.
//
// "if you can really determine via the ground namespace data, what the original utterance was, you can also see how the sentence changed over time and what models dealt with it"
//
// A write's input goes too: the words an agent put in a file are what a line is
// known by on the node. They are not the tool's output, which stays home.
enum WRITE_INPUT_CAP = "262144";
enum SKELETON_SQL = "CASE json_extract(predicates, '$[0]') "
    ~ "WHEN 'PostToolUse' THEN CASE WHEN json_extract(attributes, '$.tool_name') IN ('Write', 'Edit', 'MultiEdit', 'NotebookEdit') "
    ~   "AND length(json_extract(attributes, '$.tool_input')) <= " ~ WRITE_INPUT_CAP ~ " "
    ~   "THEN json_object('tool_name', json_extract(attributes, '$.tool_name'), "
    ~   "'file_path', json_extract(attributes, '$.tool_input.file_path'), "
    ~   "'tool_input', json(json_extract(attributes, '$.tool_input')), "
    ~   "'original_size', length(attributes), "
    ~   "'lines', json_extract(attributes, '$.lines'), "
    ~   "'sketch', json_extract(attributes, '$.sketch'), "
    ~   "'duration_ms', json_extract(attributes, '$.duration_ms')) "
    ~   "ELSE json_object('tool_name', json_extract(attributes, '$.tool_name'), "
    ~   "'file_path', json_extract(attributes, '$.tool_input.file_path'), "
    ~   "'command', json_extract(attributes, '$.tool_input.command'), "
    ~   "'original_size', length(attributes), "
    ~   "'lines', json_extract(attributes, '$.lines'), "
    ~   "'sketch', json_extract(attributes, '$.sketch'), "
    ~   "'duration_ms', json_extract(attributes, '$.duration_ms')) END "
    ~ "WHEN 'PreToolUse' THEN json_object('tool_name', json_extract(attributes, '$.tool_name'), "
    ~   "'file_path', json_extract(attributes, '$.tool_input.file_path'), "
    ~   "'command', json_extract(attributes, '$.tool_input.command'), "
    ~   "'original_size', length(attributes)) "
    ~ "WHEN 'SubagentStop' THEN json_object('session_id', json_extract(attributes, '$.session_id'), "
    ~   "'original_size', length(attributes)) "
    ~ "ELSE attributes END";

// Claim up to `take` pending rows for this sky. Any sky takes any row: the
// UPDATE is the race, and sqlite runs one at a time.
//
// The read inside runs under the write lock, so it has to go by the index.
// idx_attestations_stream is partial, qntx_at <= 0, and a WHERE that says
// only qntx_at = 0 does not prove that to the planner: it walked every row
// of the table, 480 thousand of them, from each sky every two seconds, and
// every hook waited its busy timeout behind it. Sentry showed the day it
// began, 2026-09-21, the day the stream landed.
// "PreToolUse really used to run under 50ms"
enum CLAIM_SQL = "UPDATE attestations SET qntx_at = -?1 WHERE rowid IN (SELECT rowid FROM attestations "
    ~ "WHERE qntx_at <= 0 AND qntx_at = 0 AND NOT " ~ REFUSED_SQL ~ " ORDER BY rowid LIMIT ?2)";

unittest {
    import db : sqlite3_open, sqlite3_close, applySchema, sqlite3_column_text;
    sqlite3* db;
    assert(sqlite3_open(":memory:\0".ptr, &db) == SQLITE_OK);
    assert(applySchema(db));

    enum plan = "EXPLAIN QUERY PLAN " ~ CLAIM_SQL ~ "\0";
    sqlite3_stmt* stmt;
    assert(sqlite3_prepare_v2(db, plan.ptr, -1, &stmt, null) == SQLITE_OK);
    sqlite3_bind_int64(stmt, 1, 1);
    sqlite3_bind_int64(stmt, 2, 10);
    bool byIndex = false;
    while (sqlite3_step(stmt) == SQLITE_ROW) {
        auto text = sqlite3_column_text(stmt, 3);
        size_t n = 0;
        while (text[n] != 0) n++;
        auto detail = (cast(const(char)*) text)[0 .. n];
        assert(!contains(detail, "SCAN attestations"), "the claim walked the whole table under the write lock");
        if (contains(detail, "idx_attestations_stream_open")) byIndex = true;
    }
    sqlite3_finalize(stmt);
    assert(byIndex, "the claim reads by idx_attestations_stream_open, which holds no refused row");
    sqlite3_close(db);
}

long claimStream(sqlite3* db, long pid, long take) {
    enum sql = CLAIM_SQL ~ "\0";
    sqlite3_stmt* stmt;
    if (sqlite3_prepare_v2(db, sql.ptr, -1, &stmt, null) != SQLITE_OK) return 0;
    sqlite3_bind_int64(stmt, 1, pid);
    sqlite3_bind_int64(stmt, 2, take);
    sqlite3_step(stmt);
    sqlite3_finalize(stmt);
    return sqlite3_changes(db);
}

// A row's body, whole. `over` says when one did not fit, and such a row is not
// posted cut. The body went through a 4096-byte buffer for a week: 89 rows
// reached the node cut mid-JSON and were refused.
// "every line of every session goes from ground, through the sky, to k"
// A transcript line is a row too, and 379 of this machine's were larger than
// the 272 KB a row could be (2026-11-21, largest 1.34 MB): a row is as large
// as the node takes a list, so it goes alone in one if it must.
enum STREAM_BODY_CAP = NODE_BODY_CAP - 2;

struct Body {
    char[STREAM_BODY_CAP] data = 0;
    size_t len;
    bool over;
    void reset() { len = 0; over = false; }
    void put(const(char)[] s) {
        foreach (c; s) { if (len < data.length) data[len++] = c; else over = true; }
    }
    const(char)[] slice() const return { return data[0 .. len]; }
}

// One claimed row as the node takes it: the body to POST, and the row it is.
struct Claimed {
    long rowid;
    Body body_;
}

// The next claimed row of this sky into `c`, false when there are none left.
// The body is built by sqlite: the id, the four slots, the timestamp as unix
// seconds, the source, and the attributes as SKELETON_SQL leaves them.
enum NEXT_CLAIMED_SQL = "SELECT rowid, json_object('id', id, 'subjects', json(subjects), 'predicates', json(predicates), "
    ~ "'contexts', json(contexts), 'actors', json(actors), "
    ~ "'timestamp', CAST(strftime('%s', timestamp) AS INTEGER), 'source', source, "
    ~ "'attributes', json(" ~ SKELETON_SQL ~ ")) "
    ~ "FROM attestations WHERE qntx_at <= 0 AND qntx_at = -?1 AND rowid > ?2 ORDER BY rowid LIMIT 1\0";

bool nextClaimed(sqlite3* db, long pid, long after, ref Claimed c) {
    enum sql = NEXT_CLAIMED_SQL;
    sqlite3_stmt* stmt;
    if (sqlite3_prepare_v2(db, sql.ptr, -1, &stmt, null) != SQLITE_OK) return false;
    sqlite3_bind_int64(stmt, 1, pid);
    sqlite3_bind_int64(stmt, 2, after);
    bool found = false;
    if (sqlite3_step(stmt) == SQLITE_ROW) {
        c.rowid = sqlite3_column_int64(stmt, 0);
        c.body_.reset();
        auto text = sqlite3_column_text(stmt, 1);
        if (text !is null) {
            size_t n = 0;
            while (text[n] != 0) n++;
            c.body_.put((cast(const(char)*) text)[0 .. n]);
            found = true;
        }
    }
    sqlite3_finalize(stmt);
    return found;
}

// How much of the node's reason is kept on the row.
enum REASON_CAP = 300;

// What the node answered for one row. Landed: the time. Not landed: the row
// is pending again, carrying the status and the node's words for it; a 4xx
// keeps it out of the next claim.
void rowResolved(sqlite3* db, long rowid, int status, bool landed, long now,
                 const(char)[] reason = "") {
    enum sql = "UPDATE attestations SET qntx_at = ?1, qntx_status = ?2, qntx_reason = ?4 WHERE rowid = ?3\0";
    sqlite3_stmt* stmt;
    if (sqlite3_prepare_v2(db, sql.ptr, -1, &stmt, null) != SQLITE_OK) return;
    if (reason.length > REASON_CAP) reason = reason[0 .. REASON_CAP];
    sqlite3_bind_int64(stmt, 1, landed ? now : 0);
    sqlite3_bind_int64(stmt, 2, status);
    sqlite3_bind_int64(stmt, 3, rowid);
    sqlite3_bind_text(stmt, 4, reason.ptr, cast(int) reason.length, SQLITE_TRANSIENT);
    sqlite3_step(stmt);
    sqlite3_finalize(stmt);
}

// The node's reason on a row, as rowResolved left it; empty when none.
const(char)[] reasonOf(sqlite3* db, long rowid) {
    __gshared char[REASON_CAP] buf = 0;
    size_t n;
    enum sql = "SELECT qntx_reason FROM attestations WHERE rowid = ?1\0";
    sqlite3_stmt* stmt;
    if (sqlite3_prepare_v2(db, sql.ptr, -1, &stmt, null) != SQLITE_OK) return "";
    sqlite3_bind_int64(stmt, 1, rowid);
    if (sqlite3_step(stmt) == SQLITE_ROW) {
        auto text = sqlite3_column_text(stmt, 0);
        if (text !is null)
            while (text[n] != 0 && n < buf.length) { buf[n] = text[n]; n++; }
    }
    sqlite3_finalize(stmt);
    return buf[0 .. n];
}

// Rows still claimed by this sky when its pass ends are handed back.
enum RELEASE_SQL = "UPDATE attestations SET qntx_at = 0 WHERE qntx_at <= 0 AND qntx_at = -?1\0";

void claimReleased(sqlite3* db, long pid) {
    enum sql = RELEASE_SQL;
    sqlite3_stmt* stmt;
    if (sqlite3_prepare_v2(db, sql.ptr, -1, &stmt, null) != SQLITE_OK) return;
    sqlite3_bind_int64(stmt, 1, pid);
    sqlite3_step(stmt);
    sqlite3_finalize(stmt);
}

// Does the planner reach this statement through the named index? The partial
// index on qntx_at covers rows at or below zero, and a bound parameter does
// not tell the planner it is negative: without the index term, every claim
// release scanned 490k rows under the write lock. 3.2s on 2026-09-26.
bool planUsesIndex(sqlite3* db, const(char)* sql, const(char)[] index) {
    import db : sqlite3_column_text;
    import scan : contains;
    __gshared char[8192] explain = 0;
    size_t n = 0;
    void put(const(char)[] s) { foreach (ch; s) if (n < explain.length - 1) explain[n++] = ch; }
    put("EXPLAIN QUERY PLAN ");
    size_t len = 0;
    while (sql[len] != 0) len++;
    put(sql[0 .. len]);
    explain[n] = 0;
    sqlite3_stmt* stmt;
    if (sqlite3_prepare_v2(db, explain.ptr, -1, &stmt, null) != SQLITE_OK) return false;
    bool used = false;
    while (sqlite3_step(stmt) == SQLITE_ROW) {
        auto text = sqlite3_column_text(stmt, 3);
        if (text is null) continue;
        size_t tl = 0;
        while (text[tl] != 0) tl++;
        if (contains(text[0 .. tl], index)) used = true;
    }
    sqlite3_finalize(stmt);
    return used;
}

unittest {
    import db : sqlite3_open, sqlite3_close, applySchema;
    sqlite3* db;
    assert(sqlite3_open(":memory:\0".ptr, &db) == SQLITE_OK);
    assert(applySchema(db));
    assert(planUsesIndex(db, RELEASE_SQL.ptr, "idx_attestations_stream"),
           "releasing a claim must not scan the table");
    assert(planUsesIndex(db, NEXT_CLAIMED_SQL.ptr, "idx_attestations_stream"),
           "the next claimed row must not scan the table");
    import outbox : HOLDERS_SQL;
    assert(planUsesIndex(db, HOLDERS_SQL!("attestations", "qntx_at").ptr, "idx_attestations_stream"),
           "listing claim holders must not scan the table");
    sqlite3_close(db);
}

// A claim held by a sky that is gone is nobody's; BEFORE_STREAM is positive
// and never a claim.
long releaseDeadClaims(sqlite3* db, bool function(long) alive) {
    import outbox : releaseDead;
    return releaseDead!("attestations", "qntx_at")(db, alive);
}

// How many rows wait, and how many carry a 4xx nobody will retry.
struct Standing {
    long pending;
    long refused;
}

Standing standing(sqlite3* db) {
    Standing s;
    enum sql = "SELECT SUM(qntx_at = 0 AND NOT " ~ REFUSED_SQL ~ "), "
        ~ "SUM(qntx_at = 0 AND " ~ REFUSED_SQL ~ ") "
        ~ "FROM attestations WHERE qntx_at <= 0\0";
    sqlite3_stmt* stmt;
    if (sqlite3_prepare_v2(db, sql.ptr, -1, &stmt, null) != SQLITE_OK) return s;
    if (sqlite3_step(stmt) == SQLITE_ROW) {
        s.pending = sqlite3_column_int64(stmt, 0);
        s.refused = sqlite3_column_int64(stmt, 1);
    }
    sqlite3_finalize(stmt);
    return s;
}

// "when we lose T ritual observability."
// "for long enough, and we know nothing is getting sent to K"
// 「[Fable 5.2] The time of the oldest row that waits, in unix seconds; 0 where none does. Sky is asked」
// 「[Fable 5.2] nothing (behind.d): the wait a sky counts goes when the sky does, and a row keeps its time.」
enum WAITING_SINCE_SQL = "SELECT CAST(strftime('%s', timestamp) AS INTEGER) FROM attestations "
    ~ "WHERE qntx_at <= 0 AND qntx_at = 0 AND NOT " ~ REFUSED_SQL ~ " ORDER BY rowid LIMIT 1\0";

long waitingSince(sqlite3* db) {
    sqlite3_stmt* stmt;
    if (sqlite3_prepare_v2(db, WAITING_SINCE_SQL.ptr, -1, &stmt, null) != SQLITE_OK) return 0;
    long since = 0;
    if (sqlite3_step(stmt) == SQLITE_ROW) since = sqlite3_column_int64(stmt, 0);
    sqlite3_finalize(stmt);
    return since;
}

unittest {
    import db : sqlite3_open, sqlite3_close, applySchema, attestEventAt;
    sqlite3* db;
    assert(sqlite3_open(":memory:\0".ptr, &db) == SQLITE_OK);
    assert(applySchema(db));
    assert(waitingSince(db) == 0, "nothing waits in a store nothing was written to");

    attestEventAt(db, "Stop", "/tmp", "sess-w", `{"session_id":"sess-w","n":1}`, "2026-12-22T09:00:00Z", 1);
    attestEventAt(db, "Stop", "/tmp", "sess-w", `{"session_id":"sess-w","n":2}`, "2026-12-22T09:10:00Z", 2);
    auto first = waitingSince(db);
    assert(first > 0, "a row that has not left waits since its own time");

    // 「[Fable 5.2] The first row lands: what waits now waits since the second row's time.」
    rowResolved(db, 1, 201, true, first + 60);
    assert(waitingSince(db) == first + 600);

    // 「[Fable 5.2] A row the node refused is not waited for.」
    rowResolved(db, 2, 400, false, first + 60, "bad");
    assert(waitingSince(db) == 0);

    assert(planUsesIndex(db, WAITING_SINCE_SQL.ptr, "idx_attestations_stream"),
           "the oldest row that waits must not scan the table");
    sqlite3_close(db);
}

// The claimed rows as one list, in rowid order, as far as `into` holds them.
// A row that would take the list past `into` stops it there: it and the rows
// after it stay claimed until the pass releases them, and go in a later pass.
struct Built {
    size_t len;
    long rows;
    bool byteFull;
}

Built buildBatch(sqlite3* db, long pid, long now, char[] into) {
    Built b;
    if (into.length < 2) return b;
    into[b.len++] = '[';
    long after = 0;
    __gshared Claimed c;
    while (nextClaimed(db, pid, after, c)) {
        after = c.rowid;
        // A row that did not fit is not sent cut, and nothing here can make it
        // fit: refused by ground itself, with the reason, and out of the claim.
        if (c.body_.over) {
            rowResolved(db, c.rowid, TOO_LARGE, false, now, OUTGROWN);
            continue;
        }
        auto row = c.body_.slice();
        auto need = (b.rows > 0 ? 1 : 0) + row.length + 1;
        if (b.len + need > into.length) {
            b.byteFull = true;
            break;
        }
        if (b.rows > 0) into[b.len++] = ',';
        foreach (ch; row) into[b.len++] = ch;
        b.rows++;
    }
    into[b.len++] = ']';
    return b;
}

// The next row this sky holds after `after`, by rowid alone.
enum NEXT_ROWID_SQL = "SELECT rowid FROM attestations WHERE qntx_at <= 0 AND qntx_at = -?1 AND rowid > ?2 "
    ~ "ORDER BY rowid LIMIT 1\0";

private long nextClaimedRowid(sqlite3* db, long pid, long after) {
    sqlite3_stmt* stmt;
    if (sqlite3_prepare_v2(db, NEXT_ROWID_SQL.ptr, -1, &stmt, null) != SQLITE_OK) return 0;
    sqlite3_bind_int64(stmt, 1, pid);
    sqlite3_bind_int64(stmt, 2, after);
    long rowid = 0;
    if (sqlite3_step(stmt) == SQLITE_ROW) rowid = sqlite3_column_int64(stmt, 0);
    sqlite3_finalize(stmt);
    return rowid;
}

// One answer of the node's batch reply: {"results":[{"status":N,"answer":{..}},..]}.
// `at` is 0 before the first, and is moved past each answer read.
struct Answer {
    int status;
    const(char)[] text;
}

bool nextAnswer(const(char)[] reply, ref size_t at, ref Answer a) {
    import scan : indexOf;
    if (at == 0) {
        enum open = `"results":[`;
        auto found = indexOf(reply, open);
        if (found < 0) return false;
        at = cast(size_t) found + open.length;
    }
    while (at < reply.length && (reply[at] == ' ' || reply[at] == ',' || reply[at] == '\n')) at++;
    if (at >= reply.length || reply[at] != '{') return false;

    // The answer object, brace-matched outside strings.
    size_t end = at;
    int depth = 0;
    bool inString = false;
    for (; end < reply.length; end++) {
        auto c = reply[end];
        if (inString) {
            if (c == '\\') { end++; continue; }
            if (c == '"') inString = false;
            continue;
        }
        if (c == '"') inString = true;
        else if (c == '{') depth++;
        else if (c == '}' && --depth == 0) break;
    }
    if (end >= reply.length) return false;
    auto obj = reply[at .. end];
    at = end + 1;

    enum statusKey = `"status":`;
    auto s = indexOf(obj, statusKey);
    if (s < 0) return false;
    a.status = 0;
    foreach (c; obj[cast(size_t) s + statusKey.length .. $]) {
        if (c < '0' || c > '9') break;
        a.status = a.status * 10 + (c - '0');
    }
    enum answerKey = `"answer":`;
    auto t = indexOf(obj, answerKey);
    a.text = t < 0 ? "" : obj[cast(size_t) t + answerKey.length .. $];
    return true;
}

// The rows a batch carried, each resolved by its own answer, in the order
// sent. `short_` is a reply that ran out of answers before the rows did; the
// rows past it stay claimed, for the pass to release.
struct Resolved {
    long landed;
    bool retry;
    bool short_;
    int lastStatus;
}

Resolved resolveBatch(sqlite3* db, long pid, long rows, const(char)[] reply, long now) {
    Resolved r;
    size_t at = 0;
    long after = 0;
    // One write for every answer: each row on its own took the write lock once
    // per row, and every hook waited behind the queue of them.
    import db : sqlite3_exec;
    auto inTx = sqlite3_exec(db, "BEGIN IMMEDIATE\0".ptr, null, null, null) == SQLITE_OK;
    scope (exit) if (inTx) sqlite3_exec(db, "COMMIT\0".ptr, null, null, null);
    foreach (i; 0 .. rows) {
        auto rowid = nextClaimedRowid(db, pid, after);
        if (rowid == 0) break;
        after = rowid;
        Answer a;
        if (!nextAnswer(reply, at, a)) {
            r.short_ = true;
            break;
        }
        auto landed = a.status >= 200 && a.status < 300;
        rowResolved(db, rowid, a.status, landed, now, landed ? "" : a.text);
        r.lastStatus = a.status;
        if (landed) r.landed++;
        else if (retryable(a.status)) r.retry = true;
    }
    return r;
}

// What one pass came to. `odd` is a reply that is not an outage: a 4xx for
// the whole list, an answer too large to read, or fewer answers than rows.
struct Pass {
    bool sent;
    bool ok;
    bool grow;
    bool odd;
    int status;
    char[300] whyBuf = 0;
    size_t whyLen;
    const(char)[] why() const return { return whyBuf[0 .. whyLen]; }
    void say(const(char)[] s) { foreach (c; s) if (whyLen < whyBuf.length) whyBuf[whyLen++] = c; }
}

// 「[Opus 5.5] saidToSentry is a pass that is ground's to say: a reply that is no outage. One the node」
// 「[Opus 5.5] did not serve is the node's, however long it lasts, and the rows wait it out.」
bool saidToSentry(const ref Pass p) {
    return p.odd;
}

// One pass: claim at the pace, post the list, resolve each row by its answer.
// Rows a pass did not resolve go back. Not ok is what the caller waits on.
Pass streamPass(sqlite3* db, const(char)[] url, long pid, long now,
                long take, ref long posted) {
    import http : httpPostInto, ToNode;
    Pass p;
    p.ok = true;

    auto claimed = claimStream(db, pid, take);
    if (claimed == 0) return p;

    __gshared char[NODE_BODY_CAP] batch = "";
    auto built = buildBatch(db, pid, now, batch[]);
    if (built.rows == 0) {
        claimReleased(db, pid);
        return p;
    }
    p.sent = true;

    __gshared ZBuf endpoint;
    endpoint.reset();
    endpoint.put(url);
    endpoint.put("/api/attestations");

    // Each answer is a few words about one row, so the reply is smaller than
    // the list; a reply that is not is said, not read cut.
    __gshared char[NODE_BODY_CAP] reply = "";
    auto r = httpPostInto(endpoint.slice(), batch[0 .. built.len], ToNode(), reply[], 10);
    p.status = r.status > 0 ? r.status : -r.code;

    if (r.overran) {
        p.ok = false;
        p.odd = true;
        p.say("the node's answer to the list was larger than ground reads");
    } else if (r.status == 200) {
        auto res = resolveBatch(db, pid, built.rows, reply[0 .. r.len], now);
        posted += res.landed;
        p.ok = !res.retry && !res.short_;
        if (res.retry) p.status = res.lastStatus;
        if (res.short_) {
            p.odd = true;
            p.say("the node answered fewer results than the rows it was sent: ");
            p.say(reply[0 .. r.len]);
        }
        p.grow = p.ok && claimed == take && !built.byteFull;
    } else {
        // No answer, a 5xx or a 429 is an outage and the rows wait it out.
        // Any other 4xx for the whole list is the token or the request, and
        // is said.
        p.ok = false;
        if (!retryable(r.status)) {
            p.odd = true;
            p.say(reply[0 .. r.len]);
        } else if (r.status == 0) {
            p.say(r.why());
        } else {
            p.say(reply[0 .. r.len]);
        }
    }
    claimReleased(db, pid);
    return p;
}

unittest {
    // book: stream-sqlite3_open
    import db : sqlite3_open, sqlite3_close, sqlite3_exec, applySchema, attestEventAt;
    sqlite3* db;
    assert(sqlite3_open(":memory:\0".ptr, &db) == SQLITE_OK);
    assert(applySchema(db));

    assert(claimStream(db, 111, 10) == 0, "nothing written is nothing pending");

    // A PostToolUse row with its output whole, and a Stop row.
    attestEventAt(db, "PostToolUse", "/tmp", "sess-s",
        `{"session_id":"sess-s","tool_name":"Bash","tool_input":{"command":"ls -la"},"tool_response":{"stdout":"a very long listing"},"duration_ms":1711}`,
        "2026-09-19T09:03:25Z", 34348);
    attestEventAt(db, "Stop", "/tmp", "sess-s", `{"session_id":"sess-s","stop_hook_active":false}`,
        "2026-09-19T09:03:26Z", 34349);

    assert(claimStream(db, 111, 10) == 2);
    assert(claimStream(db, 222, 10) == 0, "a second sky finds nothing left to claim");

    // The body is ground's row as the node takes it.
    __gshared Claimed c;
    assert(nextClaimed(db, 111, 0, c));
    auto body_ = c.body_.slice();
    assert(contains(body_, `"id":"ground:payload:PostToolUse:2026-09-19T09:03:25Z:34348"`));
    assert(contains(body_, `"predicates":["PostToolUse"]`));
    assert(contains(body_, `"contexts":["session:sess-s"]`));
    assert(contains(body_, `"actors":["ground"]`));
    assert(contains(body_, `"timestamp":1789808605`), "the second as a number, as the node reads it");
    // "by default i dont want to send the tooloutput"
    assert(contains(body_, `"tool_name":"Bash"`));
    assert(contains(body_, `"command":"ls -la"`));
    assert(contains(body_, `"original_size":`));
    // QNTX #1068, Phase 3: a tool's own cost goes with it.
    assert(contains(body_, `"duration_ms":1711`), "what the tool took is sent");
    assert(!contains(body_, "a very long listing"), "the output stays home");
    assert(!contains(body_, "tool_response"));
    assert(!contains(body_, `"tool_input"`), "a command's input is its command");

    __gshared Claimed d;
    assert(nextClaimed(db, 111, c.rowid, d));
    assert(contains(d.body_.slice(), `"stop_hook_active":false`), "everything else goes whole");
    __gshared Claimed e;
    assert(!nextClaimed(db, 111, d.rowid, e));

    // A row goes whole or not at all. The body went through a 4096-byte
    // buffer for a week and 89 rows reached the node cut mid-JSON: every
    // pasted prompt over 4KB, every rite row, refused 400 and never retried.
    // A hook's payload is at most readStdin's 256KB, so a row always fits.
    {
        enum head = `{"session_id":"sess-s","prompt":"`;
        enum tail = `TAILMARK"}`;
        __gshared char[200_000 + head.length + tail.length] payload = 'x';
        payload[0 .. head.length] = head;
        payload[$ - tail.length .. $] = tail;
        attestEventAt(db, "UserPromptSubmit", "/tmp", "sess-s", payload[], "2026-09-19T09:03:27Z", 34350);
        assert(claimStream(db, 555, 10) == 1);
        __gshared Claimed w;
        assert(nextClaimed(db, 555, 0, w));
        assert(!w.body_.over, "a 200KB row fits");
        assert(contains(w.body_.slice(), "TAILMARK"), "and goes whole");
        rowResolved(db, w.rowid, 201, true, 5000);
        claimReleased(db, 555);
    }

    // Landed is the time; refused by the node is pending with its status and
    // out of the next claim; unreachable is pending and claimed again.
    rowResolved(db, c.rowid, 201, true, 5000);
    rowResolved(db, d.rowid, 403, false, 5000);
    // The node's reason stays on the row. A status alone told nobody why 89
    // rows were refused; the reason was in the reply and thrown away.
    rowResolved(db, d.rowid, 400, false, 5000, "Invalid request body: unexpected EOF");
    assert(reasonOf(db, d.rowid) == "Invalid request body: unexpected EOF");
    rowResolved(db, d.rowid, 403, false, 5000);
    assert(claimStream(db, 111, 10) == 0, "a 4xx is not asked again");
    rowResolved(db, d.rowid, 503, false, 5000);
    assert(claimStream(db, 111, 10) == 1, "a 5xx is");
    claimReleased(db, 111);
    rowResolved(db, d.rowid, 429, false, 5000);
    assert(claimStream(db, 111, 10) == 1, "and a 429 is");
    claimReleased(db, 111);
    assert(standing(db).pending == 1 && standing(db).refused == 0, "a 429 is pending, not refused");

    auto s = standing(db);
    assert(s.pending == 1 && s.refused == 0);
    rowResolved(db, d.rowid, 400, false, 5000);
    s = standing(db);
    assert(s.pending == 0 && s.refused == 1);

    // A claim by a sky that died is freed; a landed row and a BEFORE_STREAM
    // row are not claims and are not touched.
    rowResolved(db, d.rowid, 0, false, 0);
    assert(claimStream(db, 333, 10) == 1);
    static bool nobody(long) { return false; }
    assert(releaseDeadClaims(db, &nobody) == 1);
    assert(claimStream(db, 444, 10) == 1, "claimable again");
    sqlite3_close(db);
}

unittest {
    // book: stream-retryable
    assert(retryable(0), "no answer");
    assert(retryable(-7), "libcurl could not connect");
    assert(retryable(500));
    assert(retryable(503));
    assert(!retryable(400));
    assert(!retryable(403));
    // "it should be retryable"
    assert(retryable(429), "the node is slow and this token sends the most; come back after Retry-After");
    assert(!retryable(201), "landed is not retried either; it is done");
}

unittest {
    // "be gentle with sending at the start until it catches up"
    // book: stream-p
    Pace p;
    assert(p.take == 1, "a sky starts with one row");
    paceLanded(p, true);
    assert(p.take == 2);
    paceLanded(p, true);
    assert(p.take == 4);
    paceLanded(p, false);
    assert(p.take == 4, "caught up, so the next pass is no larger");

    // "4 can wait for longer even, up to 5m"
    paceFailed(p);
    assert(p.take == 1, "a failed post is gentle again");
    assert(p.wait == 60);
    paceFailed(p);
    assert(p.wait == 120);
    paceFailed(p);
    assert(p.wait == 240);
    // "Does not need to be told this often, deploy's are commonplace"
    paceFailed(p);
    assert(p.wait == 300, "the wait reaches 5m");
    paceFailed(p);
    assert(p.wait == 300, "and stays there");

    paceLanded(p, true);
    assert(p.wait == 0 && p.take == 2, "a post that lands ends the waiting");
    paceFailed(p);
    assert(p.wait == 60, "and the next outage starts from the first wait");
}

// "Error is the wrong category here"
// 「[Opus 5.5] A pass the node did not serve is the node's, however long it lasts; a reply that is no」
// 「[Opus 5.5] outage, a 4xx for the list or an answer ground could not read, is ground's to say.」
unittest {
    Pass away;
    away.status = 503;
    assert(!saidToSentry(away), "the node's outage was said as ground's");
    Pass gone;
    gone.status = -28;
    assert(!saidToSentry(gone), "a timeout was said as ground's");
    Pass refused;
    refused.status = 401;
    refused.odd = true;
    assert(saidToSentry(refused), "a refusal of the list went unsaid");
}

unittest {
    // book: stream-sqlite3_open-2
    import db : sqlite3_open, sqlite3_close, applySchema, attestEventAt;
    sqlite3* db;
    assert(sqlite3_open(":memory:\0".ptr, &db) == SQLITE_OK);
    assert(applySchema(db));
    attestEventAt(db, "Stop", "/tmp", "sess-b", `{"session_id":"sess-b","n":1}`, "2026-10-02T09:00:01Z", 1);
    attestEventAt(db, "Stop", "/tmp", "sess-b", `{"session_id":"sess-b","n":2}`, "2026-10-02T09:00:02Z", 2);
    attestEventAt(db, "Stop", "/tmp", "sess-b", `{"session_id":"sess-b","n":3}`, "2026-10-02T09:00:03Z", 3);

    assert(claimStream(db, 7, 2) == 2, "a pass claims as many as its pace");
    __gshared char[100_000] into = 0;
    auto b = buildBatch(db, 7, 5000, into[]);
    assert(b.rows == 2 && !b.byteFull);
    auto sent = into[0 .. b.len];
    // "the 2s can move to 5s and just collect everything in that 5s and send it always, like it still does but batch them"
    assert(sent[0] == '[' && sent[$ - 1] == ']', "one list");
    assert(contains(sent, `"n":1`) && contains(sent, `"n":2`));
    assert(contains(sent, "},{"), "the rows as the node takes each one, side by side");
    claimReleased(db, 7);

    // The node's limit: a row that would take the list past it waits for
    // the next pass, still pending.
    assert(claimStream(db, 7, 3) == 3);
    __gshared Claimed first;
    assert(nextClaimed(db, 7, 0, first));
    auto one = buildBatch(db, 7, 5000, into[0 .. first.body_.len + 2]);
    assert(one.rows == 1 && one.byteFull);
    assert(one.len == first.body_.len + 2);
    assert(into[0] == '[' && into[one.len - 1] == ']');
    assert(into[1 .. one.len - 1] == first.body_.slice(), "the first row whole, alone");
    claimReleased(db, 7);
    assert(claimStream(db, 7, 10) == 3, "nothing was lost to the limit");

    // Each row by its own answer, in the order sent.
    auto all = buildBatch(db, 7, 5000, into[]);
    assert(all.rows == 3);
    __gshared Claimed second;
    assert(nextClaimed(db, 7, first.rowid, second));
    enum reply = `{"results":[{"status":201,"answer":{"id":"a","status":"created"}},`
        ~ `{"status":400,"answer":{"error":"subjects must not be empty"}},`
        ~ `{"status":503,"answer":{"error":"busy"}}]}` ~ "\n";
    auto r = resolveBatch(db, 7, all.rows, reply, 6000);
    assert(r.landed == 1);
    assert(r.retry, "a 5xx is asked again");
    assert(!r.short_);
    assert(reasonOf(db, second.rowid) == `{"error":"subjects must not be empty"}`, "the node's words on the row");
    claimReleased(db, 7);
    assert(claimStream(db, 8, 10) == 1, "landed and refused are out of the next claim; the 5xx is in it");

    // Fewer answers than rows: the rows without one stay pending.
    auto again = buildBatch(db, 8, 6000, into[]);
    assert(again.rows == 1);
    auto none = resolveBatch(db, 8, again.rows, `{"results":[]}`, 7000);
    assert(none.short_ && none.landed == 0);
    claimReleased(db, 8);
    assert(claimStream(db, 9, 10) == 1);
    sqlite3_close(db);
}

unittest {
    import db : sqlite3_open, sqlite3_close, applySchema;
    sqlite3* db;
    assert(sqlite3_open(":memory:\0".ptr, &db) == SQLITE_OK);
    assert(applySchema(db));
    assert(planUsesIndex(db, NEXT_ROWID_SQL.ptr, "idx_attestations_stream"),
           "walking the claimed rows to resolve them must not scan the table");
    sqlite3_close(db);
}

unittest {
    // QNTX #1068's audit of sky: a row too big for the stream buffer was asked
    // for again every pass and never sent. It is ground's refusal, said once,
    // counted as refused, and out of every later claim.
    import db : sqlite3_open, sqlite3_close, applySchema, attestEventAt;
    sqlite3* db;
    assert(sqlite3_open(":memory:\0".ptr, &db) == SQLITE_OK);
    assert(applySchema(db));
    enum head = `{"session_id":"sess-big","prompt":"`;
    enum tail = `"}`;
    __gshared char[STREAM_BODY_CAP + 4096] big = 'y';
    big[0 .. head.length] = head;
    big[$ - tail.length .. $] = tail;
    attestEventAt(db, "UserPromptSubmit", "/tmp", "sess-big", big[], "2026-10-04T12:00:00Z", 4242);

    assert(claimStream(db, 31, 10) == 1);
    __gshared char[4096] into = 0;
    auto b = buildBatch(db, 31, 6000, into[]);
    assert(b.rows == 0, "nothing of it is sent");
    claimReleased(db, 31);
    assert(claimStream(db, 32, 10) == 0, "and it is not asked for again");
    assert(standing(db).refused == 1 && standing(db).pending == 0, "it is counted as refused");
    sqlite3_close(db);
}

version (unittest)
private bool contains(const(char)[] hay, const(char)[] needle) {
    if (needle.length > hay.length) return false;
    foreach (i; 0 .. hay.length - needle.length + 1)
        if (hay[i .. i + needle.length] == needle) return true;
    return false;
}

// A write goes with its words and without its output.
unittest {
    import db : sqlite3_open, sqlite3_close, applySchema, attestEventAt;
    sqlite3* db;
    assert(sqlite3_open(":memory:\0".ptr, &db) == SQLITE_OK);
    assert(applySchema(db));
    attestEventAt(db, "PostToolUse", "/tmp", "sess-w",
        `{"session_id":"sess-w","tool_name":"Edit","tool_input":{"file_path":"/tmp/a.md","old_string":"the words before","new_string":"the words after"},"tool_response":{"structuredPatch":"the output of it"},"duration_ms":3}`,
        "2026-09-19T09:03:25Z", 34350);
    assert(claimStream(db, 333, 10) == 1);
    __gshared Claimed c;
    assert(nextClaimed(db, 333, 0, c));
    auto body_ = c.body_.slice();
    assert(contains(body_, `"tool_input":{"file_path":"/tmp/a.md","old_string":"the words before","new_string":"the words after"}`), "a write goes with its words");
    assert(!contains(body_, "the output of it"), "the output stays home");
    sqlite3_close(db);
}

// "every line of every session goes from ground, through the sky, to k"
// Ground's own refusal is of its buffer, and a later ground's is larger: a row
// it refused as too large is sent again by a sky whose buffer holds it. 19
// transcript lines were refused by skies still running a 272 KB buffer.
unittest {
    import db : sqlite3_open, sqlite3_close, applySchema, attestEventAt;
    sqlite3* db;
    assert(sqlite3_open(":memory:\0".ptr, &db) == SQLITE_OK);
    assert(applySchema(db));
    attestEventAt(db, "Stop", "/tmp", "sess-r", `{"session_id":"sess-r","n":1}`, "2026-11-21T10:00:01Z", 1);
    attestEventAt(db, "Stop", "/tmp", "sess-r", `{"session_id":"sess-r","n":2}`, "2026-11-21T10:00:02Z", 2);
    assert(claimStream(db, 5, 10) == 2);
    __gshared Claimed one, two;
    assert(nextClaimed(db, 5, 0, one));
    assert(nextClaimed(db, 5, one.rowid, two));
    rowResolved(db, one.rowid, TOO_LARGE, false, 100, OUTGROWN);
    rowResolved(db, two.rowid, 413, false, 100, `{"error":"the node's own"}`);
    claimReleased(db, 5);
    assert(claimStream(db, 6, 10) == 0, "both refused");

    assert(requeueOutgrown(db) == 1, "ground's own refusal is asked again");
    assert(claimStream(db, 7, 10) == 1, "and claimed by the next pass");
    claimReleased(db, 7);
    assert(standing(db).refused == 1, "the node's refusal stands");
    sqlite3_close(db);
}

// A backlog of 1.4 million rows doubled a pass's claim without end, and the
// claim and its answers held the store's write lock for up to 15s while every
// hook waited (2026-11-21). A pass claims at most STREAM_TAKE_MOST rows.
unittest {
    Pace p;
    foreach (i; 0 .. 40) paceLanded(p, true);
    assert(p.take == STREAM_TAKE_MOST, "the claim stops growing at its ceiling");
}

// "its really important the stream ground produces stops hammering the box"
// 「[Opus 5.6] When the skies send next, and at what pace: one turn for all of them, kept beside the」
// 「[Opus 5.6] store as stream-turn. Each sky sending for itself, the 45 on l put 2.7 lines in a post」
// 「[Opus 5.6] on 2026-12-25, and each asked after a node that was away.」
struct Turn {
    Pace pace;
    long next;
}

// 「[Opus 5.6] One post in this many seconds, from all the skies of a store together.」
enum STREAM_EVERY = 5;

// 「[Opus 5.6] A turn as it is kept: next, take and wait. What is not one is a turn that is due.」
Turn turnOf(const(char)[] content) {
    long[3] v;
    size_t k = 0;
    bool digit = false;
    foreach (c; content) {
        if (c >= '0' && c <= '9') {
            if (k == v.length || v[k] > long.max / 10 - 1) return Turn.init;
            v[k] = v[k] * 10 + (c - '0');
            digit = true;
        } else if (c == ' ' || c == '\n') {
            if (!digit) return Turn.init;
            digit = false;
            k++;
        } else return Turn.init;
    }
    if (digit || k != v.length) return Turn.init;
    if (v[1] < 1 || v[1] > STREAM_TAKE_MOST || v[2] > STREAM_WAIT_MOST) return Turn.init;
    Turn t;
    t.next = v[0];
    t.pace.take = v[1];
    t.pace.wait = v[2];
    return t;
}

// 「[Opus 5.6] A next further off than the longest wait is a clock that was set back, and is due.」
bool turnDue(const ref Turn t, long now) {
    return now >= t.next || t.next - now > STREAM_WAIT_MOST;
}

// 「[Opus 5.6] Whether a line waits that is not to wait for the next turn: a session's push, or the end」
// 「[Opus 5.6] of its turn. A push starts QNTX-Provenance's landing on k, which reads what was written up to」
// 「[Opus 5.6] then and does not look again. Asked of the first lines waiting, by the index the claim reads」
// 「[Opus 5.6] by, and without the write lock.」
bool wantedAtOnce(sqlite3* db) {
    enum COMMAND = "coalesce(json_extract(attributes, '$.tool_input.command'), '')";
    enum sql = "SELECT 1 FROM (SELECT json_extract(predicates, '$[0]') AS said, attributes FROM attestations "
        ~ "WHERE qntx_at <= 0 AND qntx_at = 0 AND NOT " ~ REFUSED_SQL ~ " ORDER BY rowid LIMIT 256) "
        ~ "WHERE said = 'Stop' OR (said = 'PreToolUse' AND (instr(" ~ COMMAND ~ ", 'git push') > 0 "
        ~ "OR instr(" ~ COMMAND ~ ", 'gh pr ready') > 0 OR instr(" ~ COMMAND ~ ", 'gh pr merge') > 0)) LIMIT 1\0";
    if (db is null) return false;
    sqlite3_stmt* stmt;
    if (sqlite3_prepare_v2(db, sql.ptr, -1, &stmt, null) != SQLITE_OK) return false;
    scope (exit) sqlite3_finalize(stmt);
    return sqlite3_step(stmt) == SQLITE_ROW;
}

private extern (C) int flock(int fd, int operation);
private enum LOCK_EX = 2;
private enum LOCK_NB = 4;

// 「[Opus 5.6] stream-turn, locked for this sky; -1 with errno when it would not open, -2 when another」
// 「[Opus 5.6] sky holds it. The lock goes with the file's closing, a killed sky's as well.」
private int turnTaken() {
    import core.sys.posix.fcntl : open, O_CREAT, O_RDWR;
    import core.sys.posix.unistd : close;
    import db : storeDir;
    __gshared ZBuf at;
    at.reset();
    at.put(storeDir());
    at.put("/stream-turn");
    auto fd = open(at.ptr(), O_CREAT | O_RDWR, 420);
    if (fd < 0) return -1;
    if (flock(fd, LOCK_EX | LOCK_NB) != 0) { close(fd); return -2; }
    return fd;
}

// 「[Opus 5.6] A sky's turn at the stream: whether it was one, and in `pass` what it came to. The lock」
// 「[Opus 5.6] is held through the post, so a second sky sends nothing beside it, and lines leave in the」
// 「[Opus 5.6] order they were written: each sky claiming beside the others, 6 of 4498 on l landed after a」
// 「[Opus 5.6] later line of their own session (2026-12-25, 10:00 to 11:00 UTC). A turn that cannot be」
// 「[Opus 5.6] kept is said, and the sky goes on by the one it remembers: no line waits on that file.」
bool streamTurn(alias send = streamPass)(sqlite3* db, const(char)[] url, long pid, long now,
                                         ref Turn turn, ref long posted, ref Pass pass) {
    import core.sys.posix.unistd : close, read, write, lseek, ftruncate;
    import core.stdc.stdio : SEEK_SET, snprintf;

    auto fd = turnTaken();
    if (fd == -2) return false;
    if (fd == -1 && turnDue(turn, now)) turnNotKept("stream-turn would not open");
    scope (exit) if (fd >= 0) close(fd);
    if (fd >= 0) {
        char[96] kept = 0;
        auto n = read(fd, kept.ptr, kept.length);
        turn = n > 0 ? turnOf(kept[0 .. n]) : Turn.init;
    }
    // 「[Opus 5.6] A node that is away is waited for all the same.」
    if (!turnDue(turn, now) && (turn.pace.wait > 0 || !wantedAtOnce(db))) return false;

    pass = send(db, url, pid, now, turn.pace.take, posted);
    if (pass.ok) {
        // 「[Opus 5.6] Nothing to send takes no turn: the next line is not made to wait for it.」
        if (!pass.sent) return true;
        paceLanded(turn.pace, pass.grow);
        turn.next = now + STREAM_EVERY;
    } else {
        paceFailed(turn.pace);
        turn.next = now + turn.pace.wait;
    }
    if (fd >= 0) {
        char[96] line = 0;
        auto n = snprintf(line.ptr, line.length, "%lld %lld %lld\n", turn.next, turn.pace.take, turn.pace.wait);
        if (n <= 0 || lseek(fd, 0, SEEK_SET) != 0 || write(fd, line.ptr, n) != n || ftruncate(fd, n) != 0)
            turnNotKept("stream-turn was not written");
    }
    return true;
}

private void turnNotKept(string what) {
    import core.stdc.errno : errno;
    import core.stdc.string : strerror;
    import errors : sayQuietly;
    auto e = strerror(errno);
    size_t n = 0;
    while (e !is null && e[n] != 0) n++;
    sayQuietly("sky.stream-turn", what, -1, "", "", e[0 .. n]);
}

// "If you want the stream itself held, say so"
// "yes"
// The stream is held while stream.hold stands beside the store: every row stays
// pending and none is sent, until the file is taken away.
unittest {
    import core.stdc.stdio : fopen, fclose, remove;
    assert(!streamHeld(), "no file is no hold");
    auto p = holdPath();
    auto f = fopen(p.ptr, "w");
    assert(f !is null);
    fclose(f);
    assert(streamHeld(), "the file holds it");
    remove(p.ptr);
    assert(!streamHeld(), "taken away, it streams");
}

// "can you at least make sure we have K side obs into T rituals ?"
// "my original ask is still a real ask"
// 「[Fable 5.2] On t, 2026-12-23, the store in the ritual box held 774 rows and its ground no node it」
// 「[Fable 5.2] could reach: the box opens nothing on T and holds no key. A pass is handed to whoever」
// 「[Fable 5.2] runs ground instead (handed.d): the list as a sky would post it, and the node's answer」
// 「[Fable 5.2] taken back. A row waits until the node answered it, as under a sky.」
Built handOut(sqlite3* db, long pid, long now, long take, char[] into) {
    Built b;
    if (claimStream(db, pid, take) > 0) b = buildBatch(db, pid, now, into);
    if (b.rows == 0) {
        claimReleased(db, pid);
        if (into.length >= 2) {
            into[0] = '[';
            into[1] = ']';
            b.len = 2;
        }
    }
    return b;
}

// 「[Fable 5.2] The answer to a list handed out, row by row as a sky reads it. No answer at all is」
// 「[Fable 5.2] short of every row, and they wait.」
Resolved handBack(sqlite3* db, long pid, long rows, const(char)[] reply, long now) {
    Resolved r;
    if (reply.length > 0) r = resolveBatch(db, pid, rows, reply, now);
    else r.short_ = rows > 0;
    claimReleased(db, pid);
    return r;
}

unittest {
    import db : sqlite3_open, sqlite3_close, applySchema, attestEventAt;
    sqlite3* db;
    assert(sqlite3_open(":memory:\0".ptr, &db) == SQLITE_OK);
    assert(applySchema(db));
    attestEventAt(db, "Stop", "/tmp", "sess-h", `{"session_id":"sess-h","stop_hook_active":false}`,
        "2026-12-23T09:03:26Z", 34349);

    __gshared char[65536] list = "";
    auto first = handOut(db, 21, 1000, 10, list[]);
    assert(first.rows == 1 && list[0] == '[' && list[first.len - 1] == ']', "the list a sky would post");

    // 「[Fable 5.2] Nobody answered: the row waits for the next pass.」
    auto unanswered = handBack(db, 21, first.rows, "", 1001);
    assert(unanswered.landed == 0 && unanswered.short_);
    assert(standing(db).pending == 1);

    auto again = handOut(db, 22, 1002, 10, list[]);
    assert(again.rows == 1, "it is handed out again");
    auto took = handBack(db, 22, again.rows, `{"results":[{"status":201,"answer":{"id":"a","status":"created"}}]}`, 1003);
    assert(took.landed == 1 && !took.retry && !took.short_);
    assert(standing(db).pending == 0);

    auto nothing = handOut(db, 23, 1004, 10, list[]);
    assert(nothing.rows == 0 && list[0 .. nothing.len] == "[]", "nothing waits, and the list says so");
    sqlite3_close(db);
}
