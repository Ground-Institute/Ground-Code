module errored;

// "just show a short message that its errored and reported to sentry"
// "only the thing that is also shown to a user"
// "make it so the system cannot lie"
//
// 「[Opus 5.5] What a tool beside ground shows a person as an error, ag first, is the」
// 「[Opus 5.5] Error Sentry is told, whole. ag hands ground what it drew and, on the last」
// 「[Opus 5.5] line, its Error as sacred-error writes one. ground receives it, as a layer」
// 「[Opus 5.5] receives what it asked (sacred_error.d), passes it on with its one line, and」
// 「[Opus 5.5] leaves it in its outbox, which the courier posts. An answer that is no Error」
// 「[Opus 5.5] is ground's own finding, the answer whole as its raw.」

import sacred_error : Origin, SacredError;
import sentry : EventOf;

enum BOOK_COMMAND = q"EOS
# an Error a person was shown, told to Sentry whole: what was drawn, then the
# Error as sacred-error writes it, as the last line. ag hands it so; prints
# "left for Sentry" once it is left, and why not otherwise:
ground errored ag "a press errored: /api/collected/release answered 502
{\"id\":\"ag-2026-11-28T10:42:32Z-1\",\"severity\":\"error\",\"context\":{\"surface\":\"ag\"},\"title\":\"a press was not done\",\"at\":\"2026-11-28T10:42:32Z\",\"source\":\"ag\"}"
EOS";

// 「[Opus 5.5] ground, as the layer that makes and passes Errors.」
__gshared Origin here = Origin("ground", &clock);

// 「[Opus 5.5] The line ground adds to the trace of what it passes on.」
enum HOP = "ground errored left it for Sentry";

// 「[Opus 5.5] What ground errored prints once the Error is left for Sentry, and only then:」
// 「[Opus 5.5] what the caller believes. A ground without this command prints its version」
// 「[Opus 5.5] and exits 0.」
enum TOLD = "left for Sentry\n\0";

// 「[Opus 5.5] As much as one event holds: an Error with a page in its raw, whole. The envelope」
// 「[Opus 5.5] the courier posts it in holds 280 KB (sky.d, shipPass).」
enum EVENT_BYTES = 192 * 1024;
alias ErrorEvent = EventOf!EVENT_BYTES;

// 「[Opus 5.5] The time an Error is made, as sacred-error says one: UTC, to the second.」
size_t clock(char[] into) @nogc nothrow {
    import core.stdc.time : time, strftime, time_t, tm;
    import core.sys.posix.time : gmtime_r;
    time_t now = time(null);
    tm t;
    if (gmtime_r(&now, &t) is null || into.length == 0) return 0;
    return strftime(into.ptr, into.length, "%Y-%m-%dT%H:%M:%SZ", &t);
}

// 「[Opus 5.5] The Error in what `from` handed: its last line received, and passed on with」
// 「[Opus 5.5] ground's line. The caller releases it.」
SacredError received(const(char)[] from, const(char)[] handed) {
    import sacred_error : pass;
    size_t last = 0;
    foreach (i, c; handed) if (c == '\n' && i + 1 < handed.length) last = i + 1;
    auto e = here.receive(from, handed[last .. $]);
    scope (exit) e.release();
    return pass(e, HOP);
}

// "errors should go to sentry as errors"
// 「[Opus 5.5] One event for the Error: its title the message, its JSON whole in contexts as」
// 「[Opus 5.5] sacred_error, as sacred-error's own report sends one. `over` says it did not fit.」
ref ErrorEvent eventOf(ref const SacredError e, const(char)[] json, const(char)[] sessionId) {
    import core.stdc.time : time;
    import sacred_error : label;
    static import sentry;
    __gshared ErrorEvent ev;
    ev = sentry.eventOf!EVENT_BYTES(cast(long) time(null), sessionId, e.id, label(e.severity),
                                    e.title, e.context.surface, json);
    ev.stamp("region", e.context.region);
    ev.stamp("source", e.source);
    return ev;
}

// 「[Opus 5.5] ground errored <from where> <what was handed>: 0 once the Error is left for」
// 「[Opus 5.5] Sentry, 1 when it was not, with why, and 2 when either is missing.」
int handleErrored(int argc, const(char)** argv) {
    import core.stdc.stdio : stderr, stdout, fputs;
    import core.stdc.stdlib : free, getenv;
    import db : openDb, sqlite3, sqlite3_close;
    import hookrun : argLen;
    import outbox : leave;
    if (argc != 4 || argLen(argv[2]) == 0 || argLen(argv[3]) == 0) {
        fputs("ground errored <from where> <what was handed>: an Error a person was shown, told to Sentry whole\n", stderr);
        return 2;
    }
    auto sid = getenv("CLAUDE_CODE_SESSION_ID");
    size_t n = 0;
    if (sid !is null) while (sid[n] != 0) n++;
    const(char)[] session = sid is null ? "" : sid[0 .. n];

    auto e = received(argv[2][0 .. argLen(argv[2])], argv[3][0 .. argLen(argv[3])]);
    scope (exit) e.release();
    auto json = e.json();
    if (json is null) {
        fputs("ground errored: the Error was not written, so it was not left for Sentry\n", stderr);
        return 1;
    }
    scope (exit) free(json.ptr);
    auto ev = &eventOf(e, json, session);
    if (ev.text().length == 0) {
        fputs("ground errored: the Error is larger than one event holds, so it was not left for Sentry\n", stderr);
        return 1;
    }
    auto db = openDb();
    if (db is null) {
        fputs("ground errored: ground's store did not open, so the Error was not left for Sentry\n", stderr);
        return 1;
    }
    scope (exit) sqlite3_close(db);
    if (!leave(cast(sqlite3*) db, session, "event", *ev, nowSeconds())) {
        fputs("ground errored: the outbox refused the Error, so it was not left for Sentry\n", stderr);
        return 1;
    }
    fputs(TOLD.ptr, stdout);
    return 0;
}

private long nowSeconds() @nogc nothrow {
    import core.stdc.time : time;
    return cast(long) time(null);
}
