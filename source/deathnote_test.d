module deathnote_test;

// "i feels like a truly crshed ground, would leave behind something, a file"
// 「[Opus 5.6] T's ritual box, 2026-12-29: the courier died 78 times and the hook 25, and only the」
// 「[Opus 5.6] kernel's log had it (#439).」

import deathnote;
import errors : GroundError;
import db : openDb, sqlite3_close, sqlite3_prepare_v2, sqlite3_step, sqlite3_finalize,
            sqlite3_column_int64, sqlite3_stmt, SQLITE_OK, SQLITE_ROW;
import matcher : contains;

private __gshared int posted;
private __gshared char[512] postedMessage = 0;
private __gshared size_t postedLen;
private __gshared char[8192] postedWhy = 0;
private __gshared size_t postedWhyLen;

private void listen(const ref GroundError err) {
    posted++;
    postedLen = 0;
    foreach (c; err.message) if (postedLen < postedMessage.length) postedMessage[postedLen++] = c;
    postedWhyLen = 0;
    foreach (c; err.stderr) if (postedWhyLen < postedWhy.length) postedWhy[postedWhyLen++] = c;
}

private bool answers(long pid) {
    import core.sys.posix.signal : kill;
    return kill(cast(int) pid, 0) == 0;
}

private long count(const(char)* sql) {
    auto db = openDb();
    assert(db !is null);
    scope (exit) sqlite3_close(db);
    sqlite3_stmt* stmt;
    assert(sqlite3_prepare_v2(db, sql, -1, &stmt, null) == SQLITE_OK);
    scope (exit) sqlite3_finalize(stmt);
    assert(sqlite3_step(stmt) == SQLITE_ROW);
    return sqlite3_column_int64(stmt, 0);
}

pragma(inline, false) private void readsNothing() {
    import core.volatile : volatileLoad;
    cast(void) volatileLoad(cast(uint*) 16);
}

pragma(inline, false) private int deeper(int n) {
    ubyte[4096] frame = cast(ubyte) n;
    return deeper(n + 1) + frame[n & 4095];
}

private void overflows() { cast(void) deeper(0); }

// 「[Opus 5.6] A child that dies as a ground program does. Returns the signal the kernel says ended it.」
private int dies(void function() how, const(char)[] program, const(char)[] session, out int pid) {
    import core.sys.posix.unistd : fork, _exit;
    import core.sys.posix.sys.wait : waitpid, WIFSIGNALED, WTERMSIG;
    char[512] dir = 0;
    assert(deathNotesDirInto(dir) > 0);
    pid = fork();
    assert(pid >= 0);
    if (pid == 0) {
        leaveDeathNotesIn(dir, program);
        deathNoteFor(session, "PostToolUse");
        how();
        _exit(0);
    }
    int status;
    assert(waitpid(pid, &status, 0) == pid);
    assert(WIFSIGNALED(status), "it still dies of its signal: the kernel, a core and the parent see what they saw");
    return WTERMSIG(status);
}

unittest {
    import core.sys.posix.signal : SIGSEGV;
    import core.stdc.time : time;
    import lifecycle : processStarted;
    postDeath = &listen;

    int pid;
    assert(dies(&readsNothing, "ground_sky", "sess-died", pid) == SIGSEGV);
    // 「[Opus 5.6] Its row stands open, as a courier's does.」
    {
        auto db = openDb();
        assert(db !is null);
        assert(processStarted(db, "sky", pid, 1, "sess-died", "tree", cast(long) time(null)) > 0);
        sqlite3_close(db);
    }

    static bool all(long) { return true; }
    assert(readDeathNotes(&all) == 0, "one still dying is not read yet");
    assert(readDeathNotes(&answers) == 1, "the note it left is read");
    assert(posted == 1, "Sentry is told straight away, not by the courier that may be the one dying");
    assert(contains(postedMessage[0 .. postedLen], "ground_sky died of SIGSEGV"), "by its name and its signal");
    assert(contains(postedWhy[0 .. postedWhyLen], "PostToolUse"), "with what it was doing");
    assert(count("SELECT count(*) FROM process WHERE who = 'sess-died' AND ended LIKE 'died of SIGSEGV%'\0".ptr) == 1,
        "the process table says what ended it");
    enum handed = "SELECT count(*) FROM attestations WHERE json_extract(predicates, '$[0]') = 'immediate:exec-result' "
        ~ "AND contexts = '[\"session:sess-died\"]' AND attributes LIKE '%ground_sky died of SIGSEGV%'\0";
    assert(count(handed.ptr) == 1, "its session is told");
    assert(readDeathNotes(&answers) == 0, "said once");

    // 「[Opus 5.6] The courier of 2026-12-29 died of the same thing 78 times.」
    assert(dies(&readsNothing, "ground_sky", "sess-died", pid) == SIGSEGV);
    assert(readDeathNotes(&answers) == 1);
    assert(posted == 2, "Sentry counts every death");
    assert(count(handed.ptr) == 1, "a session is told of the same death once");
}

unittest {
    // 「[Opus 5.6] Out of stack there is none left to write from: the note has a stack of its own.」
    postDeath = &listen;
    posted = 0;
    int pid;
    auto sig = dies(&overflows, "ground_hook", "sess-deep", pid);
    assert(signalName(sig).length > 0);
    assert(readDeathNotes(&answers) == 1);
    assert(posted == 1);
}

unittest {
    // 「[Opus 5.6] The first ground of a machine has no folder yet, and dies all the same.」
    import core.sys.posix.unistd : fork, _exit, access, F_OK;
    import core.sys.posix.sys.wait : waitpid;
    char[512] dir = 0;
    auto n = deathNotesDirInto(dir);
    foreach (c; "/none/yet") dir[n++] = c;
    auto pid = fork();
    assert(pid >= 0);
    if (pid == 0) {
        leaveDeathNotesIn(dir, "ground");
        readsNothing();
        _exit(0);
    }
    int status;
    assert(waitpid(pid, &status, 0) == pid);
    assert(access(&dir[0], F_OK) == 0, "the note's folder is made on the way");
}

// "A ground program that dies of a crash is still said nowhere but the kernel log."
// 「[Opus 5.6] book: deathnote-programs」
static assert(contains(import("source/main.d"), `leaveDeathNotes("ground")`));
static assert(contains(import("bin/ground_hook.d"), `leaveDeathNotes("ground_hook")`));
static assert(contains(import("bin/ground_sky.d"), `leaveDeathNotes("ground_sky")`));
static assert(contains(import("bin/ground_drive.d"), `leaveDeathNotes("ground_drive")`));
static assert(contains(import("bin/ground_code.d"), `leaveDeathNotes("ground_code")`));
static assert(contains(import("source/hookrun.d"), "readDeathNotes("), "a hook reads what was left");
static assert(contains(import("source/sky.d"), "readDeathNotes("), "and so does a courier");
