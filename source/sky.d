module sky;

// BOOK_GLOSSARY **Sky**: 「[Opus 5.6] One courier per session, spawned by the hooks: every five seconds it hands its session what is addressed to it, ships and streams what is pending, and computes nothing about any of it.」
//
// ground_sky <cwd>
// "sky whispers" / "sky doesnt compute"
//
// "one sky per session, newest wins"
// 「[Opus 5.6] Hooks spawn one at every PostToolUse, Stop and SessionStart, with asyncRewake and」
// 「[Opus 5.6] a day's timeout. The session's pid file names the one that carries it and the folder」
// 「[Opus 5.6] it stands in. Spawned in that folder, the next leaves; spawned in another, it takes」
// 「[Opus 5.6] the session, and the one before it leaves after its pass. A Stop's replaces it at once.」
//
// Every five seconds it reads what is addressed to its session, or to the
// project its tree is in, and hands it in by writing it to stderr and exiting
// 2, which wakes the session. A receipt row per message per session is what
// makes a delivery once rather than forever. A pass with nothing to hand in
// ships the outbox and the timing rows to sentry and streams the hook rows to
// the QNTX node (stream.d); a hook opens no socket, this is the one process
// of a session that does.
//
// It computes nothing about what it carries and says nothing of its own to a
// session. A push and a dispatch are facts written for the stream and
// receipted here unspoken; the node waits on the run where the socket is and
// leaves the verdict on the status line ug polls, ug writes it down as news
// for the session, and this loop carries the news like any other row. A
// deferred message is a row with an `after` gate, carried when it opens.
// What sky could not do itself goes to sentry: an asyncRewake wakes every
// session there is, and a courier's trouble is not worth a turn of each.
enum BOOK_COMMAND = q"EOS
# the courier, with "timeout": 86400 on its hook entry
ground_sky $PWD
EOS";

import db : sqlite3, sqlite3_close, openDb, ZBuf, SQLITE_DONE;
import immediate : readImmediateMessage, markImmediateDelivered;
import stream : Pass;
import core.stdc.stdio : stderr, fputs, fwrite, FILE;

extern (C) {
    uint sleep(uint seconds);
    int getpid();
    int getppid();
    int kill(int pid, int sig);
    FILE* fopen(const(char)* path, const(char)* mode);
    int fclose(FILE* f);
    int fprintf(FILE* f, const(char)* fmt, ...);
    size_t fread(void* ptr, size_t size, size_t nmemb, FILE* stream);
    int rename(const(char)* oldpath, const(char)* newpath);
    int remove(const(char)* path);
    FILE* popen(const(char)* command, const(char)* mode);
    int pclose(FILE* stream);
}

// 「[Opus 5.6] What the record calls this process, and the files it holds and claims a」
// session by. Rows written before the rename say watch.
enum KIND = "sky";
enum SESSION_FILE = "sky-session-";
enum CLAIM_FILE = "sky-claim-";

// The receipt is what makes delivery once rather than forever: without it the
// next read returns the same row, and the loop that reads it does not end. So
// a receipt that did not land stops the drain and says so.
// Sky says nothing to a session. It carries what other writers left, and what
// it could not do itself reaches sentry: an asyncRewake wakes every session
// there is, and a retry is not worth a turn of each of them.
private void toSentry(string origin, string message, int exitCode,
                      const(char)[] sessionId, const(char)[] detail) {
    import errors : GroundError, reportQuietly;
    import core.stdc.time : time;
    GroundError err;
    err.origin      = origin;
    err.message     = message;
    err.exitCode    = exitCode;
    err.sessionId   = cast(string) sessionId;
    err.controlName = KIND;
    err.timestamp   = cast(long) time(null);
    err.stderr      = cast(string) detail;
    reportQuietly(err);
}

// 「[Opus 5.6] What a pass handed over whose receipt the node is still to be told, kept until the pass has shut the store.」
struct Handed {
    ZBuf kept;

    bool add(const(char)[] msgId, const(char)[] projectContext) {
        auto before = kept.len;
        kept.put(msgId);
        kept.putChar('\t');
        kept.put(projectContext);
        kept.putChar('\n');
        if (!kept.over) return true;
        kept.over = false;
        kept.len = before;
        kept.data[before] = '\0';
        return false;
    }

    // 「[Opus 5.6] The next one from `at` on, and `at` past it. False when there is none.」
    bool next(ref size_t at, out const(char)[] msgId, out const(char)[] projectContext) return {
        if (at >= kept.len) return false;
        auto tab = at;
        while (kept.data[tab] != '\t') tab++;
        auto end = tab;
        while (kept.data[end] != '\n') end++;
        msgId = kept.data[at .. tab];
        projectContext = kept.data[tab + 1 .. end];
        at = end + 1;
        return true;
    }
}

private __gshared Handed toBeSaid;

// "weird, we have deathnote, but nothing for when a sky crashes for whatever reason?"
// 「[Opus 5.6] It left one, on 2026-12-31 at 04:41:11: SIGBUS in sqlite. This fork was made with ground.db open, so」
// 「[Opus 5.6] the child wrote with none of its locks (forkguard.d), and its receipt was never written down. It is」
// 「[Opus 5.6] made once the store is shut, by the guard that refuses it otherwise.」
private void sayReceived(const(char)[] sessionId) {
    import say : NEWS_ROW, toldTheNode;
    import forkguard : forkClean;
    // 「[Fable 5.2] Said apart from the hand-over, and again when the node does not」
    // 「[Fable 5.2] answer: a node still answering the saying itself answered no」
    // 「[Fable 5.2] receipt sent four seconds after it, and the Task of what the」
    // 「[Fable 5.2] session had in hand ended as not received. The session is not」
    // 「[Fable 5.2] kept waiting on the node for it.」
    import core.sys.posix.unistd : _exit, sleep;
    import core.sys.posix.signal : signal, SIGCHLD, SIG_IGN;
    size_t at = 0;
    const(char)[] msgId, projectContext;
    while (toBeSaid.next(at, msgId, projectContext)) {
        signal(SIGCHLD, SIG_IGN);
        auto apart = forkClean("sky.received", sessionId);
        if (apart == 0) {
            const(char)[] why;
            // 「[Opus 5.6] News the node no longer holds was no Task waiting to be」
            // 「[Opus 5.6] received, or one that ended: it is not asked for again.」
            bool gone = false;
            foreach (attempt; 0 .. 6) {
                why = toldTheNode(sessionId, msgId[NEWS_ROW.length .. $]);
                import matcher : indexOf;
                gone = indexOf(why, " answered 404") >= 0;
                if (why.length == 0 || gone) break;
                sleep(10);
            }
            if (why.length > 0 && !gone)
                toSentry("sky.received", "what was handed to the session was not said to the node as received", 1, sessionId, why);
            // 「[Opus 5.6] Written down in ground's own store, said or not: k handed a」
            // 「[Opus 5.6] session its words three times, no receipt reached the node,」
            // 「[Opus 5.6] and nothing on k said whether one was ever sent.」
            {
                import db : openDb, sqlite3_close;
                auto own = openDb();
                if (own !is null) {
                    markImmediateDelivered(own, msgId, projectContext, sessionId,
                        why.length == 0 ? "receipt-said:" : "receipt-unsaid:");
                    sqlite3_close(own);
                }
            }
            _exit(0);
        }
        if (apart < 0)
            toSentry("sky.received", "the receipt could not be said apart from the hand-over, and was not said", 1, sessionId, msgId);
    }
    toBeSaid.kept.reset();
}

private bool receipt(sqlite3* db, const(char)[] msgId, const(char)[] projectContext,
                     const(char)[] sessionId, const(char)[] mark) {
    if (markImmediateDelivered(db, msgId, projectContext, sessionId, mark)) {
        // "A SESSION THATS SENDING TO ANOTHER SESSION BY NAME IS TOLD ABOUT THE MESSAGE BEING RECEIVED OR NOT"
        // News handed to a session is said to the node as received, by the
        // session's own key: what was said to its name is a Task there, and
        // this is what completes it.
        import say : NEWS_ROW;
        if (sessionId.length > 0 && msgId.length > NEWS_ROW.length && msgId[0 .. NEWS_ROW.length] == NEWS_ROW) {
            if (!toBeSaid.add(msgId, projectContext))
                toSentry("sky.received", "more was handed over in one pass than its receipts are kept for, and this one was not said", 1, sessionId, msgId);
        }
        return true;
    }
    toSentry("sky.receipt",
             "the delivery receipt did not land, so this message would be handed over without end",
             1, "", msgId);
    return false;
}

const(char)[] getHome() {
    import core.stdc.stdlib : getenv;
    auto h = getenv("HOME");
    if (h is null) return null;
    size_t len = 0;
    while (h[len] != 0) len++;
    return h[0 .. len];
}

// Build path: ~/.local/share/ground/<prefix><key><suffix>
size_t buildGroundPath(ref char[512] buf, const(char)[] prefix, const(char)[] key, const(char)[] suffix) {
    size_t pos = 0;
    version (unittest) {
        import db : storeDir;
        auto dir = storeDir();
        if (dir is null) return 0;
        foreach (c; dir) { if (pos < 510) buf[pos++] = c; }
        if (pos < 510) buf[pos++] = '/';
    } else {
        auto home = getHome();
        if (home is null) return 0;
        foreach (c; home) { if (pos < 510) buf[pos++] = c; }
        foreach (c; "/.local/share/ground/") { if (pos < 510) buf[pos++] = c; }
    }
    foreach (c; prefix) { if (pos < 510) buf[pos++] = c; }
    foreach (c; key) { if (pos < 510) buf[pos++] = c; }
    foreach (c; suffix) { if (pos < 510) buf[pos++] = c; }
    buf[pos] = 0;
    return pos;
}

// Last segment of cwd path, safe for filenames (no slashes).
const(char)[] cwdLeaf(const(char)[] path) {
    if (path.length == 0) return "unknown";
    // Strip trailing slash
    while (path.length > 0 && path[$ - 1] == '/') path = path[0 .. $ - 1];
    // Find last slash
    size_t last = path.length;
    while (last > 0 && path[last - 1] != '/') last--;
    return path[last .. $];
}

// Everything a pid file can hold that is not a live pid reaches the caller
// as 0, and 0 is never signalled: kill(0, SIGTERM) hits the whole group.
int parsePid(const(char)[] text) {
    int pid = 0;
    foreach (c; text) {
        if (c < '0' || c > '9') break;
        pid = pid * 10 + (c - '0');
    }
    return pid;
}

// A watcher's parent is claude. ppid 1 means the session it would wake is
// gone, and nothing will ever replace it — that happens at the session's
// own Stop, which will not happen again.
bool orphaned(int ppid) { return ppid <= 1; }

// 「[Opus 5.6] What the record calls the folder a sky stands in: its last name.」
private const(char)[] treeKey(const(char)[] cwd) {
    size_t start;
    foreach (i, c; cwd) if (c == '/') start = i + 1;
    return cwd[start .. $];
}

// 「[Opus 5.6] Whether the pid in the session's file still carries it. kill(pid, 0) answers 0」
// for a process a Stop has just signalled and that has not yet gone, and the
// replacement that Stop spawned was refusing itself on that answer.
bool skyHeld(bool alive, bool endedInRecord) {
    return alive && !endedInRecord;
}

// 「[Opus 5.6] Whether a sky leaves the session to the one that carries it: it does when that one」
// 「[Opus 5.6] stands in the same folder, and a Stop's never does. `ground stop` and `ground sky`」
// 「[Opus 5.6] are two hooks run together, with no order between them, so the replacing is done by」
// 「[Opus 5.6] the one process that is the replacement.」
bool givesWay(bool stopEvent, bool sameFolder) {
    return sameFolder && !stopEvent;
}

// Whether the holder is gone with its row still open: it could not write its
// own ending, and the one that finds it so writes it.
bool diedUnsaid(bool alive, bool endedInRecord) {
    return !alive && !endedInRecord;
}

// Whether one more message, its prefix and its separator fit the batch whole.
bool batchFits(size_t used, size_t cap, size_t message) {
    return used + 1 + "ground: ".length + message <= cap;
}

bool pidAlive(long pid) {
    return pid > 0 && kill(cast(int) pid, 0) == 0;
}

// 「[Opus 5.6] The session's file: the pid that carries it, then the folder it stands in, whole.」
private struct Carrier {
    int pid;
    char[4096] folderBuf = 0;
    size_t folderLen;
    const(char)[] folder() const return { return folderBuf[0 .. folderLen]; }
}

private bool readCarrier(const(char)[] sessionId, ref Carrier into) {
    into.pid = 0;
    into.folderLen = 0;
    __gshared char[512] pathBuf = 0;
    if (buildGroundPath(pathBuf, SESSION_FILE, sessionId, ".pid") == 0) return false;
    auto f = fopen(&pathBuf[0], "r");
    if (f is null) return false;
    __gshared char[4096 + 16] text = 0;
    auto n = fread(&text[0], 1, text.length, f);
    fclose(f);
    into.pid = parsePid(text[0 .. n]);
    size_t i = 0;
    while (i < n && text[i] != '\n') i++;
    i++;
    while (i < n && text[i] != '\n' && into.folderLen < into.folderBuf.length)
        into.folderBuf[into.folderLen++] = text[i++];
    return into.pid > 0;
}

// 「[Opus 5.6] The pid that carries a session, 0 when none does.」
int skyOf(const(char)[] sessionId) {
    __gshared Carrier c;
    return readCarrier(sessionId, c) ? c.pid : 0;
}

// 「[Opus 5.6] 0 when this process now carries the session. Otherwise the pid of the live sky that」
// 「[Opus 5.6] already does, in this same folder. A Stop's replaces it on the way: the kill and the」
// 「[Opus 5.6] record of it are written here. One left in another folder is not killed: it may be」
// 「[Opus 5.6] between a receipt and the handing over, so it leaves by itself (newerCarries).」
int claimSky(const(char)[] sessionId, const(char)[] cwd, int myPid, bool stopEvent) {
    __gshared Carrier held;
    if (readCarrier(sessionId, held) && held.pid != myPid) {
        import lifecycle : pidEnded, whoOfPid, processKilled;
        import core.stdc.time : time;
        bool alive = pidAlive(held.pid);
        bool ended = false;
        bool mine = false;
        bool stranger = false;
        auto db = openDb();
        if (db !is null) {
            ended = pidEnded(db, held.pid);
            char[128] whoBuf;
            auto who = whoOfPid(db, held.pid, whoBuf);
            mine = who == sessionId;
            stranger = who.length > 0 && !mine;
        }
        auto stands = skyHeld(alive, ended) && !stranger;
        if (stands && givesWay(stopEvent, held.folder() == cwd)) {
            if (db !is null) sqlite3_close(db);
            return held.pid;
        }
        auto replaces = stands && mine && stopEvent;
        if (replaces) kill(held.pid, 15); // SIGTERM
        if (db !is null) {
            __gshared ZBuf why;
            why.reset();
            if (replaces) why.put("replaced at a stop by pid ");
            else if (diedUnsaid(alive, ended)) why.put("gone without a word, found so by pid ");
            if (why.slice().length > 0) {
                why.putUint(cast(ulong) myPid);
                processKilled(db, held.pid, why.slice(), cast(long) time(null));
            }
            sqlite3_close(db);
        }
    }

    __gshared char[512] pathBuf = 0;
    // 「[Opus 5.6] The store's folder is made where the store is opened, and in a new home nothing」
    // 「[Opus 5.6] had opened it yet: the first sky's claim was lost, and nothing said so.」
    import db : storeDir;
    cast(void) storeDir();
    if (buildGroundPath(pathBuf, SESSION_FILE, sessionId, ".pid") == 0) return 0;
    auto wf = fopen(&pathBuf[0], "w");
    if (wf is null) {
        toSentry("sky.session", "the session's file could not be written, so the next sky will not know of this one",
                 1, sessionId, "");
        return 0;
    }
    fprintf(wf, "%d\n%.*s\n", myPid, cast(int) cwd.length, cwd.ptr);
    fclose(wf);
    return 0;
}

// "newest wins"
// 「[Opus 5.6] Whether another live sky took the session since.」
private bool newerCarries(const(char)[] sessionId, int myPid) {
    auto pid = skyOf(sessionId);
    return pid != 0 && pid != myPid && pidAlive(pid);
}

// "SessionStart:startup hook failed"
// "have the replaced courier exit 0 on SIGTERM instead of dying from it?"
// 「[Opus 5.5] A Stop's courier replaces its session's with SIGTERM. Died of it, the」
// 「[Opus 5.5] replaced one was taken by Claude Code as exitCode 144, a hook failed.」
private extern (C) void replacedExit(int) nothrow @nogc {
    import core.sys.posix.unistd : _exit;
    _exit(0);
}

void armReplaced() {
    import core.sys.posix.signal : sigaction, sigaction_t, sigemptyset, SIGTERM;
    sigaction_t act;
    act.sa_handler = &replacedExit;
    sigemptyset(&act.sa_mask);
    sigaction(SIGTERM, &act, null);
}

// 「[Opus 5.6] Only its own place: one that leaves after a newer took the session leaves that be.」
void releaseSky(const(char)[] sessionId, int myPid) {
    if (skyOf(sessionId) != myPid) return;
    __gshared char[512] pathBuf = 0;
    if (buildGroundPath(pathBuf, SESSION_FILE, sessionId, ".pid") == 0) return;
    remove(&pathBuf[0]);
}

// --- Called by Stop handler (has session ID) ---

// Write a claim file so the new watcher knows its session ID.
void writeWatchClaim(const(char)[] sessionId) {
    __gshared char[512] pathBuf = 0;
    auto pLen = buildGroundPath(pathBuf, CLAIM_FILE, sessionId, ".id");
    if (pLen == 0) return;

    auto f = fopen(&pathBuf[0], "w");
    if (f !is null) {
        fwrite(sessionId.ptr, 1, sessionId.length, f);
        fprintf(f, "\n");
        fclose(f);
    }
}

// --- Called by watcher (no session ID yet) ---

// Claim a session by reading a sky-claim-*.id file.
// Returns the session ID, or null if no claim found.
const(char)[] claimSession(const(char)[] cwd) {
    import matcher : indexOf;

    auto home = getHome();
    if (home is null) return null;

    // List claim files via ls (readdir on macOS links to 32-bit inode version from D)
    __gshared char[512] cmd = 0;
    size_t cp = 0;
    foreach (c; "ls ") { if (cp < 510) cmd[cp++] = c; }
    foreach (c; home) { if (cp < 510) cmd[cp++] = c; }
    foreach (c; "/.local/share/ground/") { if (cp < 510) cmd[cp++] = c; }
    foreach (c; CLAIM_FILE) { if (cp < 510) cmd[cp++] = c; }
    foreach (c; "*.id 2>/dev/null") { if (cp < 510) cmd[cp++] = c; }
    cmd[cp] = 0;

    auto pipe = popen(&cmd[0], "r");
    if (pipe is null) return null;

    __gshared char[512] lineBuf = 0;
    __gshared char[512] claimedPath = 0;
    __gshared char[128] sessionBuf = 0;

    while (true) {
        // Read one line (one file path per line)
        size_t lineLen = 0;
        while (lineLen < 511) {
            char[1] ch;
            if (fread(&ch[0], 1, 1, pipe) != 1) break;
            if (ch[0] == '\n') break;
            lineBuf[lineLen++] = ch[0];
        }
        if (lineLen == 0) break;
        lineBuf[lineLen] = 0;
        auto line = lineBuf[0 .. lineLen];

        // Try to claim by renaming to .claimed
        size_t rp = 0;
        foreach (c; line[0 .. lineLen - 3]) { if (rp < 510) claimedPath[rp++] = c; } // strip .id
        foreach (c; ".claimed") { if (rp < 510) claimedPath[rp++] = c; }
        claimedPath[rp] = 0;

        if (rename(&lineBuf[0], &claimedPath[0]) != 0)
            continue; // another watcher claimed it first

        // Read session ID from the claimed file
        auto f = fopen(&claimedPath[0], "r");
        if (f is null) continue;
        auto n = fread(&sessionBuf[0], 1, 127, f);
        fclose(f);
        remove(&claimedPath[0]); // clean up

        while (n > 0 && (sessionBuf[n-1] == '\n' || sessionBuf[n-1] == '\r')) n--;
        if (n == 0) continue;

        pclose(pipe);
        return sessionBuf[0 .. n];
    }

    pclose(pipe);
    return null;
}

// Pipeline health is NOT asked here. A watcher's pid says nothing useful
// about whether messages are being delivered: watch exits 2 by design after
// every batch, and a watcher can hold another session's claim. The honest
// signal is undelivered work — see immediate.countStaleExecForSession.

int handleSky(int argc, const(char)** argv) {
    if (argc < 2) {
        fputs("usage: ground_sky <cwd>\n", stderr);
        return 1;
    }

    armReplaced();

    import hookrun : argLen;
    import core.stdc.time : time;
    import lifecycle : processStarted, processEnded;
    auto cwd = argv[1][0 .. argLen(argv[1])];
    skyCwd = cwd;
    auto tree = treeKey(cwd);
    int myPid = getpid();
    int myPpid = getppid();

    // The model's mark. The operator is not reached from here — exit 0 renders
    // systemMessage but sends stdout to the debug log, so a second watcher for
    // the screen was built, measured, and deleted. MessageDisplay carries it.
    enum mark = "delivered:";

    // Two watchers cannot share the claim mechanism: the glob is not
    // session-scoped and the rename is a mutex, so the second one steals the
    // first one's session. Stdin carries session_id if it is piped at all,
    // and the event, which says whether this watcher is a replacement.
    const(char)[] sessionId = null;
    bool stopEvent = false;
    {
        import hookrun : readStdin;
        import parse : extractJsonString;
        auto input = readStdin();
        if (input !is null) {
            __gshared char[128] sidBuf = 0;
            sessionId = extractJsonString(input, `"session_id"`, &sidBuf[0], sidBuf.length);
            __gshared char[32] evBuf = 0;
            auto ev = extractJsonString(input, `"hook_event_name"`, &evBuf[0], evBuf.length);
            stopEvent = ev == "Stop";
        }
    }

    // 「[Opus 5.6] The death notes first: the one before this is then written down as what ended it, not as」
    // 「[Opus 5.6] gone without a word.」
    {
        import deathnote : deathNoteFor, readDeathNotes;
        deathNoteFor(sessionId, cwd);
        cast(void) readDeathNotes(&pidAlive);
    }

    if (sessionId is null) sessionId = claimSession(cwd);
    if (sessionId is null) {
        // asyncRewake surfaces stderr on exit 2 only, so this line reached
        // nobody for as long as it has existed.
        toSentry("sky.claim", "no claim file to take, so this watcher has no session",
                 1, "", "");
        auto rdb = openDb();
        if (rdb !is null) {
            auto now = cast(long) time(null);
            auto id = processStarted(rdb, KIND, myPid, myPpid, "", tree, now);
            enum why = "no claim file to take, so this watcher has no session";
            processEnded(rdb, id, why, 0, now);
            lifecycleNote(rdb, "", "warn", why, tree, myPid, 0, 0, now);
            sqlite3_close(rdb);
        }
        return 1;
    }

    // "A SESSION THATS SENDING TO ANOTHER SESSION BY NAME IS TOLD ABOUT THE MESSAGE BEING RECEIVED OR NOT"
    // 「[Opus 5.6] Held by folder, a second session in one was handed nothing (Vision, 2026-11-19),」
    // 「[Opus 5.6] and a session that moved on left a sky behind in each. Held by session, every」
    // 「[Opus 5.6] session has one, and it does all of the work.」
    if (claimSky(sessionId, cwd, myPid, stopEvent) != 0) return 0;

    // The record this watcher keeps of itself, from here to its ending.
    long record = 0;
    auto startedAt = cast(long) time(null);
    {
        auto rdb = openDb();
        if (rdb !is null) {
            record = processStarted(rdb, KIND, myPid, myPpid, sessionId, tree, startedAt);
            {
                // Once when it starts, for the node; sentry hears only endings.
                import skylife : Life, attestLife;
                import stream : standing;
                auto st = standing(rdb);
                Life l;
                l.how = "started"; l.level = "info"; l.tree = tree; l.pid = myPid;
                l.pending = st.pending; l.refused = st.refused;
                attestLife(rdb, cwd, sessionId, l);
            }
            import hooktiming;
            import outbox;
            import stream;
            auto freed = hooktiming.releaseDeadClaims(rdb, &pidAlive);
            auto freedItems = outbox.releaseDeadClaims(rdb, &pidAlive);
            auto freedRows = stream.releaseDeadClaims(rdb, &pidAlive);
            if (freed > 0 || freedItems > 0 || freedRows > 0) {
                __gshared ZBuf why;
                why.reset();
                why.put("freed rows claimed by dead watchers: timing ");
                why.putUint(cast(ulong) freed);
                why.put(", outbox ");
                why.putUint(cast(ulong) freedItems);
                why.put(", stream ");
                why.putUint(cast(ulong) freedRows);
                lifecycleNote(rdb, sessionId, "warn", why.slice(), tree, myPid, 0, 0, startedAt);
            }
            sqlite3_close(rdb);
        }
    }
    long polls = 0;

    // "Yes, custoner uses ground, but they dont think about it because it just lands via comet"

    // This tree's repository, read once, and when the node's comet of it was last refused.
    __gshared char[256] originBuf = 0;
    size_t originLen = 0;
    {
        import git : originOf;
        foreach (c; originOf(cwd)) if (originLen < originBuf.length) originBuf[originLen++] = c;
    }

    // "A comet held for the harness is checked there."
    // The sand landed for this tree, held as the hooks hold it: where it reports and its node are its.
    {
        import sand.load : holdLanded, SandHeld;
        auto held = holdLanded(getHome(), originBuf[0 .. originLen]);
        if (held.what == SandHeld.refused)
            toSentry("sky.sand", cast(string) held.why(), -1, sessionId, "");
    }

    // Where this session reports, asked once: the place does not move.
    import controls : dsnHere;
    auto dsn = dsnHere(cwd);
    long shipBackoffUntil = 0;
    long errorsBackoffUntil = 0;

    // "tomorrow i want to send the exact same data to both our local sqlite and also qntx at the same time"
    // "so give it a config per ground per node"
    // The node, read once. No node named is no stream. A node is spoken to
    // signed with ground's key, and at an agent's door the node opened for it
    // the signature is not asked for (QNTX server/agent_door.go).
    //
    // "A signature proves the key, and nothing reusable leaves the node."
    import nodeconfig : nodeHere;
    __gshared typeof(nodeHere()) node;
    node = nodeHere();
    if (node.why().length > 0) toSentry("sky.node", cast(string) node.why(), -1, sessionId, "");
    // "and q gies the sand"
    // The sand is pulled from the node signed in to.
    long streamed = 0;
    long cometBackoffUntil = 0;
    import stream : Turn;
    Turn turn;

    // "if Fable usage is 85%+ its effort needs to be set to lowest automatically"
    long effortLookedAt = 0;

    // "i dont want to come back, and find out i missed something"
    long sweptAt = 0;

    // "detected and PR'ed"
    long proposeBackoffUntil = 0;
    // "q signs, data direct"
    long directAt = 0;

    // The binary this sky runs, as it was when it started.
    import ritual.command : ownBinary;
    __gshared char[4096] selfBuf = 0;
    size_t selfLen = 0;
    {
        auto self = ownBinary();
        selfLen = self.length < selfBuf.length ? self.length : selfBuf.length;
        selfBuf[0 .. selfLen] = self[0 .. selfLen];
    }
    auto selfInode = inodeOf(selfBuf[0 .. selfLen]);
    // Rows an older sky refused for its smaller buffer, sent again.
    {
        auto qdb = openDb();
        if (qdb !is null) {
            import stream : requeueOutgrown;
            cast(void) requeueOutgrown(qdb);
            sqlite3_close(qdb);
        }
    }

    import immediate : MESSAGE_CAP;
    __gshared char[4 * MESSAGE_CAP] batchBuf = "";
    size_t batchLen = 0;

    int nextSleep = PASS_SEC;
    immutable once = runsOnce(myPpid);
    long storeSaidAt = 0;
    long memoryCarriedAt = 0;

    while (true) {
        // "I OPEN MY OBSIDIAN, I SEE LIVE STATE OF AGENT MEMORY"
        // 「[Fable 5.2] The session's memory is brought in step with its Memory Store at the」
        // 「[Fable 5.2] node (memory.d), apart from this pass: the node is asked over the」
        // 「[Fable 5.2] network, and what waits for the session does not wait on it.」
        {
            auto now = cast(long) time(null);
            if (sessionId.length > 0 && now - memoryCarriedAt >= MEMORY_SEC) {
                memoryCarriedAt = now;
                import core.sys.posix.unistd : _exit;
                import core.sys.posix.signal : signal, SIGCHLD, SIG_IGN;
                import forkguard : forkClean;
                signal(SIGCHLD, SIG_IGN);
                auto apart = forkClean("sky.memory", sessionId);
                if (apart == 0) {
                    import memory : carry;
                    auto done = carry(sessionId);
                    // 「[Fable 5.2] A session with no name, or a node that keeps no memory,」
                    // 「[Fable 5.2] carries nothing and is no failure of the carrying.」
                    // "Error is the wrong category here"
                    // 「[Opus 5.5] Nor is a node that did not serve the memory: its outage is its own (failedCarrying).」
                    import memory : failedCarrying;
                    if (failedCarrying(done))
                        toSentry("sky.memory", "a memory was not brought in step with the node", 1, sessionId, done.why.slice());
                    _exit(0);
                }
            }
        }
        // A wrapper the kernel has no process for left its run unsaid. Said
        // first, so this pass hands the session the row it becomes.
        {
            import errors : scanVanishedWrappers;
            cast(void) scanVanishedWrappers(cast(string) sessionId, &pidAlive);
            import deathnote : deathNoteFor, readDeathNotes;
            deathNoteFor(sessionId, cwd);
            cast(void) readDeathNotes(&pidAlive);
        }
        auto db = openDb();
        // "errors should go to sentry as errors"
        // A store that will not open used to be a two-second sleep, said
        // nowhere, for as long as it lasted: 2026-09-19 22:38 to 23:0x, the
        // process table's tree damaged, nothing delivered, shipped or
        // streamed. Said once a minute, and the saying reaches sentry
        // without the store.
        if (db is null) {
            auto now = cast(long) time(null);
            if (now - storeSaidAt >= SHIP_BACKOFF_SEC) {
                storeSaidAt = now;
                storeShut(sessionId);
            }
        }
        if (db !is null) {
            // Reset to default each loop; a parked dispatch may set it.
            nextSleep = PASS_SEC;
            polls++;

            // The watcher does not walk. `ground drive` was built for exactly
            // the case this block was added for — an agent inside the agentic
            // loop for an hour — and two of them ran every rite twice.

            bool stuck = false;

            while (true) {
                auto imm = readImmediateMessage(db, cwd, sessionId, mark);
                if (imm.message is null) break;

                // A ci-status or dispatch row is the fact of a push or a run,
                // written for the stream; the node answers it as news ug
                // writes. Receipted here so the pass moves on, and not spoken.
                import immediate : spoken;
                if (!spoken(imm.name)) {
                    if (!receipt(db, imm.msgId, imm.projectContext, sessionId, mark)) {
                        stuck = true;
                        break;
                    }
                    continue;
                }

                // A message the batch cannot hold whole is not receipted: it
                // is delivered whole on the next pass, after this batch.
                if (!batchFits(batchLen, batchBuf.length, imm.message.length)) break;

                // The receipt comes before the batch on purpose: a message
                // written to stderr without one is delivered again on the next
                // pass, and the operator reads it twice.
                if (!receipt(db, imm.msgId, imm.projectContext, sessionId, mark)) {
                    stuck = true;
                    break;
                }

                // Append to batch: "ground: <message>\n"
                if (batchLen > 0) batchBuf[batchLen++] = '\n';
                foreach (c; "ground: ") batchBuf[batchLen++] = c;
                foreach (c; imm.message) batchBuf[batchLen++] = c;
            }

            // The effort pins, once a minute: both weekly windows from the
            // usage table, each against the models it governs, and one
            // modelSettings key per model in the user settings. What it did is
            // delivered with the batch, so the session hears it.
            import effort : effortPass, offsetAt, resetsToday, EFFORT_EVERY;
            if (!stuck && cast(long) time(null) - effortLookedAt >= EFFORT_EVERY) {
                import usagecmd : currentReading;
                auto look = cast(long) time(null);
                effortLookedAt = look;
                auto fable = currentReading(db, "fable_week");
                auto offset = offsetAt(look);
                bool asks(R)(R r) { return r.found && r.resetsAt > look && !resetsToday(r.resetsAt, look, offset); }
                auto fableTenths = asks(fable) ? fable.tenths : -1;
                // The account's week governs every model that is not Fable.
                // Reading one window for all of them is what put an Opus
                // session on low because a Fable session had spent the week.
                auto week = currentReading(db, "seven_day");
                auto weekTenths = asks(week) ? week.tenths : -1;
                auto did = effortPass(db, weekTenths, fableTenths, look);
                if (did.len > 0 && batchFits(batchLen, batchBuf.length, did.len)) {
                    if (batchLen > 0) batchBuf[batchLen++] = '\n';
                    foreach (c; "ground: ") batchBuf[batchLen++] = c;
                    foreach (c; did.text()) batchBuf[batchLen++] = c;
                    lifecycleNote(db, sessionId, "warn", did.text(), tree, myPid, 0, polls, look);
                }
            }

            // "nothing can wait, and everything is urgent, at the same level
            // of predictable urgency"
            if (batchLen > 0) {
                // Counted, not parsed: every message went in as one line.
                long delivered = 1;
                foreach (c; batchBuf[0 .. batchLen]) if (c == '\n') delivered++;
                ending(db, record, sessionId, tree, myPid, "delivered and exited 2",
                       delivered, polls, startedAt, "info", streamed);
                sqlite3_close(db);
                sayReceived(sessionId);
                releaseSky(sessionId, myPid);
                fwrite(&batchBuf[0], 1, batchLen, stderr);
                fputs("\n", stderr);
                return 2;
            }

            // A receipt that cannot be written is not something to retry every
            // two seconds. This watcher stops; the next hook spawns another,
            // and if the db is still broken that one says so once as well.
            if (stuck) {
                ending(db, record, sessionId, tree, myPid, "stuck: a receipt would not land",
                       0, polls, startedAt, "warn", streamed);
                sqlite3_close(db);
                sayReceived(sessionId);
                releaseSky(sessionId, myPid);
                return 1;
            }

            // Nothing to hand over this pass, so the pass is spent shipping:
            // what the hooks left in the outbox, and the timing rows.
            auto now = cast(long) time(null);

            // The orgs' Actions minutes, asked when the last asking is old.
            // Asked from here and from no hook: the asking is a round trip.
            // Claimed now; asked below, once this pass has shut the store.
            import minutes : dueOrgs, askDue, Due;
            Due due;
            {
                import controls : allOrgs;
                due = dueOrgs(db, allOrgs, now);
            }
            if (dsn.length > 0 && now >= shipBackoffUntil) {
                if (!shipPass(db, sessionId, dsn, myPid, now)) shipBackoffUntil = now + SHIP_BACKOFF_SEC;
            }
            if ((node.sandUrl.length > 0 || dsn.length > 0) && now >= errorsBackoffUntil) {
                if (!errorsPass(db, sessionId, node.sandUrl, dsn, myPid, now)) errorsBackoffUntil = now + SHIP_BACKOFF_SEC;
            }
            // The hook rows, to the node, as one list at the pace. A pass the
            // node did not take waits, longer each time, up to 5m.
            // Held while stream.hold stands beside the store (stream.d).
            import stream : streamHeld;
            if (node.url.length > 0 && !streamHeld()) {
                import stream : streamTurn, saidToSentry;
                Pass pass;
                if (streamTurn(db, node.url, myPid, now, turn, streamed, pass) && !pass.ok && saidToSentry(pass))
                    streamFailed(sessionId, pass, turn.pace.wait);
            }
            // "claude sessions should no longer be allowed to edit their own governance"
            // A refused write to governance, kept by the hook, opened as a pull
            // request here: the hook waits on no network (proposed.d).
            if (now >= proposeBackoffUntil) {
                import proposed : pendingInto, Pending, openPr, recordPr;
                import git : githubToken;
                __gshared Pending pending;
                if (pendingInto(db, pending)) {
                    auto opened = openPr("https://api.github.com", githubToken(), pending.repo(),
                                         pending.path(), pending.text(), pending.session());
                    if (opened.ok) recordPr(db, pending.id(), opened.url());
                    else {
                        proposeBackoffUntil = now + SHIP_BACKOFF_SEC;
                        toSentry("sky.propose", "a session's proposal was not opened as a pull request",
                                 -1, pending.session(), opened.why());
                    }
                }
            }
            // Every transcript's lines, once a minute: a line written after its
            // session's last hook fired no hook, and is kept here (transcript.d).
            {
                import transcript : keepAll, transcriptRoots, SWEEP_EVERY;
                if (now - sweptAt >= SWEEP_EVERY) {
                    sweptAt = now;
                    auto roots = transcriptRoots();
                    if (roots.length > 0) cast(void) keepAll(db, roots);
                }
            }
            {
                import db : heldLongestUs, heldLongestSql, heldReset;
                import outbox : leave;
                auto heldUs = heldLongestUs();
                auto held = holdItem(heldUs, heldLongestSql(), sessionId, now);
                heldReset();
                if (heldUs >= HOLD_SAY_US) cast(void) leave(db, sessionId, "warn", held, now);
            }
            // 「[Opus 5.5] No close checkpoints any more (db.d), so the pass does, off every hook's path.」
            {
                import db : walSettle, SQLITE_OK, SQLITE_BUSY;
                auto settled = walSettle(db);
                if (settled.rc != SQLITE_OK && settled.rc != SQLITE_BUSY) {
                    __gshared ZBuf why;
                    why.reset();
                    why.put("the pass's checkpoint failed, sqlite said ");
                    why.putUint(cast(ulong) settled.rc);
                    toSentry("sky.settle", cast(string) why.slice(), settled.rc, sessionId, "");
                }
            }
            sqlite3_close(db);
            sayReceived(sessionId);
            askDue(due, sessionId, now);

            // The kept lines, to the node itself, with the store shut: the
            // primary signs and carries none of it (direct.d).
            {
                import direct : directPass, DIRECT_EVERY;
                if (now - directAt >= DIRECT_EVERY) {
                    directAt = now;
                    directPass(node.url, sessionId);
                }
            }

            // A comet is pulled: the node's comet of this repository, when it moved. A node that
            // answers its own machine without a token is asked without one (bearerLine).
            if (node.sandUrl.length > 0 && originLen > 0 && now >= cometBackoffUntil) {
                import comet : land, Landed;
                auto landing = land(node.sandUrl, getHome(), originBuf[0 .. originLen]);
                if (landing.what == Landed.failed || landing.what == Landed.unserved)
                    cometBackoffUntil = now + SHIP_BACKOFF_SEC;
                // "Error is the wrong category here"
                // 「[Opus 5.5] Only a landing that failed is ground's to say; a node that did not serve is the node's.」
                if (landing.what == Landed.failed)
                    toSentry("sky.comet", cast(string) landing.why(), -1, sessionId, "");
                // 「[Opus 5.5] A comet the node does not keep is asked for again when the node says it could be.」
                if (landing.wait > 0 && now + landing.wait > cometBackoffUntil)
                    cometBackoffUntil = now + landing.wait;
                if (landing.what == Landed.landed) {
                    auto ldb = openDb();
                    if (ldb !is null) {
                        lifecycleNote(ldb, sessionId, "info", landing.why(), tree, myPid, 0, polls, now);
                        sqlite3_close(ldb);
                    }
                }
            }
        }

        // Installed over: the next hook starts a sky on the new binary.
        // 「[Opus 5.6] Without its session, or with a newer sky carrying it, the loop」
        // 「[Opus 5.6] would run until the machine reboots.」
        auto leaving = whyLeave(replacedSince(selfBuf[0 .. selfLen], selfInode), orphaned(getppid()),
                                newerCarries(sessionId, myPid), once);
        if (leaving.length > 0) {
            auto rdb = openDb();
            if (rdb !is null) {
                ending(rdb, record, sessionId, tree, myPid, leaving,
                       0, polls, startedAt, "info", streamed);
                sqlite3_close(rdb);
            }
            releaseSky(sessionId, myPid);
            return 0;
        }

        sleep(nextSleep);
    }
}

// The inode at `path`, 0 when nothing there can be read.
ulong inodeOf(const(char)[] path) {
    import core.sys.posix.sys.stat : stat_t, stat;
    char[4096] z = 0;
    if (path.length == 0 || path.length + 1 >= z.length) return 0;
    { import core.stdc.string : memcpy; memcpy(z.ptr, path.ptr, path.length); }
    stat_t st;
    if (stat(z.ptr, &st) != 0) return 0;
    return cast(ulong) st.st_ino;
}

// "every line of every session goes from ground, through the sky, to k"
// Install moves the new binary over the old, so the path names another file.
// A sky still running the old one ran the old code for a day.
bool replacedSince(const(char)[] path, ulong started) {
    auto now = inodeOf(path);
    return started != 0 && now != 0 && now != started;
}

// "isnt there a way for sky to know it's stale ? in terms of release."
// 「[Opus 5.6] Why a sky with nothing to hand over leaves: it was installed over, its session is」
// 「[Opus 5.6] gone, or a newer one carries it. Empty is a sky that stays.」
const(char)[] whyLeave(bool replaced, bool orphan, bool newer, bool once = false) {
    if (replaced) return "replaced: a newer ground was installed";
    if (orphan) return "orphaned: the session is gone";
    if (newer) return "left behind: a newer sky carries the session";
    if (once) return "one shot: its run ends when the courier does";
    return "";
}

// 「[Opus 5.6] A claude -p has its answer and then waits for the hooks it started, and a」
// 「[Opus 5.6] courier waits for its session to end: neither ended. Its courier makes its one」
// 「[Opus 5.6] pass and leaves. A run whose input is stream-json is spoken to for as long as」
// 「[Opus 5.6] its input is open, so its courier stays.」
bool oneShot(const(char)[][] args) {
    bool prints = false;
    foreach (i, a; args) {
        if (a == "-p" || a == "--print") prints = true;
        if (a == "--input-format=stream-json") return false;
        if (a == "--input-format" && i + 1 < args.length && args[i + 1] == "stream-json") return false;
    }
    return prints;
}

private bool runsOnce(int pid) {
    import lockholder : argsOf;
    // 「[Opus 5.6] A prompt can stand among the arguments, and the environment behind them.」
    // 「[Opus 5.6] No larger: macOS answers a buffer of 2 MiB with EINVAL, and one of 1 MiB」
    // 「[Opus 5.6] with the arguments.」
    __gshared char[1 << 20] area = 0;
    __gshared const(char)[][256] args;
    return oneShot(argsOf(pid, area[], args[]));
}

unittest {
    const(char)[][3] print = ["claude", "-p", "Answer with the one word: here"];
    const(char)[][3] behind = ["claude", "say it", "--print"];
    const(char)[][2] prompted = ["claude", "what does claude -p do"];
    const(char)[][4] spokenTo = ["claude", "-p", "--input-format", "stream-json"];
    const(char)[][3] spokenToToo = ["claude", "-p", "--input-format=stream-json"];
    const(char)[][4] fromText = ["claude", "-p", "--input-format", "text"];
    assert(oneShot(print[]));
    assert(oneShot(behind[]));
    assert(oneShot(fromText[]));
    assert(!oneShot(prompted[]), "a prompt that speaks of -p is no -p");
    assert(!oneShot(spokenTo[]), "a run that is still spoken to keeps its courier");
    assert(!oneShot(spokenToToo[]));
    assert(!oneShot(print[0 .. 0]), "a process the kernel says nothing of keeps its courier");
    assert(whyLeave(false, false, false, true) == "one shot: its run ends when the courier does");
}

// 「[Opus 5.6] The kernel is asked of a process that was started so.」
unittest {
    import core.sys.posix.unistd : fork, execv, _exit, usleep;
    import core.sys.posix.signal : kill, SIGKILL;
    import core.sys.posix.sys.wait : waitpid;
    auto child = fork();
    if (child == 0) {
        const(char)*[6] argv = ["sh".ptr, "-c".ptr, "sleep 20; :".ptr, "claude".ptr, "-p".ptr, null];
        execv("/bin/sh".ptr, argv.ptr);
        _exit(127);
    }
    bool said = false;
    foreach (i; 0 .. 200) {
        said = runsOnce(child);
        if (said) break;
        usleep(10_000);
    }
    kill(child, SIGKILL);
    int status;
    waitpid(child, &status, 0);
    assert(said, "the arguments of a running process say it runs once");
    assert(!runsOnce(child), "a process that is gone says nothing");
}

unittest {
    assert(whyLeave(false, false, false) == "", "the same binary and a live session: the courier stays");
    assert(whyLeave(true, false, false) == "replaced: a newer ground was installed");
    assert(whyLeave(false, true, false) == "orphaned: the session is gone");
    assert(whyLeave(false, false, true) == "left behind: a newer sky carries the session");
    assert(whyLeave(true, true, true) == "replaced: a newer ground was installed", "installed over is said first");
}

// "the 2s can move to 5s and just collect everything in that 5s and send it always, like it still does but batch them"
enum PASS_SEC = 5;
// 「[Fable 5.2] How often the session's memory is brought in step with the node.」
enum MEMORY_SEC = 30;

// How long a pass that could not post waits before trying again. A refusal
// every five seconds would be the same refusal, said twelve times a minute.
enum SHIP_BACKOFF_SEC = 60;

// The ending, in the record and in the outbox. The outbox item is the next
// watcher's to ship; this one is leaving.
private void ending(sqlite3* db, long record, const(char)[] sessionId, const(char)[] tree,
                    int pid, const(char)[] how, long delivered, long polls,
                    long startedAt, const(char)[] level, long streamed = 0) {
    import core.stdc.time : time;
    import lifecycle : processEnded;
    auto now = cast(long) time(null);
    processEnded(db, record, how, delivered, now);
    lifecycleNote(db, sessionId, level, how, tree, pid, delivered, polls, now, now - startedAt, streamed);
}

// One outbox item about a watcher: what became of it, for whom, how much it
// handed over, and how many rows it carried to the node. The tree is a
// directory's name, never a path.
private void lifecycleNote(sqlite3* db, const(char)[] sessionId, const(char)[] level,
                           const(char)[] how, const(char)[] tree, int pid,
                           long delivered, long polls, long now, long seconds = 0,
                           long streamed = 0) {
    import sentry : openItem;
    import outbox : leave;

    __gshared ZBuf body_;
    body_.reset();
    body_.put("watcher ");
    body_.put(how);

    auto it = openItem(now, sessionId.length > 0 ? sessionId : tree, level, body_.slice());
    it.str("kind", KIND);
    it.str("session", sessionId);
    it.str("tree", tree);
    it.num("pid", pid);
    it.num("delivered", delivered);
    it.num("polls", polls);
    it.num("seconds", seconds);
    it.num("streamed", streamed);
    // What the stream still owes the node as this one leaves, and what the
    // node refused for good.
    import stream : standing;
    auto s = standing(db);
    it.num("stream_pending", s.pending);
    it.num("stream_refused", s.refused);
    it.close();
    cast(void) leave(db, sessionId, level, it, now);

    // The same, for the node, so it can count the skies.
    import skylife : Life, attestLife;
    Life l;
    l.how = how; l.level = level; l.tree = tree; l.pid = pid;
    l.delivered = delivered; l.polls = polls; l.seconds = seconds; l.streamed = streamed;
    l.pending = s.pending; l.refused = s.refused;
    attestLife(db, skyCwd, sessionId, l);
}

// The tree this sky was started for, whole, so what it attests about itself
// carries that tree's branch and subject.
private __gshared const(char)[] skyCwd = "";

// 「[Opus 5.5] The dsn of the pass under way, for the post each event is given to.」
private __gshared const(char)[] skyDsn = "";
// 「[Opus 5.6] And the node's own address, where an error goes when one is named.」
private __gshared const(char)[] skyNode = "";
private __gshared const(char)[] skySession = "";

// "We don't want to send to Sentry directly if Q is down."
// 「[Opus 5.6] The errors that are pending, each to the node this ground names, or to sentry」
// 「[Opus 5.6] where it names none. False when one was not served: the node is away, which is」
// 「[Opus 5.6] the node's to say, so the rows wait and nothing is said of it here. One the」
// 「[Opus 5.6] node refused is left whole as a breadcrumb.」
private bool errorsPass(sqlite3* db, const(char)[] sessionId, const(char)[] node, const(char)[] dsn, int pid, long now) {
    import outbox : claimOutbox, shipErrors, Lot;
    if (claimOutbox!(Lot.errors)(db, sessionId, pid, now) == 0) return true;
    static int post(const(char)[] ev) {
        import sentry : postEvent;
        __gshared char[280_000] envelope = void;
        return postEvent(skyNode, skyDsn, ev, envelope[]).status;
    }
    static void refused(const(char)[] ev, int status) {
        import errors : sayAside;
        sayAside("sky.errors", "an error was refused where it was sent, and is kept here", status, skySession, "sky", ev);
    }
    skyNode = node;
    skySession = sessionId;
    skyDsn = dsn;
    return shipErrors!(post, refused)(db, pid, now);
}

// Whatever is pending for this session, posted. False when a post did not
// land, which is what the caller backs off on. Nothing pending is true.
private bool shipPass(sqlite3* db, const(char)[] sessionId, const(char)[] dsn, int pid, long now) {
    import http : Http;
    import sentry : Batch, envelopeInto, postText, LOG_TYPE, LOG_CONTENT, METRIC_TYPE, METRIC_CONTENT;
    import outbox;
    import hooktiming;
    import db : versionString, SQLITE_ROW;

    __gshared Batch!() logs;
    __gshared char[280_000] envelope = void;
    logs = Batch!().init;
    if (outbox.claimOutbox(db, sessionId, pid, now) > 0) {
        outbox.claimedInto(db, pid, logs);
        if (logs.count > 0) {
            auto n = envelopeInto(logs, dsn, LOG_CONTENT, LOG_TYPE, envelope[]);
            auto r = postText(dsn, envelope[0 .. n]);
            auto landed = r.status == 200;
            if (!landed) {
                outbox.claimResolved(db, pid, false, now);
                shipFailed(sessionId, "the outbox post", r.status, r.why());
                return false;
            }
        }
        outbox.claimResolved(db, pid, true, now);
    }

    __gshared Batch!() metrics;
    metrics = Batch!().init;
    auto claim = hooktiming.claimTiming(db, pid);
    if (claim.rc != SQLITE_DONE) {
        storeRefused(sessionId, "the timing claim", claim.rc);
        return false;
    }
    if (claim.rows > 0) {
        // 「[Opus 5.6] The spans first, each by itself, then the metrics in one. The claim is shipped」
        // 「[Opus 5.6] only when all of it landed. A claim none of which is sent has nothing to post.」
        __gshared Http unlanded;
        unlanded = Http.init;
        static bool postSpan(const(char)[] span) {
            auto r = postText(skyDsn, span);
            if (r.status != 200) unlanded = r;
            return r.status == 200;
        }
        skyDsn = dsn;
        auto spans = hooktiming.claimedSpans!postSpan(db, pid, versionString(), dsn);
        if (spans != SQLITE_DONE) {
            hooktiming.claimResolved(db, pid, false, now);
            if (spans != SQLITE_ROW) storeRefused(sessionId, "the timing read", spans);
            else shipFailed(sessionId, "a hook span's post", unlanded.status, unlanded.why());
            return false;
        }
        hooktiming.claimedInto(db, pid, versionString(), metrics);
        if (metrics.count > 0) {
            auto n = envelopeInto(metrics, dsn, METRIC_CONTENT, METRIC_TYPE, envelope[]);
            auto r = postText(dsn, envelope[0 .. n]);
            if (r.status != 200) {
                hooktiming.claimResolved(db, pid, false, now);
                shipFailed(sessionId, "the timing post", r.status, r.why());
                return false;
            }
        }
        hooktiming.claimResolved(db, pid, true, now);
    }
    return true;
}

// The store would not open, with sqlite's own number for why. Raised as an
// error: with no store to leave it in, deliverError posts it to sentry
// itself, from a child.
private void storeShut(const(char)[] sessionId) {
    import db : dbFailureCode;
    __gshared char[200] said = 0;
    size_t n;
    void put(const(char)[] s) { foreach (c; s) if (n < said.length) said[n++] = c; }
    put("the store would not open: sqlite code ");
    auto code = dbFailureCode();
    char[3] d = [cast(char)('0' + code / 100 % 10), cast(char)('0' + code / 10 % 10), cast(char)('0' + code % 10)];
    put(d[]);
    put("; nothing is delivered, shipped or streamed until it does");
    toSentry("sky.store", cast(string) said[0 .. n], -1, sessionId, "");
}

// The store answered a write with a code instead of running it. Said with the
// number: 11 is a malformed store, and on 2026-09-25 a malformed timing index
// was read as an empty queue for forty minutes. Said once per backoff, since
// the pass that hit it stops.
private void storeRefused(const(char)[] sessionId, const(char)[] what, int code) {
    __gshared char[200] said = 0;
    size_t n;
    void put(const(char)[] s) { foreach (c; s) if (n < said.length) said[n++] = c; }
    put("the store refused ");
    put(what);
    put(": sqlite code ");
    char[3] d = [cast(char)('0' + code / 100 % 10), cast(char)('0' + code / 10 % 10), cast(char)('0' + code % 10)];
    put(d[]);
    put(" — nothing is shipped until it is repaired");
    toSentry("sky.store", cast(string) said[0 .. n], code, sessionId, "");
}

// A pass the node did not take. Sentry is told and no session is: the retry
// 「[Opus 5.5] is the design, and a step inside it was never a failure of intention.」
// 「[Opus 5.5] Told only for a reply that is not an outage (stream.d saidToSentry): the node's own」
// 「[Opus 5.5] outage is the node's, however long it lasts.」
private void streamFailed(const(char)[] sessionId, const ref Pass pass, long wait) {
    __gshared char[600] said = 0;
    size_t n;
    void put(const(char)[] s) { foreach (c; s) if (n < said.length) said[n++] = c; }
    void num(long v) {
        char[20] d = 0;
        size_t dl;
        do { d[dl++] = cast(char)('0' + v % 10); v /= 10; } while (v > 0 && dl < d.length);
        foreach_reverse (i; 0 .. dl) put(d[i .. i + 1]);
    }
    auto status = pass.status;
    put("the stream to qntx stopped: ");
    if (status > 0) {
        put("HTTP ");
        char[3] d = [cast(char)('0' + status / 100 % 10), cast(char)('0' + status / 10 % 10),
                     cast(char)('0' + status % 10)];
        put(d[]);
    } else {
        put("no answer, libcurl code ");
        auto v = -status;
        char[3] d = [cast(char)('0' + v / 100 % 10), cast(char)('0' + v / 10 % 10), cast(char)('0' + v % 10)];
        put(d[]);
    }
    if (pass.whyLen > 0) {
        put(": ");
        put(pass.why());
    }
    put(" — the rows stay pending, and the next try is in ");
    num(wait);
    put("s");
    toSentry("sky.stream", cast(string) said[0 .. n], -1, sessionId, "");
}

// 「[Opus 5.5] A hook gives up on the lock at BUSY_LIMIT_US, and the store's timing rows」
// 「[Opus 5.5] held 1378 hook waits of a second or more, the holder named ground_sky most.」
enum HOLD_SAY_US = 1_000_000;

// 「[Opus 5.6] A write of this watcher's that held the store's lock, as a measurement: how」
// 「[Opus 5.6] long, and its own SQL, each a field. As an error its milliseconds were in the」
// 「[Opus 5.6] title, so every hold was an error of its own: 124 of the 500 rows q listed on」
// 「[Opus 5.6] 2027-01-01.」
auto holdItem(long us, const(char)[] sql, const(char)[] sessionId, long now) {
    import sentry : openItem;
    auto it = openItem(now, sessionId, "warn", "a write held the store's lock, every hook waiting behind it");
    it.str("kind", "hold");
    it.num("held_ms", us / 1000);
    it.str("sql", sql);
    it.close();
    return it;
}

unittest {
    import scan : contains;
    auto it = holdItem(4_210_000, "UPDATE outbox SET shipped_at = ?2", "sess-h", 1000);
    assert(contains(it.text(), `"body":"a write held the store's lock, every hook waiting behind it"`), it.text());
    assert(contains(it.text(), `"held_ms":{"value":4210,"type":"integer"}`), it.text());
    assert(contains(it.text(), `"sql":{"value":"UPDATE outbox SET shipped_at = ?2","type":"string"}`), it.text());
}

// A post that did not land, said once per backoff, with what sentry or
// libcurl said about it.
private void shipFailed(const(char)[] sessionId, const(char)[] what, int status, const(char)[] why) {
    __gshared char[400] said = 0;
    size_t n;
    void put(const(char)[] s) { foreach (c; s) if (n < said.length) said[n++] = c; }
    put(what);
    if (status > 0) {
        put(" was answered with HTTP ");
        char[3] d = [cast(char)('0' + status / 100 % 10), cast(char)('0' + status / 10 % 10),
                     cast(char)('0' + status % 10)];
        put(d[]);
    } else {
        put(" got no answer: ");
        put(why);
    }
    put(" — the rows stay pending, and the next try is in a minute");
    toSentry("sky.ship", cast(string) said[0 .. n], -1, sessionId, "");
}
