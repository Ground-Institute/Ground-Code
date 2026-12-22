module saidonce_test;

// "ALSO, IT SPAMS, ONCE IS FINE"
// 「[Fable 5.2] A refusal that is the same on every hook of a session is left once, and no」
// 「[Fable 5.2] session is handed it.」

unittest {
    import errors : GroundError, leaveOnce, crumbHolds;
    import db : openDb, sqlite3_close, sqlite3_prepare_v2, sqlite3_step, sqlite3_finalize,
        sqlite3_column_int64, sqlite3_stmt, SQLITE_OK, SQLITE_ROW;

    enum said = "/x/libground_sand.dylib: the sand was built for engine ABI 1, and this engine is ABI 2. held: the floor";

    static int count(const(char)* sql) {
        auto db = openDb();
        assert(db !is null);
        scope (exit) sqlite3_close(db);
        sqlite3_stmt* stmt;
        assert(sqlite3_prepare_v2(db, sql, -1, &stmt, null) == SQLITE_OK);
        scope (exit) sqlite3_finalize(stmt);
        assert(sqlite3_step(stmt) == SQLITE_ROW);
        return cast(int) sqlite3_column_int64(stmt, 0);
    }
    enum EVENTS = "SELECT count(*) FROM outbox WHERE level = 'event' AND session LIKE 'saidonce-%' AND instr(item, 'ABI 1') > 0\0";
    enum HANDED = "SELECT count(*) FROM attestations WHERE id LIKE 'immediate:exec-result:saidonce-%'\0";

    GroundError err;
    err.origin    = "sandload";
    err.message   = said;
    err.exitCode  = -1;
    err.sessionId = "saidonce-s1";
    err.timestamp = 1_797_946_875;

    assert(!crumbHolds("saidonce-s1", said), "nothing was left yet");
    assert(leaveOnce(err), "the first hook leaves it");
    assert(crumbHolds("saidonce-s1", said), "and the breadcrumb says so");
    assert(count(EVENTS.ptr) == 1, "sentry and the node are told");
    assert(!leaveOnce(err), "the next hook of the session leaves nothing");
    assert(count(EVENTS.ptr) == 1, "once");

    err.sessionId = "saidonce-s2";
    assert(leaveOnce(err), "another session's hook has not left it");
    assert(count(EVENTS.ptr) == 2);

    err.sessionId = "saidonce-s1";
    err.message   = "another refusal";
    assert(leaveOnce(err), "another refusal is new");

    assert(count(HANDED.ptr) == 0, "and no session was handed any of it");
}
