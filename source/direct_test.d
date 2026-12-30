module direct_test;

// "Q should never be used for backfill type ops"
// "k should be delegating auth to the node entirely to q"
// The answer chosen for both: "q signs, data direct".
//
// q is asked for its signature and nothing else; the kept lines go to k from
// the files they were kept from, and what was sent is remembered by file.

import direct : authorizationOf, sentUpTo, batchFrom, Batch;
import matcher : contains;
import db : sqlite3, sqlite3_open, sqlite3_close, applySchema, SQLITE_OK, SQLITE_ROW,
    sqlite3_prepare_v2, sqlite3_bind_text, sqlite3_step, sqlite3_finalize, sqlite3_stmt,
    sqlite3_column_text, sqlite3_column_int64, SQLITE_TRANSIENT;

unittest {
    // What q answers POST /n/<name> with (QNTX server/auth/peers.go).
    assert(authorizationOf(`{"authorization":"Signed eyJhbGciOi.abc.def"}` ~ "\n") == "Signed eyJhbGciOi.abc.def");
    assert(authorizationOf(`{"error":"no session"}`) == "");
    assert(authorizationOf("") == "");
}

unittest {
    // How far each file has been sent: one line a file, the last said stands.
    enum kept = "/t/a.jsonl\t120\n/t/b.jsonl\t7\n/t/a.jsonl\t340\n";
    assert(sentUpTo(kept, "/t/a.jsonl") == 340);
    assert(sentUpTo(kept, "/t/b.jsonl") == 7);
    assert(sentUpTo(kept, "/t/c.jsonl") == 0);
}

unittest {
    // 「[Opus 5.5] A file's newest offset past 4 MiB of what was sent is the one it is sent on from.」
    import direct : readWhole;
    import core.stdc.stdio : fopen, fwrite, fclose, remove;
    import core.stdc.stdlib : free;
    enum at = "/tmp/ground-direct-sent-test\0";
    auto f = fopen(at.ptr, "wb");
    assert(f !is null);
    enum other = "/t/other.jsonl\t1234567890\n";
    foreach (i; 0 .. (5 * 1024 * 1024) / other.length) fwrite(other.ptr, 1, other.length, f);
    enum first = "/t/a.jsonl\t121645386\n", newest = "/t/a.jsonl\t129061314\n";
    fwrite(first.ptr, 1, first.length, f);
    fwrite(newest.ptr, 1, newest.length, f);
    fclose(f);
    scope (exit) remove(at.ptr);
    auto text = readWhole(at.ptr);
    scope (exit) free(cast(void*) text.ptr);
    assert(text.length > 5 * 1024 * 1024);
    assert(sentUpTo(text, "/t/a.jsonl") == 129061314);
    assert(readWhole("/tmp/ground-direct-sent-none\0".ptr).length == 0);
}

// "Software needs to be more lean, more based on what is actually happening."
// 「[Opus 5.6] Recorded on l, 2026-12-24: 25,576 lines of what was sent, of 494 files, and every」
// 「[Opus 5.6] file's asking read all of them: 270 ms of every sky, every 30 seconds.」
unittest {
    import direct : foldedInto;
    import core.stdc.stdlib : malloc, free;
    enum said = "/t/a.jsonl\t120\n/t/b.jsonl\t7\nno tab here\n/t/a.jsonl\t340\n/t/c d.jsonl\t9\n/t/a.jsonl\tnot a number\n/t/b.jsonl\t8\n";
    auto into = cast(char*) malloc(said.length + 1);
    scope (exit) free(into);
    auto folded = into[0 .. foldedInto(said, into[0 .. said.length + 1])];
    assert(folded == "/t/a.jsonl\t340\n/t/c d.jsonl\t9\n/t/b.jsonl\t8\n", "one line a file, the last said that reads");
    foreach (path; ["/t/a.jsonl", "/t/b.jsonl", "/t/c d.jsonl", "/t/none.jsonl"])
        assert(sentUpTo(folded, path) == sentUpTo(said, path), "every file is sent on from where it was");
    assert(foldedInto("/t/a.jsonl\t5", into[0 .. said.length + 1]) == "/t/a.jsonl\t5\n".length, "a last line without its newline counts");
    assert(foldedInto("", into[0 .. said.length + 1]) == 0);
}

unittest {
    // 「[Opus 5.6] The file itself: folded once it says each file more than twice over, and left as it is below that.」
    import direct : foldSent, sentFile, readWhole;
    import core.stdc.stdio : fopen, fclose, fprintf, remove;
    import core.stdc.stdlib : free;
    auto f = fopen(sentFile(), "wb");
    assert(f !is null);
    foreach (i; 0 .. 5000) fprintf(f, "/t/%d.jsonl\t%d\n", i % 100, i);
    fclose(f);
    scope (exit) remove(sentFile());
    foldSent("");
    auto text = readWhole(sentFile());
    size_t lines;
    foreach (c; text) if (c == '\n') lines++;
    assert(lines == 100);
    assert(sentUpTo(text, "/t/0.jsonl") == 4900);
    assert(sentUpTo(text, "/t/99.jsonl") == 4999);
    free(cast(void*) text.ptr);

    f = fopen(sentFile(), "ab");
    fprintf(f, "/t/7.jsonl\t6000\n");
    fclose(f);
    foldSent("");
    text = readWhole(sentFile());
    scope (exit) free(cast(void*) text.ptr);
    lines = 0;
    foreach (c; text) if (c == '\n') lines++;
    assert(lines == 101, "one line more is no reason to write the file again");
    assert(sentUpTo(text, "/t/7.jsonl") == 6000);
}

private const(char)[] asked(sqlite3* db, const(char)[] json, const(char)* q) {
    __gshared char[4096] out_ = 0;
    sqlite3_stmt* s;
    if (sqlite3_prepare_v2(db, q, -1, &s, null) != SQLITE_OK) return "prepare failed";
    sqlite3_bind_text(s, 1, json.ptr, cast(int) json.length, SQLITE_TRANSIENT);
    size_t n = 0;
    if (sqlite3_step(s) == SQLITE_ROW) {
        auto t = sqlite3_column_text(s, 0);
        if (t !is null) while (t[n] != 0 && n < out_.length) { out_[n] = t[n]; n++; }
    }
    sqlite3_finalize(s);
    return out_[0 .. n];
}

unittest {
    // The rows of a batch are the rows the store holds of the same lines: the
    // same id, so a line that reached k another way is the same row there.
    sqlite3* db;
    assert(sqlite3_open(":memory:\0".ptr, &db) == SQLITE_OK);
    assert(applySchema(db));

    enum first = `{"type":"user","timestamp":"2026-08-19T00:42:08.852Z","message":{"content":"say \"hi\"\n"}}`;
    enum second = `{"type":"mode"}`;
    enum content = first ~ "\n" ~ second ~ "\n" ~ `{"type":"half`;

    __gshared Batch b;
    batchFrom(b, content, 100, "/t/a b.jsonl", "sess-d", 1_800_000_000, 256);
    assert(b.rows == 2, "whole lines only");
    assert(b.end == 100 + first.length + 1 + second.length + 1);
    auto json = b.slice();

    assert(asked(db, json, "SELECT json_valid(?1)\0") == "1", "the batch is JSON");
    assert(asked(db, json, "SELECT json_array_length(?1)\0") == "2");
    assert(asked(db, json, "SELECT json_extract(?1, '$[0].id')\0") == "ground:transcript:/t/a b.jsonl:100");
    assert(asked(db, json, "SELECT json_extract(?1, '$[0].predicates[0]')\0") == "transcript:line");
    assert(asked(db, json, "SELECT json_extract(?1, '$[0].contexts[0]')\0") == "session:sess-d");
    assert(asked(db, json, "SELECT json_extract(?1, '$[0].subjects[0]')\0") == "session:sess-d");
    assert(asked(db, json, "SELECT json_extract(?1, '$[0].actors[0]')\0") == "ground");
    assert(asked(db, json, "SELECT json_extract(?1, '$[0].attributes.line')\0") == first, "the line whole, as written");
    assert(asked(db, json, "SELECT json_extract(?1, '$[0].attributes.offset')\0") == "100");
    assert(asked(db, json, "SELECT json_extract(?1, '$[0].timestamp')\0") == "1787100128", "at the moment the line gives");
    assert(asked(db, json, "SELECT json_extract(?1, '$[1].timestamp')\0") == "1800000000", "a line that gives none, now");
    assert(asked(db, json, "SELECT json_extract(?1, '$[1].id') = 'ground:transcript:/t/a b.jsonl:' || json_extract(?1, '$[1].attributes.offset')\0") == "1",
        "a row's id ends with where its line starts");
    assert(asked(db, json, "SELECT json_extract(?1, '$[1].attributes.offset') = 100 + length(CAST(json_extract(?1, '$[0].attributes.line') AS BLOB)) + 1\0") == "1");
    sqlite3_close(db);
}

unittest {
    // A batch takes as many rows as it is told, and says where it stopped.
    enum content = `{"a":1}` ~ "\n" ~ `{"a":2}` ~ "\n" ~ `{"a":3}` ~ "\n";
    __gshared Batch b;
    batchFrom(b, content, 0, "/t/c.jsonl", "s", 1, 2);
    assert(b.rows == 2);
    assert(b.end == 16);
}

// k keeps an attestation of at most a megabyte (QNTX crates/ats-duckdb/src/ffi.rs),
// and refused a 1.08 MB line: every file stopped behind it (2026-11-21). A file
// stops at the line the node refused, the lines before it are sent, and the
// other files go on. The line is asked again later, never passed over.
unittest {
    import direct : stuckAt;
    enum content = `{"a":1}` ~ "\n" ~ `{"a":2}` ~ "\n" ~ `{"a":3}` ~ "\n";
    __gshared Batch b;
    batchFrom(b, content, 50, "/t/c.jsonl", "s", 1, 256);
    assert(b.rows == 3);
    assert(b.starts[0] == 50 && b.starts[1] == 58 && b.starts[2] == 66, "where each row's line starts");

    // <path> TAB <offset> TAB <unix time>: the last said for a file stands.
    enum kept = "/t/a.jsonl\t120\t1000\n/t/b.jsonl\t7\t900\n/t/a.jsonl\t120\t5000\n";
    assert(stuckAt(kept, "/t/a.jsonl", 120) == 5000, "stuck there, since then");
    assert(stuckAt(kept, "/t/a.jsonl", 340) == 0, "past it, it is not stuck");
    assert(stuckAt(kept, "/t/c.jsonl", 0) == 0);
}

// 600 lines a second stopped k's node: "the operational store did not answer
// in 1m0s" (2026-11-21T14:59Z). A batch is small, and the wait after one is
// twice what the node took to answer it, so the node gives this at most a
// third of its time.
unittest {
    import direct : waitAfter, BATCH_BYTES;
    enum content = `{"a":1}` ~ "\n" ~ `{"a":2}` ~ "\n" ~ `{"a":3}` ~ "\n";
    __gshared Batch b;
    batchFrom(b, content, 0, "/t/c.jsonl", "s", 1, 256, 10);
    assert(b.rows == 1, "a batch past its bytes takes no more rows, and always one");
    batchFrom(b, content, 0, "/t/c.jsonl", "s", 1, 256, BATCH_BYTES);
    assert(b.rows == 3);

    assert(waitAfter(1_000_000) == 2_000_000, "twice what the node took");
    assert(waitAfter(10_000) == 250_000, "and never less than a quarter second");
    assert(waitAfter(60_000_000) == 30_000_000, "nor more than half a minute");
}

// Paced by twice the node's answer time, k's node still stopped (2026-11-21
// 17:11Z): k was at 49% I/O wait with nothing sent to it. A batch is sixteen
// lines, and a node that takes more than two seconds over one is busy: the
// pass ends there and nothing more is sent until the caller comes back.
unittest {
    import direct : nodeBusy, TRICKLE_ROWS, TRICKLE_BYTES;
    assert(TRICKLE_ROWS == 16);
    assert(TRICKLE_BYTES == 64 * 1024);
    assert(!nodeBusy(1_999_999, TRICKLE_ROWS));
    assert(nodeBusy(2_000_001, TRICKLE_ROWS), "slower than two seconds over sixteen lines is a node to leave alone");
}

// "considering there will be stretches where k wont be ringing the bell, as in,
// no deploys during the night"
// A batch the node answers fast is followed by one twice its size, up to
// BATCH_ROWS and BATCH_BYTES; one it is slow over brings the next back to the
// trickle. The node's own answers set the size, not the clock.
unittest {
    import direct : Pace, paceAfter, TRICKLE_ROWS, TRICKLE_BYTES, BATCH_ROWS, BATCH_BYTES, FAST_US;
    Pace p;
    // k writes a batch at once: 16 rows came in at 8-43 rows/s, 256 at 59-710
    // (Cumulus, from k's put= times, 2026-11-22). A pass starts at a full batch.
    assert(p.rows == BATCH_ROWS && p.bytes == BATCH_BYTES, "a pass starts at a full batch");
    p.rows = TRICKLE_ROWS;
    p.bytes = TRICKLE_BYTES;
    paceAfter(p, FAST_US - 1);
    assert(p.rows == 2 * TRICKLE_ROWS && p.bytes == 2 * TRICKLE_BYTES, "a fast answer doubles the next batch");
    foreach (i; 0 .. 10) paceAfter(p, 1000);
    assert(p.rows == BATCH_ROWS && p.bytes == BATCH_BYTES, "and never past a batch");
    paceAfter(p, FAST_US + 1);
    assert(p.rows == BATCH_ROWS, "an answer neither fast nor slow keeps the size");
    paceAfter(p, 10_000_001);
    assert(p.rows == TRICKLE_ROWS && p.bytes == TRICKLE_BYTES, "a slow answer goes back to the trickle");
}

// "i want all agent traces"
// The hook rows set aside from the stream through q (DIRECT_ONLY) go to the node
// directly too, read from the store in rowid order from where they were last
// sent, in the shape the stream gives a row: a tool's output stays home.
// A kept transcript line is not among them; it goes from its file.
unittest {
    import direct : rowsBatch, STORE_KEY;
    import db : sqlite3_exec;
    sqlite3* db;
    assert(sqlite3_open(":memory:", &db) == SQLITE_OK);
    assert(applySchema(db));
    enum ins = "INSERT INTO attestations (id, subjects, predicates, contexts, actors, timestamp, source, attributes, qntx_at) VALUES "
        ~ "('a', '[\"s\"]', '[\"Stop\"]', '[\"c\"]', '[\"ground\"]', '2026-10-01T00:00:00Z', 'ground', '{\"x\":1}', 2),"
        ~ "('b', '[\"s\"]', '[\"transcript:line\"]', '[\"c\"]', '[\"ground\"]', '2026-10-01T00:00:00Z', 'ground', '{\"line\":\"l\"}', 2),"
        ~ "('c', '[\"s\"]', '[\"Stop\"]', '[\"c\"]', '[\"ground\"]', '2026-10-01T00:00:00Z', 'ground', '{\"x\":2}', 0),"
        ~ "('d', '[\"s\"]', '[\"PostToolUse\"]', '[\"c\"]', '[\"ground\"]', '2026-10-01T00:00:00Z', 'ground', "
        ~ "'{\"tool_name\":\"Bash\",\"tool_input\":{\"command\":\"ls\"},\"tool_response\":\"SECRET-OUTPUT\"}', 2),"
        ~ "('e', '[\"s\"]', '[\"Notification\"]', '[\"c\"]', '[\"ground\"]', '2026-10-01T00:00:00Z', 'ground', '{\"x\":3}', 2)\0";
    assert(sqlite3_exec(db, ins.ptr, null, null, null) == SQLITE_OK);

    __gshared Batch b;
    rowsBatch(db, b, 0, 16, 64 * 1024);
    assert(b.rows == 3, "only rows set aside, and no transcript line");
    assert(b.starts[0] == 1 && b.starts[1] == 4 && b.starts[2] == 5, "in rowid order");
    assert(b.end == 5, "sent up to the last row taken");
    assert(contains(b.slice(), `"id":"a"`) && contains(b.slice(), `"id":"d"`) && contains(b.slice(), `"id":"e"`));
    assert(!contains(b.slice(), `"id":"b"`) && !contains(b.slice(), `"id":"c"`));
    assert(contains(b.slice(), `"command":"ls"`), "a tool row goes as the stream gives it");
    assert(!contains(b.slice(), "SECRET-OUTPUT"), "and its output stays home");
    assert(b.slice()[0] == '[' && b.slice()[$ - 1] == ']');

    rowsBatch(db, b, 4, 16, 64 * 1024);
    assert(b.rows == 1 && b.starts[0] == 5, "from where they were last sent");
    rowsBatch(db, b, 0, 2, 64 * 1024);
    assert(b.rows == 2 && b.end == 4, "no more rows than asked");
    assert(!rowsBatch(db, b, 0, 2, 64 * 1024), "rows taken: the store is not said to hold none");
    assert(rowsBatch(db, b, 5, 16, 64 * 1024), "read to its end, the store holds none after the last");
    assert(b.rows == 0, "nothing after the last");
    assert(STORE_KEY.length > 0);

    // 「[Fable 5.2] A search that found nothing is not made again: the rows are sent up to the store's」
    // 「[Fable 5.2] newest, so the next search begins there and not where the last row set aside stood.」
    import direct : newestRow;
    enum later = "INSERT INTO attestations (id, subjects, predicates, contexts, actors, timestamp, source, attributes, qntx_at) VALUES "
        ~ "('f', '[\"s\"]', '[\"transcript:line\"]', '[\"c\"]', '[\"ground\"]', '2026-10-01T00:00:00Z', 'ground', '{\"line\":\"l\"}', 2),"
        ~ "('g', '[\"s\"]', '[\"Stop\"]', '[\"c\"]', '[\"ground\"]', '2026-10-01T00:00:00Z', 'ground', '{\"x\":4}', 1797000000)\0";
    assert(sqlite3_exec(db, later.ptr, null, null, null) == SQLITE_OK);
    assert(newestRow(db) == 7, "the newest row, whatever it is");
    assert(rowsBatch(db, b, 5, 16, 64 * 1024) && b.rows == 0, "rows came after, none of them set aside");
    assert(rowsBatch(db, b, newestRow(db), 16, 64 * 1024), "and from the newest there is nothing to read");
    enum aside = "INSERT INTO attestations (id, subjects, predicates, contexts, actors, timestamp, source, attributes, qntx_at) VALUES "
        ~ "('h', '[\"s\"]', '[\"Stop\"]', '[\"c\"]', '[\"ground\"]', '2026-10-01T00:00:00Z', 'ground', '{\"x\":5}', 2)\0";
    assert(sqlite3_exec(db, aside.ptr, null, null, null) == SQLITE_OK);
    assert(!rowsBatch(db, b, 7, 16, 64 * 1024) && b.rows == 1 && b.starts[0] == 8, "a row set aside after it is still taken");
    sqlite3_close(db);
}

// At night k took 2.3 s over 256 rows, 9 ms a row, and each such batch rested
// the stream ten minutes (2026-11-21T23:19Z..00:01Z). A large batch slower than
// two seconds halves the next; only sixteen rows slower than two seconds, or
// any batch slower than ten, is a node to leave alone.
unittest {
    import direct : Pace, paceAfter, nodeBusy, TRICKLE_ROWS, TRICKLE_BYTES, BATCH_ROWS, BATCH_BYTES;
    assert(!nodeBusy(2_400_000, 256), "256 rows in 2.4 s is a node keeping up");
    assert(nodeBusy(2_400_000, TRICKLE_ROWS), "sixteen rows in 2.4 s is not");
    assert(nodeBusy(10_000_001, 256), "nor is any batch past ten seconds");

    Pace p;
    p.rows = BATCH_ROWS;
    p.bytes = BATCH_BYTES;
    paceAfter(p, 2_400_000);
    assert(p.rows == BATCH_ROWS / 2 && p.bytes == BATCH_BYTES / 2, "a slow large batch halves the next");
    foreach (i; 0 .. 10) paceAfter(p, 2_400_000);
    assert(p.rows == TRICKLE_ROWS && p.bytes == TRICKLE_BYTES, "and never below the trickle");
}

// "this means this should not be pbt authored, humans have no business in owning this part"
// The node a sky sends to directly is the one `ground keep send` last sent to,
// kept beside the store; with none kept, a sky sends nothing directly.
unittest {
    import direct : directNodeOf;
    assert(directNodeOf("") == "", "none kept, none sent to");
    assert(directNodeOf("http://k.tail.sbvh.nl:8770\n") == "http://k.tail.sbvh.nl:8770");
    assert(directNodeOf("http://k.tail.sbvh.nl:8770") == "http://k.tail.sbvh.nl:8770");
    assert(directNodeOf("  \n") == "", "blank is none");
    assert(directNodeOf("kapteyn:8770\n") == "", "only an http node");
}

// A sky passes every half minute. A node that was slow or away is left alone
// for DIRECT_REST seconds, kept beside the store, as the stream left k ten
// minutes (2026-11-21).
unittest {
    import direct : restOf, DIRECT_REST;
    assert(restOf("") == 0);
    assert(restOf("1795300000\n") == 1795300000);
    assert(restOf("soon") == 0);
    assert(DIRECT_REST == 600);
}

// "keep sending without resting on slow batches, since a slow batch still lands"
// (Cumulus, from k's log, 2026-11-22, after k's store moved to its own disk).
// A slow batch makes the next one small; only a batch that did not land ends
// the pass and rests the node.
unittest {
    import direct : endsPass;
    assert(!endsPass(true, 30_000_000, 16), "a slow batch that landed goes on");
    assert(!endsPass(true, 11_000_000, 256));
    assert(endsPass(false, 0, 256), "a batch that did not land ends the pass");
}

// "Error is the wrong category here"
// 「[Sonnet 5.6] Recorded on l, 2026-12-23 to 29: laye answered 503 for a primary that was down, and each」
// 「[Sonnet 5.6] pass said it to sentry. A far end that did not serve the ask is unreachable, whoever says so,」
// 「[Sonnet 5.6] and the lines stay where they were. A refusal of what ground asked with is ground's to say.」
unittest {
    import direct : sendDirect, sentFile, readWhole, Sent;
    import fakenode : node, http, heardAll;
    import matcher : indexOf;
    import core.stdc.stdio : fopen, fputs, fclose, remove;
    import core.stdc.stdlib : free;
    import core.sys.posix.sys.stat : mkdir;
    import core.sys.posix.unistd : rmdir;

    enum dir = "/tmp/ground-direct-away-test\0";
    enum file = "/tmp/ground-direct-away-test/away.jsonl\0";
    mkdir(dir.ptr, 448);
    auto f = fopen(file.ptr, "wb");
    assert(f !is null);
    fputs("{\"type\":\"user\"}\n", f);
    fclose(f);
    scope (exit) { remove(file.ptr); rmdir(dir.ptr); }

    const(char)[][1] roots = [dir[0 .. $ - 1]];
    static long sentOfIt() {
        auto text = readWhole(sentFile());
        scope (exit) free(cast(void*) text.ptr);
        return sentUpTo(text, file[0 .. $ - 1]);
    }

    enum away = http!("503 Service Unavailable", "QNTX did not answer, and laye is still here: client error (Connect)");
    enum signed = http!("200 OK", `{"authorization":"Signed a.b.c"}`);

    // The primary is away, and laye says so.
    {
        auto primary = node(away);
        auto target = node(away);
        auto s = sendDirect(primary.url(), target.url(), roots[], 5);
        heardAll(primary);
        heardAll(target);
        assert(!s.ok && s.halt);
        assert(s.unreachable, "a primary that laye says is down was said as ground's failure");
        assert(sentOfIt() == 0, "lines that were not sent are still to send");
    }

    // The primary signs, and the node is away.
    {
        auto primary = node(signed);
        auto target = node(away);
        auto s = sendDirect(primary.url(), target.url(), roots[], 5);
        heardAll(primary);
        heardAll(target);
        assert(!s.ok && s.halt);
        assert(s.unreachable, "a node that did not serve the batch was said as ground's failure");
        assert(sentOfIt() == 0);
    }

    // A refusal is ground's, and says the status even when the body is empty.
    {
        auto primary = node(http!("401 Unauthorized", ""));
        auto target = node(away);
        auto s = sendDirect(primary.url(), target.url(), roots[], 5);
        heardAll(primary);
        heardAll(target);
        assert(!s.ok && s.halt && !s.unreachable);
        assert(indexOf(s.why(), "answered 401") >= 0, s.why());
    }
}

// 「[Sonnet 5.6] A line the node refused is said even when a far end goes away later in the same pass.」
unittest {
    import direct : saidOf, Sent;
    Sent s;
    assert(!saidOf(s), "a pass that went well has nothing to say");
    s.ok = false;
    assert(saidOf(s));
    s.unreachable = true;
    assert(!saidOf(s));
    s.stuck = 1;
    assert(saidOf(s), "a refused line was swallowed by an outage after it");
}
