module handed;

// "can you at least make sure we have K side obs into T rituals ?"
// "my original ask is still a real ask"
// 「[Fable 5.2] One pass of the stream for a ground that reaches no node itself: the list as one line on stdout,」
// 「[Fable 5.2] as a sky would post it to /api/attestations, then the node's answer on stdin, as」
// 「[Fable 5.2] whoever ran this got it. The one who runs it posts and signs; ground keeps the rows.」

enum BOOK_COMMAND = q"EOS
# hand out up to 64 waiting rows as the list a node takes, on one line, then read the node's answer:
ground handed
# up to 256:
ground handed 256
EOS";

extern (C) int getpid();

int handleHanded(const(char)[] most) {
    import core.stdc.stdio : stdin, stdout, stderr, fputs, fprintf, fread, fwrite, fclose, fflush;
    import core.stdc.time : time;
    import db : openDb, sqlite3_close;
    import stream : handOut, handBack, NODE_BODY_CAP, STREAM_TAKE_MOST;

    long take = 0;
    foreach (c; most) {
        if (c < '0' || c > '9') { fputs("ground handed: how many rows is a number\n", stderr); return 2; }
        take = take * 10 + (c - '0');
        if (take > STREAM_TAKE_MOST) break;
    }
    if (most.length == 0) take = 64;
    if (take < 1 || take > STREAM_TAKE_MOST) {
        fprintf(stderr, "ground handed: a pass is 1 to %d rows\n", cast(int) STREAM_TAKE_MOST);
        return 2;
    }

    auto db = openDb();
    if (db is null) { fputs("ground handed: the store would not open\n", stderr); return 1; }
    scope (exit) sqlite3_close(db);

    long pid = getpid();
    __gshared char[NODE_BODY_CAP] list = "";
    auto b = handOut(db, pid, cast(long) time(null), take, list[]);
    auto wrote = fwrite(list.ptr, 1, b.len, stdout);
    // 「[Fable 5.2] The list is one line, and its line break says it is whole: through ssh (t, 2026-12-23) a」
    // 「[Fable 5.2] far side that closed its output was not seen to have while it still read.」
    auto closed = fwrite("\n".ptr, 1, 1, stdout) == 1 ? fflush(stdout) : -1;
    if (b.rows == 0) return 0;
    if (wrote != b.len || closed != 0) {
        handBack(db, pid, b.rows, "", cast(long) time(null));
        fputs("ground handed: the list was not written whole, so its rows wait\n", stderr);
        return 1;
    }

    __gshared char[NODE_BODY_CAP] reply = "";
    size_t n = 0;
    while (n < reply.length) {
        auto got = fread(reply.ptr + n, 1, reply.length - n, stdin);
        if (got == 0) break;
        n += got;
    }
    if (n == reply.length) {
        handBack(db, pid, b.rows, "", cast(long) time(null));
        fputs("ground handed: the answer was larger than ground reads, so its rows wait\n", stderr);
        return 1;
    }
    auto r = handBack(db, pid, b.rows, reply[0 .. n], cast(long) time(null));
    fprintf(stderr, "ground handed: %lld rows out, %lld stored\n", cast(long) b.rows, cast(long) r.landed);
    if (n == 0) { fputs("ground handed: no answer came back, so its rows wait\n", stderr); return 1; }
    if (r.short_) { fputs("ground handed: the answer held fewer results than the rows handed out\n", stderr); return 1; }
    return r.retry ? 1 : 0;
}
