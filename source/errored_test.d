module errored_test;

// "just show a short message that its errored and reported to sentry"
// "Stringly-typed envelopes. A failure crossing a layer boundary must be the `Error` type, not a free-form string."

import errored;
import sacred_error : Origin, SacredError, What, Severity;

private size_t noClock(char[] into) @nogc nothrow { return 0; }

// 「[Opus 5.5] What ag hands ground: what it drew, a newline, and its Error whole as the last line.」
private char[] handed(ref SacredError made, const(char)[] drawn) {
    import core.stdc.stdlib : malloc;
    import core.stdc.string : memcpy;
    auto j = made.json();
    auto text = (cast(char*) malloc(drawn.length + 1 + j.length))[0 .. drawn.length + 1 + j.length];
    // 「[Opus 5.5] memcpy, as a slice copy wants druntime and dub test builds -betterC.」
    memcpy(text.ptr, drawn.ptr, drawn.length);
    text[drawn.length] = '\n';
    memcpy(text.ptr + drawn.length + 1, j.ptr, j.length);
    return text;
}

// 「[Opus 5.5] ag's Error comes to Sentry as ag made it, with ground's one line added to」
// 「[Opus 5.5] its trace, and nothing else of it changed.」
unittest {
    Origin ag = Origin("ag", &noClock);
    What what;
    what.severity = Severity.error;
    what.context.surface = "ag";
    what.title = "a press was not done";
    what.why = "laye answered 502";
    auto made = ag.make(what);
    auto text = handed(made, "a press errored: /api/collected/release answered 502");

    auto e = received("ag", text);
    assert(e.made);
    assert(e.source == "ag", e.source);
    assert(e.title == "a press was not done", e.title);
    assert(e.id == made.id, e.id);
    assert(e.trace.length == 1 && e.trace[0] == HOP, e.trace.length ? e.trace[0] : "no trace");
    e.release();
    made.release();
}

// 「[Opus 5.5] What is no Error is ground's own finding, the answer whole as its raw.」
unittest {
    enum page = "a press errored\n<!DOCTYPE html><title>ground.institute | 502: Bad gateway</title>";
    auto e = received("ag", page);
    assert(e.made);
    assert(e.source == "ground", e.source);
    assert(e.raw == "<!DOCTYPE html><title>ground.institute | 502: Bad gateway</title>", e.raw);
    e.release();
}

// "errors should go to sentry as errors"
// 「[Opus 5.5] The Error crosses to Sentry whole, as an event: its title the message, its JSON in」
// 「[Opus 5.5] contexts as sacred_error, a page in its raw and all.」
unittest {
    import core.stdc.stdlib : free, malloc;
    enum big = 70_000;
    auto raw = (cast(char*) malloc(big))[0 .. big];
    import core.stdc.string : memset;
    memset(raw.ptr, 'x', raw.length);
    Origin ag = Origin("ag", &noClock);
    What what;
    what.severity = Severity.error;
    what.context.surface = "ag";
    what.title = "a press was not done";
    what.raw = raw;
    auto made = ag.make(what);
    auto j = made.json();
    assert(j.length > big);
    import scan : contains;
    auto ev = &eventOf(made, j, "sid-1");
    assert(ev.text().length > j.length, "the Error did not fit its event whole");
    assert(contains(ev.text(), `"message":{"formatted":"a press was not done"}`));
    assert(contains(ev.text(), `"level":"error"`));
    assert(contains(ev.text(), `"surface":"ag"`));
    assert(contains(ev.text(), `"error_id":"`));
    assert(contains(ev.text(), `"sacred_error":{"id":"`), "the Error whole, in contexts");
    free(j.ptr);
    made.release();
    free(raw.ptr);
}

// 「[Opus 5.5] Without a from-where and what was handed, nothing is told, and how to ask is said.」
unittest {
    const(char)*[3] argv = ["ground", "errored", "ag"];
    assert(handleErrored(3, argv.ptr) == 2);
    const(char)*[4] empty = ["ground", "errored", "ag", ""];
    assert(handleErrored(4, empty.ptr) == 2);
}
