module sky_test;

// "the first part of the hear me out is renaming ground watch to ground sky"
// The command, the module, the process kind, the files and the error origins
// all say sky. The record it keeps names the kind, so the kind is asserted.
import sky : KIND, SESSION_FILE, CLAIM_FILE, BOOK_COMMAND;
static assert(KIND == "sky");
static assert(SESSION_FILE == "sky-session-");
static assert(CLAIM_FILE == "sky-claim-");
static assert(contains(BOOK_COMMAND, "ground_sky $PWD"));

// The pid file is read to decide what to SIGTERM. Everything it can contain
// that is not a live pid has to reach that decision as "signal nothing".

import sky : parsePid, orphaned;

static assert(parsePid("12345\n") == 12345);
static assert(parsePid("12345") == 12345);

// An empty or truncated file is a watcher that died between fopen and write.
static assert(parsePid("") == 0);
static assert(parsePid("\n") == 0);

// kill(0, SIGTERM) signals every process in the caller's group. A file
// holding a literal zero must not become that call.
static assert(parsePid("0\n") == 0);

// Anything else is a file somebody else wrote.
static assert(parsePid("abc") == 0);
static assert(parsePid("-1") == 0);

// A watcher outlives the session that spawned it only by accident: its
// parent is claude, so ppid 1 means nobody is left to be woken.
static assert(orphaned(1));
static assert(!orphaned(3787));

// "nothing can wait, and everything is urgent, at the same level of
// predictable urgency"
private enum skySource = import("source/sky.d");
static assert(!contains(skySource, "bool urgent"));
static assert(!contains(skySource, "urgent = true"));
static assert(!contains(skySource, "sleep(5)"));
// No watch. left in the origins: an error row names the process that raised it.
static assert(!contains(skySource, `"watch.`));

// Recorded 2026-09-18 10:56: Stop killed watcher 98896 and spawned its
// 「[Opus 5.6] replacement in the same instant. The replacement found 98896 in the pid」
// file, kill(pid, 0) still answered 0, and it refused itself. The session was
// 「[Opus 5.6] then unwatched. A pid the record says was killed does not hold the session.」
import sky : skyHeld;
static assert(skyHeld(true, false), "alive and not ended: held");
static assert(!skyHeld(false, false), "gone: free");
static assert(!skyHeld(true, true), "still answers kill(0) but the record says it ended: free");
static assert(!skyHeld(false, true));

// "one sky per session, newest wins"
// 「[Opus 5.6] A sky gives way only to its own session's, standing in the same folder. A Stop's」
// 「[Opus 5.6] never does (2026-09-18 11:50:32: a Stop killed watcher 35708, and the replacement」
// 「[Opus 5.6] refused itself in the same second).」
import sky : givesWay;
static assert(givesWay(false, true), "the session's sky already stands here");
static assert(!givesWay(false, false), "the session moved: the newest carries it");
static assert(!givesWay(true, true), "a Stop's sky replaces the one before it");
static assert(!givesWay(true, false));

// Recorded 2026-09-18 12:05: four watchers with ended_at 0 and no process,
// each silent after some 250 polls. A holder that no longer answers and whose
// row never ended is finished by the watcher that finds it so, in its words.
import sky : diedUnsaid;
static assert(diedUnsaid(false, false), "gone, and the record does not know");
static assert(!diedUnsaid(false, true), "gone, and the record already says how");
static assert(!diedUnsaid(true, false), "still there");
static assert(!diedUnsaid(true, true));

// "it ebing truncated copy is also not preffered"
// A message the batch cannot hold whole waits for the next pass. Cut to fit,
// the reason at its end was the part that went.
import sky : batchFits;
static assert(batchFits(0, 64, 55));
static assert(!batchFits(0, 64, 56));
static assert(batchFits(20, 64, 35));
static assert(!batchFits(20, 64, 36));

private bool contains(const(char)[] hay, const(char)[] needle) {
    if (needle.length > hay.length) return false;
    foreach (i; 0 .. hay.length - needle.length + 1) {
        bool hit = true;
        foreach (j; 0 .. needle.length)
            if (hay[i + j] != needle[j]) { hit = false; break; }
        if (hit) return true;
    }
    return false;
}

// "every line of every session goes from ground, through the sky, to k"
// A sky started before an install ran the old code for a day: it refused every
// transcript line over its old 272 KB row as too large (2026-11-21, 19 lines).
// A sky whose binary was installed over ends, and the next hook starts the new one.
unittest {
    import sky : inodeOf, replacedSince;
    import core.stdc.stdio : fopen, fclose, remove, rename;
    enum a = "/tmp/ground-sky-inode-a\0";
    enum b = "/tmp/ground-sky-inode-b\0";
    auto f = fopen(a.ptr, "wb"); fclose(f);
    auto started = inodeOf(a[0 .. $ - 1]);
    assert(started != 0);
    assert(!replacedSince(a[0 .. $ - 1], started), "the same binary runs on");
    auto g = fopen(b.ptr, "wb"); fclose(g);
    assert(rename(b.ptr, a.ptr) == 0, "install moves the new binary over the old");
    assert(replacedSince(a[0 .. $ - 1], started), "a sky sees it was installed over");
    remove(a.ptr);
    assert(!replacedSince(a[0 .. $ - 1], started), "a binary nobody can stat is not a reason to stop");
}

// "SessionStart:startup hook failed"
// "have the replaced courier exit 0 on SIGTERM instead of dying from it?"
// 「[Opus 5.5] Recorded 2026-12-11 10:09:02Z: a Stop's courier SIGTERMed 94728, its」
// 「[Opus 5.5] session's SessionStart courier, and Claude Code took that death as」
// 「[Opus 5.5] exitCode 144, at every Stop.」
unittest {
    import sky : armReplaced;
    import core.sys.posix.unistd : fork, pause;
    import core.sys.posix.sys.wait : waitpid, WIFEXITED, WEXITSTATUS;
    import core.sys.posix.signal : kill, SIGTERM;
    import core.sys.posix.time : nanosleep, timespec;
    auto child = fork();
    assert(child >= 0);
    if (child == 0) {
        armReplaced();
        while (true) pause();
    }
    timespec ts = timespec(0, 100_000_000);
    nanosleep(&ts, null);
    assert(kill(child, SIGTERM) == 0);
    int status;
    assert(waitpid(child, &status, 0) == child);
    assert(WIFEXITED(status), "a replaced courier exits; it does not die of the signal");
    assert(WEXITSTATUS(status) == 0, "and exits 0");
}

// "it just sounds like too many sky per claude"
// "one sky per session, newest wins"
// 「[Opus 5.6] Recorded on l 2026-12-26: 72 skies for 8 sessions, 23 of them one session's, one」
// 「[Opus 5.6] for each folder it had stood in.」
unittest {
    import sky : claimSky, releaseSky, skyOf, armReplaced;
    import db : openDb, sqlite3_close;
    import lifecycle : processStarted, pidEnded;
    import core.sys.posix.unistd : fork, pause;
    import core.sys.posix.sys.wait : waitpid, WNOHANG;
    import core.sys.posix.signal : kill, SIGKILL;
    import core.sys.posix.time : nanosleep, timespec;

    static int standing(const(char)[] who, const(char)[] tree) {
        auto child = fork();
        assert(child >= 0);
        if (child == 0) { armReplaced(); while (true) pause(); }
        auto db = openDb();
        assert(db !is null);
        assert(processStarted(db, "sky", child, 1, who, tree, 1000) > 0);
        sqlite3_close(db);
        return child;
    }
    static void shortly() { timespec ts = timespec(0, 100_000_000); nanosleep(&ts, null); }
    static bool stands(int pid) { int st; return waitpid(pid, &st, WNOHANG) == 0; }

    enum one = "sess-one-sky";
    enum two = "sess-two-sky";
    auto a = standing(one, "a");
    auto b = standing(one, "b");
    auto c = standing(two, "a");
    auto d = standing(one, "b");
    scope (exit) foreach (p; [a, b, c, d]) { int st; kill(p, SIGKILL); waitpid(p, &st, 0); }
    shortly();

    assert(claimSky(one, "/w/x/a", a, false) == 0, "the first carries the session");
    assert(claimSky(one, "/w/x/a", 999_999, false) == a, "one stands here already: the next gives way");
    assert(skyOf(one) == a, "and takes nothing with it");

    assert(claimSky(two, "/w/x/a", c, false) == 0, "another session in the same folder has a sky of its own");
    assert(skyOf(one) == a, "and the first keeps its own");

    assert(claimSky(one, "/w/x/b", b, false) == 0, "the session moved: the newest carries it");
    assert(skyOf(one) == b);
    shortly();
    assert(stands(a), "the one before is not killed in the middle of a hand-over: it leaves by itself");

    releaseSky(one, a);
    assert(skyOf(one) == b, "the one that leaves does not take the newest's place away");

    assert(claimSky(one, "/w/y/b", 999_999, false) == 0, "a folder is its whole path, not its last name");
    assert(claimSky(one, "/w/x/b", b, false) == 0);

    assert(claimSky(one, "/w/x/b", d, true) == 0, "a Stop's sky replaces its session's own");
    assert(skyOf(one) == d);
    shortly();
    assert(!stands(b), "and ends it");
    {
        auto db = openDb();
        assert(pidEnded(db, b), "which the record says");
        assert(!pidEnded(db, c), "another session's is left alone");
        sqlite3_close(db);
    }

    releaseSky(one, d);
    assert(skyOf(one) == 0, "its own place it gives up");
    releaseSky(two, c);
}

// "weird, we have deathnote, but nothing for when a sky crashes for whatever reason?"
// 「[Opus 5.6] What a pass handed over is kept whole until its receipts are said, and what does not fit is said not to.」
unittest {
    import sky : Handed;
    static Handed handed;
    const(char)[] msgId, project;
    size_t at = 0;
    assert(!handed.next(at, msgId, project), "nothing was handed over");
    assert(handed.add("immediate:news:l33c", "laye"));
    assert(handed.add("immediate:news:l77d", ""));
    assert(handed.next(at, msgId, project) && msgId == "immediate:news:l33c" && project == "laye");
    assert(handed.next(at, msgId, project) && msgId == "immediate:news:l77d" && project == "");
    assert(!handed.next(at, msgId, project));

    size_t kept = 2;
    while (handed.add("immediate:news:l0000000000000", "a project")) kept++;
    at = 0;
    size_t read = 0;
    while (handed.next(at, msgId, project)) {
        if (++read > 2) assert(msgId == "immediate:news:l0000000000000" && project == "a project");
    }
    assert(read == kept, "the one that did not fit left the others as they were");
}

// 「[Opus 5.6] The sky forks by the guard alone: it holds ground.db open for most of a pass.」
static assert(!contains(import("source/sky.d"), "apart = fork()"));
