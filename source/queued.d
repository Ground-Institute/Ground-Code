module queued;

// BOOK_GLOSSARY **Queued prompt**: A message typed while a turn was running, which fired no hook and is read from the transcript instead.

// "fix that, the corpus should have what i typed"

// A message typed while a turn is running fires no hook, so ground never saw
// it. The transcript holds it as an attachment, and that record is the only
// place a human's own words land when no event carried them.

import db : sqlite3;

// Not UserPromptSubmit. No hook fired for these, and an attestation that named
// one would claim an event ground never saw. Consumers ask for both.
enum QUEUED_PREDICATE = "QueuedPromptSubmit";

// "where the principle is we get all of it."
// The typed prompts among the lines of `path` kept past byte `from`
// (transcript.d), each attested once. Only a human's own typing: the queue's
// bookkeeping repeats the same words as it accepts and drains them, and a
// hook's queued command was not typed. Returns how many were added.
enum QUEUED_FROM_SQL = "WITH v AS MATERIALIZED (SELECT json_extract(attributes, '$.end') AS e, "
    ~ "json_extract(attributes, '$.line') AS line FROM attestations "
    ~ "WHERE json_extract(predicates, '$[0]') = 'transcript:line' AND json_extract(attributes, '$.path') = ?1 "
    ~ "AND json_extract(attributes, '$.end') > ?2), "
    ~ "w AS MATERIALIZED (SELECT e, line FROM v WHERE instr(line, '\"queued_command\"') > 0 AND json_valid(line)) "
    ~ "SELECT json_extract(line, '$.attachment.prompt'), "
    ~ "COALESCE(json_extract(line, '$.attachment.timestamp'), json_extract(line, '$.timestamp')), "
    ~ "json_extract(line, '$.cwd'), e FROM w "
    ~ "WHERE json_extract(line, '$.attachment.type') = 'queued_command' "
    ~ "AND json_extract(line, '$.attachment.origin.kind') = 'human' ORDER BY e\0";

// 「[Opus 5.5] Every prompt a session typed, read from both the hook that saw it and the」
// 「[Opus 5.5] transcript that held it when no hook did; bound to ?1, the session's context.」
enum PROMPTS_OF = "json_extract(predicates, '$[0]') IN ('UserPromptSubmit','QueuedPromptSubmit') "
    ~ "AND json_extract(contexts, '$[0]') = ?1";

// "i dont want to come back, and find out i missed something"
// 「[Opus 5.5] Newest said first. A prompt is read out of the transcript when its line is」
// 「[Opus 5.5] walked, which can be long after it was typed: a session's lines waited two」
// 「[Opus 5.5] days behind a locked store (2026-12-03 to 2026-12-05), and by rowid what was」
// 「[Opus 5.5] stored last read as said last. A hook's stamp is to the second and the」
// 「[Opus 5.5] transcript's to the millisecond; within one second the hook's, written after」
// 「[Opus 5.5] the words were typed, sorts later ('Z' after '.').」
enum SAID_ORDER = "timestamp DESC, rowid DESC";

import transcript : Derived, refused;

Derived queuedFrom(sqlite3* db, const(char)[] path, long from, const(char)[] sessionId,
                   const(char)[] cwd) {
    import db : sqlite3_stmt, sqlite3_prepare_v2, sqlite3_bind_text, sqlite3_bind_int64,
                sqlite3_step, sqlite3_finalize, sqlite3_column_text, SQLITE_OK, SQLITE_ROW,
                SQLITE_DONE, SQLITE_TRANSIENT;
    import zbuf : ZBuf;
    Derived d;
    if (db is null || sessionId.length == 0) return d;

    __gshared ZBuf ctx;
    ctx.reset();
    ctx.put("session:");
    ctx.put(sessionId);

    sqlite3_stmt* s;
    if (sqlite3_prepare_v2(db, QUEUED_FROM_SQL.ptr, -1, &s, null) != SQLITE_OK)
        return refused(db, "the typed prompts could not be read out of the kept lines");
    sqlite3_bind_text(s, 1, path.ptr, cast(int) path.length, SQLITE_TRANSIENT);
    sqlite3_bind_int64(s, 2, from);

    const(char)[] str(int col) {
        auto p = sqlite3_column_text(s, col);
        if (p is null) return null;
        size_t n = 0;
        while (p[n]) n++;
        return p[0 .. n];
    }

    int rc;
    while ((rc = sqlite3_step(s)) == SQLITE_ROW) {
        auto prompt = str(0);
        auto stamp = str(1);
        // Where the line says the session stood; a sweep is handed none.
        auto where = str(2);
        auto end = str(3);
        if (prompt.length == 0 || stamp.length == 0) continue;
        auto stored = alreadyStored(db, ctx.slice(), prompt, stamp);
        if (stored < 0) { d = refused(db, "whether a typed prompt was stored could not be asked"); break; }
        if (stored > 0) continue;
        if (!attestPrompt(db, where.length > 0 ? where : cwd, sessionId, prompt, stamp, end)) {
            d = refused(db, "a typed prompt was not stored");
            break;
        }
        // 「[Opus 5.5] Written, or ignored because its id was taken: only the store can say which.」
        if (alreadyStored(db, ctx.slice(), prompt, stamp) != 1) {
            d.ok = false;
            d.why = "a typed prompt's id was taken by another row, so it was not stored";
            break;
        }
        d.added++;
    }
    if (d.ok && rc != SQLITE_DONE) d = refused(db, "the typed prompts were not read to the end");
    sqlite3_finalize(s);
    return d;
}

enum ALREADY_STORED_SQL = "SELECT 1 FROM attestations WHERE "
    ~ "json_extract(predicates, '$[0]') = 'QueuedPromptSubmit' AND "
    ~ "json_extract(contexts, '$[0]') = ?1 AND "
    ~ "json_extract(attributes, '$.prompt') = ?2 AND timestamp = ?3 LIMIT 1\0";

// The same bytes are read again every time the transcript is walked, and a
// 「[Opus 5.5] window counting the last three messages would read one prompt as three. Asked」
// 「[Opus 5.5] by when it was said too: the same words typed again later are said again, and」
// 「[Opus 5.5] 259 times a session's repeat was dropped as already stored (2026-12-05).」
// 「[Opus 5.5] 1 stored, 0 not, -1 the store could not be asked: an unasked question read as」
// "stored" was a prompt dropped.
private int alreadyStored(sqlite3* db, const(char)[] ctx, const(char)[] prompt,
                          const(char)[] stamp) {
    import db : sqlite3_prepare_v2, sqlite3_bind_text, sqlite3_step,
                sqlite3_finalize, sqlite3_stmt, SQLITE_OK, SQLITE_ROW, SQLITE_DONE,
                SQLITE_TRANSIENT;

    sqlite3_stmt* stmt;
    if (sqlite3_prepare_v2(db, ALREADY_STORED_SQL.ptr, -1, &stmt, null) != SQLITE_OK) return -1;
    sqlite3_bind_text(stmt, 1, ctx.ptr, cast(int) ctx.length, SQLITE_TRANSIENT);
    sqlite3_bind_text(stmt, 2, prompt.ptr, cast(int) prompt.length, SQLITE_TRANSIENT);
    sqlite3_bind_text(stmt, 3, stamp.ptr, cast(int) stamp.length, SQLITE_TRANSIENT);
    auto rc = sqlite3_step(stmt);
    sqlite3_finalize(stmt);
    if (rc == SQLITE_ROW) return 1;
    if (rc == SQLITE_DONE) return 0;
    return -1;
}

// Stored under the same key a UserPromptSubmit row uses for its text, so a
// consumer reads one shape whichever way the words arrived.

// The transcript's own stamp is passed as the attestation's time, which puts
// it in the id. attestEvent keys on the second and the pid, and two prompts
// typed in one second from one process collapsed to a single row.

// The pid is zero because no hook process produced this. Nothing forked, and
// naming one would be a claim about an invocation that never happened.
// 「[Opus 5.5] A JSON string's inside, every control character escaped: the store takes no」
// 「[Opus 5.5] raw newline in one, and every prompt typed on more than one line was refused.」
ptrdiff_t jsonStringInto(const(char)[] s, char[] dst) {
    import core.stdc.string : memcpy;
    enum hex = "0123456789abcdef";
    size_t o = 0;
    bool put(const(char)[] t) {
        if (o + t.length > dst.length) return false;
        memcpy(dst.ptr + o, t.ptr, t.length);
        o += t.length;
        return true;
    }
    foreach (c; s) {
        bool ok;
        switch (c) {
            case '"': ok = put(`\"`); break;
            case '\\': ok = put(`\\`); break;
            case '\n': ok = put(`\n`); break;
            case '\r': ok = put(`\r`); break;
            case '\t': ok = put(`\t`); break;
            default:
                if (cast(ubyte) c < 0x20) {
                    char[6] u = ['\\', 'u', '0', '0', hex[(c >> 4) & 0xf], hex[c & 0xf]];
                    ok = put(u[]);
                } else {
                    char[1] one = [c];
                    ok = put(one[]);
                }
        }
        if (!ok) return -1;
    }
    return cast(ptrdiff_t) o;
}

private bool attestPrompt(sqlite3* db, const(char)[] cwd, const(char)[] sessionId,
                          const(char)[] prompt, const(char)[] stamp, const(char)[] end) {
    import db : attestEventAt;
    import zbuf : ZBuf;
    import core.stdc.stdlib : malloc, free;
    import core.stdc.string : memcpy;

    // 「[Opus 5.5] Escaped, a byte is at most six. A fixed 16 KB escape, and a 4 KB payload」
    // 「[Opus 5.5] after it, cut every longer prompt into JSON the store would not take.」
    enum head = `{"prompt":"`;
    enum tail = `"}`;
    auto cap = head.length + prompt.length * 6 + tail.length;
    auto buf = cast(char*) malloc(cap);
    if (buf is null) return false;
    scope (exit) free(buf);
    memcpy(buf, head.ptr, head.length);
    auto n = jsonStringInto(prompt, buf[head.length .. cap - tail.length]);
    if (n < 0) return false;
    auto at = head.length + cast(size_t) n;
    memcpy(buf + at, tail.ptr, tail.length);

    // 「[Opus 5.5] The id names the session and the line: a resumed session's transcript」
    // 「[Opus 5.5] carries the lines it was resumed from, the same stamp under another」
    // 「[Opus 5.5] session, and a subagent's lines carry only the line's stamp, three prompts」
    // 「[Opus 5.5] to a millisecond. An id of the stamp alone kept one and ignored the rest.」
    __gshared ZBuf tag;
    tag.reset();
    tag.put(sessionId);
    tag.putChar(':');
    tag.put(end);
    return attestEventAt(db, QUEUED_PREDICATE, cwd, sessionId, buf[0 .. at + tail.length], stamp, 0, tag.slice());
}
