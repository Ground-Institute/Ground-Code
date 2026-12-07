module queued_test;

// "fix that, the corpus should have what i typed"

// A message typed while a turn is running fires no hook, so ground never saw
// it. The transcript did, and every line of it is kept (transcript.d). The
// typed prompt is a query over those lines.

import queued : queuedFrom, QUEUED_PREDICATE;
import transcript : keepLines;
import db : sqlite3, sqlite3_open, sqlite3_close, applySchema, SQLITE_OK,
            sqlite3_prepare_v2, sqlite3_step, sqlite3_finalize, sqlite3_stmt,
            sqlite3_column_int64, SQLITE_ROW;

private sqlite3* memDb() {
    sqlite3* db;
    assert(sqlite3_open(":memory:\0".ptr, &db) == SQLITE_OK);
    assert(applySchema(db));
    return db;
}

private long counted(sqlite3* db, const(char)* q) {
    sqlite3_stmt* s;
    if (sqlite3_prepare_v2(db, q, -1, &s, null) != SQLITE_OK) return -1;
    long n = -1;
    if (sqlite3_step(s) == SQLITE_ROW) n = sqlite3_column_int64(s, 0);
    sqlite3_finalize(s);
    return n;
}

enum transcript =
    `{"type":"queue-operation","operation":"enqueue","timestamp":"2026-08-19T00:42:08.852Z","content":"also"}` ~ "\n"
    ~ `{"parentUuid":"25e7","attachment":{"type":"queued_command","prompt":"also","origin":{"kind":"human"},"timestamp":"2026-08-19T00:42:08.852Z"},"type":"attachment","uuid":"7633","timestamp":"2026-08-19T00:42:08.852Z"}` ~ "\n"
    ~ `{"message":{"role":"assistant","content":[{"type":"text","text":"prompt"}]},"type":"assistant"}` ~ "\n"
    ~ `not json at all` ~ "\n"
    ~ `{"attachment":{"type":"queued_command","prompt":"run the thing","origin":{"kind":"hook"},"timestamp":"2026-08-19T00:42:08.900Z"},"type":"attachment"}` ~ "\n"
    ~ `{"type":"queue-operation","operation":"remove","timestamp":"2026-08-19T00:42:10.053Z","content":"also"}` ~ "\n"
    ~ `{"attachment":{"type":"queued_command","prompt":"btw","origin":{"kind":"human"},"timestamp":"2026-08-19T00:42:08.907Z"},"type":"attachment"}` ~ "\n";

enum P = "/t/queued.jsonl";

unittest {
    auto db = memDb();
    assert(keepLines(db, P, "sess-1", transcript, 0).ok);
    // Only a human's own typing; the queue's bookkeeping repeats the same words
    // as it accepts and drains them, and a hook's queued command is not typed.
    assert(queuedFrom(db, P, 0, "sess-1", "/tmp").added == 2);

    enum both = "SELECT count(*) FROM attestations "
        ~ "WHERE json_extract(predicates,'$[0]') = 'QueuedPromptSubmit'\0";
    assert(counted(db, both.ptr) == 2);

    enum one = "SELECT count(*) FROM attestations "
        ~ "WHERE json_extract(attributes,'$.prompt') = 'btw'\0";
    assert(counted(db, one.ptr) == 1, "the prompt is stored where a reader looks for it");

    enum scoped = "SELECT count(*) FROM attestations WHERE json_extract(predicates,'$[0]') = 'QueuedPromptSubmit' "
        ~ "AND json_extract(contexts,'$[0]') = 'session:sess-1'\0";
    assert(counted(db, scoped.ptr) == 2, "an approval belongs to the session that gave it");

    enum stamped = "SELECT count(*) FROM attestations "
        ~ "WHERE json_extract(predicates,'$[0]') = 'QueuedPromptSubmit' AND timestamp LIKE '2026-08-19T00:42:08%'\0";
    assert(counted(db, stamped.ptr) == 2, "at the moment it was typed");
    sqlite3_close(db);
}

unittest {
    // Two walks over the same lines keep each typed prompt once: a window
    // counting the last three messages would read one of them as three.
    auto db = memDb();
    assert(keepLines(db, P, "sess-2", transcript, 0).ok);
    assert(queuedFrom(db, P, 0, "sess-2", "/tmp").added == 2);
    assert(queuedFrom(db, P, 0, "sess-2", "/tmp").added == 0);
    sqlite3_close(db);
}

unittest {
    // Asked from where a walk began, only the lines it added are read.
    auto db = memDb();
    assert(keepLines(db, P, "sess-3", transcript, 0).ok);
    assert(queuedFrom(db, P, transcript.length, "sess-3", "/tmp").added == 0);
    sqlite3_close(db);
}

unittest {
    // The name is what every consumer queries on, so it is stated once.
    assert(QUEUED_PREDICATE == "QueuedPromptSubmit");
}

// 「[Opus 5.5] Each queued prompt in a transcript's tail was looked up by reading every one」
// 「[Opus 5.5] this session had stored: 7 lookups over 434 rows took 49ms of every prompt.」
unittest {
    import queued : ALREADY_STORED_SQL;
    import db : sqlite3_column_text;
    import matcher : contains;
    auto db = memDb();
    enum plan = "EXPLAIN QUERY PLAN " ~ ALREADY_STORED_SQL;
    sqlite3_stmt* s;
    assert(sqlite3_prepare_v2(db, plan.ptr, -1, &s, null) == SQLITE_OK);
    bool byPrompt;
    while (sqlite3_step(s) == SQLITE_ROW) {
        auto d = sqlite3_column_text(s, 3);
        size_t n = 0;
        while (d[n] != 0) n++;
        if (contains(d[0 .. n], "idx_attestations_queued_prompt")) byPrompt = true;
    }
    sqlite3_finalize(s);
    sqlite3_close(db);
    assert(byPrompt, "the lookup finds the prompt in an index, not by reading the session's rows");
}

// "i dont want to come back, and find out i missed something"
// 「[Opus 5.5] A prompt is read out of the transcript when its line is walked, which can be」
// 「[Opus 5.5] long after it was typed: a session's lines waited two days behind a locked」
// 「[Opus 5.5] store (2026-12-03 to 2026-12-05). Stored late, it is not said late. Every」
// 「[Opus 5.5] window over what a person said reads it in the order it was said.」

import queued : PROMPTS_OF, SAID_ORDER;

unittest {
    import db : sqlite3_exec, attestEventAt, sqlite3_column_text;
    auto db = memDb();
    attestEventAt(db, "UserPromptSubmit", "/tmp", "sess-o", `{"prompt":"fix the doc"}`, "2026-12-03T13:05:00Z", 11);
    // 「[Opus 5.5] Typed before it, kept after it.」
    attestEventAt(db, "QueuedPromptSubmit", "/tmp", "sess-o", `{"prompt":"commit"}`, "2026-12-03T13:03:35.513Z", 0);

    enum newest = "SELECT json_extract(attributes, '$.prompt') FROM attestations WHERE "
        ~ PROMPTS_OF ~ " ORDER BY " ~ SAID_ORDER ~ " LIMIT 1\0";
    sqlite3_stmt* s;
    assert(sqlite3_prepare_v2(db, newest.ptr, -1, &s, null) == SQLITE_OK);
    import db : sqlite3_bind_text, SQLITE_TRANSIENT;
    sqlite3_bind_text(s, 1, "session:sess-o".ptr, 14, SQLITE_TRANSIENT);
    assert(sqlite3_step(s) == SQLITE_ROW);
    auto t = sqlite3_column_text(s, 0);
    size_t n = 0; while (t[n]) n++;
    assert(t[0 .. n] == "fix the doc", "the newest said, not the newest stored");
    sqlite3_finalize(s);

    // 「[Opus 5.5] Within one second, a stamp without its fraction is the later of the two:」
    // 「[Opus 5.5] the hook stamps when it ran, after the words were typed.」
    attestEventAt(db, "UserPromptSubmit", "/tmp", "sess-o2", `{"prompt":"later"}`, "2026-12-03T13:03:35Z", 12);
    attestEventAt(db, "QueuedPromptSubmit", "/tmp", "sess-o2", `{"prompt":"earlier"}`, "2026-12-03T13:03:35.100Z", 0);
    assert(sqlite3_prepare_v2(db, newest.ptr, -1, &s, null) == SQLITE_OK);
    sqlite3_bind_text(s, 1, "session:sess-o2".ptr, 15, SQLITE_TRANSIENT);
    assert(sqlite3_step(s) == SQLITE_ROW);
    t = sqlite3_column_text(s, 0);
    n = 0; while (t[n]) n++;
    assert(t[0 .. n] == "later");
    sqlite3_finalize(s);
    sqlite3_close(db);
}

unittest {
    // 「[Opus 5.5] The gates read through it: a `gates off` said before `gates on`, stored after it, is not the latest word.」
    import db : openDb, attestEventAt;
    import gates : gatesOff;
    auto db = openDb();
    assert(db !is null);
    attestEventAt(db, "UserPromptSubmit", "/tmp", "sess-gates-order", `{"prompt":"gates on"}`, "2026-12-03T13:05:00Z", 21);
    attestEventAt(db, "QueuedPromptSubmit", "/tmp", "sess-gates-order", `{"prompt":"gates off"}`, "2026-12-03T13:03:00.000Z", 0);
    sqlite3_close(db);
    assert(!gatesOff("sess-gates-order"), "gates on was said last");
}

unittest {
    // 「[Opus 5.5] The store takes no raw newline in a JSON string, and every prompt typed on」
    // 「[Opus 5.5] more than one line was refused as a payload that is not JSON.」
    auto db = memDb();
    enum multi = `{"attachment":{"type":"queued_command","prompt":"first line\nsecond\tthird \"quoted\" back\\slash\u0001","origin":{"kind":"human"},"timestamp":"2026-12-03T13:05:47.314Z"},"type":"attachment"}` ~ "\n";
    assert(keepLines(db, "/t/multi.jsonl", "sess-m", multi, 0).ok);
    auto d = queuedFrom(db, "/t/multi.jsonl", 0, "sess-m", "/tmp");
    assert(d.ok);
    assert(d.added == 1);
    enum same = "SELECT count(*) FROM attestations WHERE json_extract(predicates,'$[0]') = 'QueuedPromptSubmit' "
        ~ "AND json_extract(attributes,'$.prompt') = 'first line' || char(10) || 'second' || char(9) || 'third \"quoted\" back\\slash' || char(1)\0";
    assert(counted(db, same.ptr) == 1, "the words as typed");
    sqlite3_close(db);
}

unittest {
    // 「[Opus 5.5] A resumed session's transcript carries the lines it was resumed from, each」
    // 「[Opus 5.5] under the new session. The row's id named only the stamp, so the second」
    // 「[Opus 5.5] session's prompt was ignored as already there, and counted as added.」
    auto db = memDb();
    enum said = `{"attachment":{"type":"queued_command","prompt":"do you get me ?","origin":{"kind":"human"},"timestamp":"2026-12-03T13:03:35.513Z"},"type":"attachment"}` ~ "\n";
    assert(keepLines(db, "/t/first.jsonl", "sess-first", said, 0).ok);
    assert(keepLines(db, "/t/resumed.jsonl", "sess-resumed", said, 0).ok);
    assert(queuedFrom(db, "/t/first.jsonl", 0, "sess-first", "/tmp").added == 1);
    assert(queuedFrom(db, "/t/resumed.jsonl", 0, "sess-resumed", "/tmp").added == 1);
    enum each = "SELECT count(DISTINCT json_extract(contexts,'$[0]')) FROM attestations "
        ~ "WHERE json_extract(predicates,'$[0]') = 'QueuedPromptSubmit'\0";
    assert(counted(db, each.ptr) == 2, "each session holds what it was given");
    sqlite3_close(db);
}

unittest {
    // 「[Opus 5.5] The same words typed again later are said again, and three prompts can be」
    // 「[Opus 5.5] written in one millisecond (a subagent's lines carry only the line's stamp).」
    auto db = memDb();
    enum lines =
          `{"attachment":{"type":"queued_command","prompt":"oh","origin":{"kind":"human"},"timestamp":"2026-11-07T20:45:54.565Z"},"type":"attachment"}` ~ "\n"
        ~ `{"attachment":{"type":"queued_command","prompt":"oh","origin":{"kind":"human"},"timestamp":"2026-11-07T20:49:39.770Z"},"type":"attachment"}` ~ "\n"
        ~ `{"attachment":{"type":"queued_command","prompt":"this seems expensive","origin":{"kind":"human"}},"timestamp":"2026-11-05T12:14:53.919Z","type":"attachment"}` ~ "\n"
        ~ `{"attachment":{"type":"queued_command","prompt":"roudnt his chat up","origin":{"kind":"human"}},"timestamp":"2026-11-05T12:14:53.919Z","type":"attachment"}` ~ "\n"
        ~ `{"attachment":{"type":"queued_command","prompt":"consider this a failure","origin":{"kind":"human"}},"timestamp":"2026-11-05T12:14:53.919Z","type":"attachment"}` ~ "\n";
    assert(keepLines(db, "/t/again.jsonl", "sess-again", lines, 0).ok);
    auto d = queuedFrom(db, "/t/again.jsonl", 0, "sess-again", "/tmp");
    assert(d.ok, d.why);
    assert(d.added == 5);
    assert(queuedFrom(db, "/t/again.jsonl", 0, "sess-again", "/tmp").added == 0, "read again, nothing new");
    enum all = "SELECT count(*) FROM attestations WHERE json_extract(predicates,'$[0]') = 'QueuedPromptSubmit'\0";
    assert(counted(db, all.ptr) == 5);
    sqlite3_close(db);
}
