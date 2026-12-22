module behind;

// "i want to see it in ag, like red and bold that sky sends arent going anywhere and there is a backlog, and how big that backlog is."
// "think of one ] as a day"
// "it is a state change"
// "it is not an error like other sessions tried to make it"
//
// 「[Opus 5.5] How far behind sky is with the transcripts it sends a node directly (direct.d),」
// 「[Opus 5.5] said as it stands: what each file holds past what sky's own record says the node」
// 「[Opus 5.5] took. Sky is asked nothing, so a sky that sends nothing and finds nothing wrong,」
// 「[Opus 5.5] as from 2 to 19 December 2026, is as plain to see as one that failed.」
//
// "on piece 2, sky or ground knows this about itself right?"
// 「[Fable 5.2] And with the stream (stream.d): how many rows wait in the store, and since when the」
// 「[Fable 5.2] oldest of them does. In the ritual box on t, 2026-12-22, every row ground wrote waited.」

import zbuf : ZBuf;

enum BOOK_COMMAND = q"EOS
# how many days of transcripts the node has not been sent, and how many minutes the
# oldest row of the stream has waited, as the data ag draws:
ground behind
EOS";

struct Behind {
    long files;  // 「[Opus 5.5] files holding lines the node did not take」
    long bytes;  // 「[Opus 5.5] how much of them it did not take」
    long oldest; // 「[Opus 5.5] when the oldest of those lines was written, a unix time; 0 for none」
    long rows;   // 「[Fable 5.2] rows of the stream that wait」
    long since;  // 「[Fable 5.2] when the oldest of those rows was written, a unix time; 0 for none」
}

// 「[Opus 5.5] Whole days from the oldest line not taken until now. Under a day is none: a line」
// 「[Opus 5.5] just written waits for the next pass.」
long daysBehind(ref const Behind b, long now) {
    if (b.oldest <= 0 || now <= b.oldest) return 0;
    return (now - b.oldest) / 86_400;
}

// "Thats like, 40 minutes of knowing its bad"
// 「[Fable 5.2] Whole minutes from the oldest row that waits until now.」
long minutesBehind(ref const Behind b, long now) {
    if (b.since <= 0 || now <= b.since) return 0;
    return (now - b.since) / 60;
}

// 「[Opus 5.5] The time the first line here says it was written, as a transcript writes it;」
// 「[Opus 5.5] 0 when none of them says one.」
long firstTime(const(char)[] lines) {
    import collected : epochOf;
    enum key = `"timestamp":"`;
    enum whole = key.length + 19;
    if (lines.length < whole) return 0;
    foreach (i; 0 .. lines.length - whole + 1) {
        if (lines[i] != '"' || lines[i .. i + key.length] != key) continue;
        auto t = epochOf(lines[i + key.length .. i + whole]);
        if (t > 0) return t;
    }
    return 0;
}

// 「[Opus 5.5] Sky's record, every line of it read once: for each path, the offset last said.」
// 「[Opus 5.5] Asked a file at a time (direct.d sentUpTo) it is read whole for each.」
struct Record {
    private static struct Slot { const(char)[] path; long offset; }
    private Slot* slots;
    private size_t cap;

    @disable this(this);
    ~this() {
        import core.stdc.stdlib : free;
        free(slots);
    }

    // 「[Opus 5.5] False when there is no memory to hold it. The paths are slices of `said`.」
    bool of(const(char)[] said) {
        import core.stdc.stdlib : calloc, free;
        free(slots);
        size_t lines = 1;
        foreach (c; said) if (c == '\n') lines++;
        cap = 16;
        while (cap < lines * 2) cap *= 2;
        slots = cast(Slot*) calloc(cap, Slot.sizeof);
        if (slots is null) return false;
        size_t at = 0;
        while (at < said.length) {
            auto end = at;
            while (end < said.length && said[end] != '\n') end++;
            auto line = said[at .. end];
            at = end + 1;
            size_t tab = line.length;
            while (tab > 0 && line[tab - 1] != '\t') tab--;
            if (tab < 2 || tab == line.length) continue;
            long v = 0;
            foreach (c; line[tab .. $]) {
                if (c < '0' || c > '9') { v = -1; break; }
                v = v * 10 + (c - '0');
            }
            if (v < 0) continue;
            auto s = slotOf(line[0 .. tab - 1]);
            s.path = line[0 .. tab - 1];
            s.offset = v;
        }
        return true;
    }

    long offsetOf(const(char)[] path) { return slotOf(path).offset; }

    private Slot* slotOf(const(char)[] path) {
        ulong h = 14695981039346656037UL;
        foreach (c; path) { h ^= c; h *= 1099511628211UL; }
        auto i = cast(size_t)(h & (cap - 1));
        while (slots[i].path.length > 0 && slots[i].path != path) i = (i + 1) & (cap - 1);
        return &slots[i];
    }
}

// 「[Opus 5.5] How much of a file is read for the time of its first line not taken. When none of」
// 「[Opus 5.5] that says a time, the file's last write stands for it.」
private enum TIME_IN = 256 * 1024;

private bool addFile(ref Behind b, const(char)* path, size_t length, ref Record sent) {
    import core.stdc.stdio : fopen, fread, fclose, fseek, SEEK_SET;
    import core.sys.posix.sys.stat : stat, stat_t;
    import lineage : mtimeOf;
    stat_t st;
    if (stat(path, &st) != 0) return false;
    auto from = sent.offsetOf(path[0 .. length]);
    if (st.st_size <= from) return true;
    auto f = fopen(path, "rb");
    if (f is null) return false;
    __gshared char[TIME_IN] head = 0;
    fseek(f, from, SEEK_SET);
    auto n = fread(head.ptr, 1, head.length, f);
    fclose(f);
    auto when = firstTime(head[0 .. n]);
    if (when == 0) when = mtimeOf(path);
    b.files++;
    b.bytes += st.st_size - from;
    if (b.oldest == 0 || when < b.oldest) b.oldest = when;
    return true;
}

// 「[Opus 5.5] Every transcript under dir, as the direct sender goes through them (direct.d sendDir).」
// 「[Opus 5.5] False when one of them, or a folder, would not read: how far behind is not known then.」
bool addDir(ref Behind b, const(char)[] dir, ref Record sent, int depth = 0) {
    import core.sys.posix.dirent : opendir, readdir, closedir, DT_DIR, DT_REG;
    import core.stdc.errno : errno, ENOENT;
    import core.stdc.string : memcpy, strlen;
    if (depth > 8) return true;
    char[4096] path = 0;
    if (dir.length + 2 >= path.length) return false;
    memcpy(path.ptr, dir.ptr, dir.length);
    auto d = opendir(path.ptr);
    if (d is null) return errno == ENOENT;
    scope (exit) closedir(d);
    path[dir.length] = '/';
    bool all = true;
    for (auto e = readdir(d); e !is null; e = readdir(d)) {
        auto n = strlen(e.d_name.ptr);
        auto name = e.d_name.ptr[0 .. n];
        if (name == "." || name == "..") continue;
        auto len = dir.length + 1 + n;
        if (len + 1 >= path.length) { all = false; continue; }
        memcpy(path.ptr + dir.length + 1, name.ptr, n);
        path[len] = 0;
        if (e.d_type == DT_DIR) {
            if (!addDir(b, path[0 .. len], sent, depth + 1)) all = false;
            continue;
        }
        if (e.d_type != DT_REG || n < 6 || name[$ - 6 .. $] != ".jsonl") continue;
        if (!addFile(b, path.ptr, len, sent)) all = false;
    }
    return all;
}

void behindInto(ref ZBuf o, ref const Behind b, long now) {
    o.put(`{"days":`);
    o.putUint(cast(ulong) daysBehind(b, now));
    o.put(`,"files":`);
    o.putUint(cast(ulong) b.files);
    o.put(`,"bytes":`);
    o.putUint(cast(ulong) b.bytes);
    o.put(`,"oldest":`);
    o.putUint(cast(ulong) b.oldest);
    o.put(`,"minutes":`);
    o.putUint(cast(ulong) minutesBehind(b, now));
    o.put(`,"rows":`);
    o.putUint(cast(ulong) b.rows);
    o.put(`,"since":`);
    o.putUint(cast(ulong) b.since);
    o.put("}");
}

int handleBehind() {
    import core.stdc.stdio : stdout, stderr, fputs, fprintf, fopen, fseek, ftell, fread, fclose, SEEK_END, SEEK_SET;
    import core.stdc.stdlib : malloc, free;
    import core.stdc.time : time;
    import direct : sentFile, directNodeKept;
    import transcript : transcriptRoots;

    Behind b;
    // 「[Opus 5.5] A ground that sends no node directly is behind with none.」
    if (directNodeKept()) {
        auto roots = transcriptRoots();
        if (roots.length == 0) { fputs("ground behind: no HOME, so no transcripts\n", stderr); return 1; }
        char* text;
        scope (exit) free(text);
        size_t n = 0;
        auto at = sentFile();
        auto f = at is null ? null : fopen(at, "rb");
        if (f !is null) {
            fseek(f, 0, SEEK_END);
            auto size = cast(size_t) ftell(f);
            fseek(f, 0, SEEK_SET);
            text = cast(char*) malloc(size + 1);
            if (text !is null) n = fread(text, 1, size, f);
            fclose(f);
            if (text is null || n != size) { fputs("ground behind: what was sent would not read\n", stderr); return 1; }
        }
        Record sent;
        if (!sent.of(text[0 .. n])) { fputs("ground behind: no memory to hold what was sent\n", stderr); return 1; }
        foreach (root; roots)
            if (!addDir(b, root, sent)) {
                fprintf(stderr, "ground behind: not every transcript under %.*s would read\n", cast(int) root.length, root.ptr);
                return 1;
            }
    }
    {
        import db : openDb, sqlite3_close;
        import stream : standing, waitingSince;
        auto db = openDb();
        if (db is null) { fputs("ground behind: the store would not open, so what waits in it is not known\n", stderr); return 1; }
        b.rows = standing(db).pending;
        b.since = waitingSince(db);
        sqlite3_close(db);
    }
    __gshared ZBuf o;
    o.reset();
    behindInto(o, b, cast(long) time(null));
    o.put("\n");
    fputs(o.ptr(), stdout);
    return 0;
}
