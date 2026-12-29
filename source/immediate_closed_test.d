module immediate_closed_test;

// 「[Fable 5.2] 2026-12-29 15:02:10Z, T's ritual box: the courier died 78 times and the hook 25 in three runs,」
// 「[Fable 5.2] each at the search for the outcome in a row's attributes, made after the statement that held」
// 「[Fable 5.2] them was closed. From the first of them on, nothing written for the agent was handed over.」
// 「[Fable 5.2] sqlite frees a row's text when its statement closes. Here a freed block is written over,」
// 「[Fable 5.2] so a read made after the close finds what a freed block may hold, and not the row.」

import db : sqlite3, sqlite3_open, sqlite3_close, sqlite3_exec, sqlite3_db_config, applySchema, SQLITE_OK;
import immediate : readImmediateMessage;

private alias MallocFn = extern (C) void* function(int);
private alias FreeFn = extern (C) void function(void*);
private alias ReallocFn = extern (C) void* function(void*, int);
private alias SizeFn = extern (C) int function(void*);
private alias RoundupFn = extern (C) int function(int);
private alias InitFn = extern (C) int function(void*);
private alias ShutdownFn = extern (C) void function(void*);

// 「[Fable 5.2] sqlite3_mem_methods, as sqlite3.h lays it out.」
private struct MemMethods {
    MallocFn xMalloc;
    FreeFn xFree;
    ReallocFn xRealloc;
    SizeFn xSize;
    RoundupFn xRoundup;
    InitFn xInit;
    ShutdownFn xShutdown;
    void* pAppData;
}

private extern (C) {
    int sqlite3_config(int op, ...);
    int sqlite3_initialize();
    int sqlite3_shutdown();
}

private enum SQLITE_CONFIG_MALLOC = 4;
private enum SQLITE_CONFIG_GETMALLOC = 5;
private enum SQLITE_DBCONFIG_LOOKASIDE = 1001;

private __gshared MemMethods theirs;

private extern (C) void freedIsWrittenOver(void* block) {
    if (block is null) return;
    auto n = theirs.xSize(block);
    (cast(ubyte*) block)[0 .. n] = 0x5A;
    theirs.xFree(block);
}

unittest {
    assert(sqlite3_shutdown() == SQLITE_OK);
    assert(sqlite3_config(SQLITE_CONFIG_GETMALLOC, &theirs) == SQLITE_OK);
    auto ours = theirs;
    ours.xFree = &freedIsWrittenOver;
    assert(sqlite3_config(SQLITE_CONFIG_MALLOC, &ours) == SQLITE_OK);
    scope (exit) {
        sqlite3_shutdown();
        sqlite3_config(SQLITE_CONFIG_MALLOC, &theirs);
        sqlite3_initialize();
    }

    sqlite3* db;
    assert(sqlite3_open(":memory:\0".ptr, &db) == SQLITE_OK);
    scope (exit) sqlite3_close(db);
    // 「[Fable 5.2] A lookaside slot goes back to its list without the allocator hearing of it.」
    assert(sqlite3_db_config(db, SQLITE_DBCONFIG_LOOKASIDE, cast(void*) null, 0, 0) == SQLITE_OK);
    assert(applySchema(db));

    enum row = "INSERT INTO attestations (id, subjects, predicates, contexts, actors, timestamp, source, attributes) VALUES ('found-1', '[\"ground\"]', '[\"immediate:dispatch\"]', '[\"session:sess-1\"]', '[\"ground\"]', '2026-12-29T15:02:10Z', 'ground', '{\"detail\":\"the run passed\",\"outcome\":\"found\"}')\0";
    assert(sqlite3_exec(db, row.ptr, null, null, null) == SQLITE_OK);

    auto got = readImmediateMessage(db, "/tmp", "sess-1");
    assert(got.message == "the run passed");
    assert(got.resolved, "the outcome was looked for in a row sqlite had already freed");
}
