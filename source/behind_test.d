module behind_test;

// "think of one ] as a day"
// 「[Opus 5.5] What ground says sky is behind with, read from files and a record as they are on disk.」

import behind;
import zbuf : ZBuf;
import libgit2_test : sh, scratch;

unittest {
    Behind b;
    assert(daysBehind(b, 1_000_000) == 0, "nothing waiting is no day");
    b.oldest = 1_000_000;
    assert(daysBehind(b, 1_000_000 + 86_399) == 0, "under a day is none");
    assert(daysBehind(b, 1_000_000 + 86_400) == 1);
    assert(daysBehind(b, 1_000_000 + 17 * 86_400 + 5) == 17);
    assert(daysBehind(b, 10) == 0, "a line from after now is none");
}

// "Thats like, 40 minutes of knowing its bad"
unittest {
    Behind b;
    assert(minutesBehind(b, 1_000_000) == 0, "no row waiting is no minute");
    b.since = 1_000_000;
    assert(minutesBehind(b, 1_000_000 + 59) == 0);
    assert(minutesBehind(b, 1_000_000 + 40 * 60) == 40);
    assert(minutesBehind(b, 10) == 0, "a row from after now is none");
}

unittest {
    assert(firstTime(`{"type":"mode"}` ~ "\n" ~ `{"type":"user","timestamp":"2026-12-02T20:44:39.123Z"}` ~ "\n") == 1_796_244_279);
    assert(firstTime(`{"says":"a \"timestamp\":\"2020-01-01T00:00:00Z"}`) == 0, "words in a message are no time");
    assert(firstTime("") == 0);
}

unittest {
    Record r;
    assert(r.of("/t/a.jsonl\t120\n/t/b c.jsonl\t7\n/t/a.jsonl\t340\nno tab\n/t/d.jsonl\tx\n/t/last.jsonl\t9"));
    assert(r.offsetOf("/t/a.jsonl") == 340, "the last said stands");
    assert(r.offsetOf("/t/b c.jsonl") == 7);
    assert(r.offsetOf("/t/last.jsonl") == 9);
    assert(r.offsetOf("/t/d.jsonl") == 0, "what is no number says nothing");
    assert(r.offsetOf("/t/none.jsonl") == 0, "never sent is from its start");
    Record none;
    assert(none.of(""));
    assert(none.offsetOf("/t/a.jsonl") == 0);
}

// 「[Opus 5.5] A file sent whole is not behind; one sent in part is from its first line not sent;」
// 「[Opus 5.5] a subagent's, in a folder below, is as any; and once all are sent nothing is behind.」
unittest {
    auto root = scratch("behind");
    auto r = root.text();
    enum first = `{"timestamp":"2026-12-01T00:00:00Z"}`;
    enum second = `{"timestamp":"2026-12-05T00:00:00Z"}`;
    enum line = first.length + 1;
    sh("mkdir -p '", r, "/p/s/subagents'");
    sh("printf '%s\\n' '" ~ first ~ "' '" ~ second ~ "' > '", r, "/p/part.jsonl'");
    sh("printf '%s\\n' '" ~ first ~ "' > '", r, "/p/whole.jsonl'");
    sh("printf '%s\\n' '" ~ second ~ "' > '", r, "/p/s/subagents/agent-a.jsonl'");
    sh("printf 'no transcript' > '", r, "/p/notes.txt'");

    __gshared ZBuf said;
    void sent(string file, size_t n) {
        said.put(r);
        said.put(file);
        said.put("\t");
        said.putUint(n);
        said.put("\n");
    }
    said.reset();
    sent("/p/part.jsonl", line);
    sent("/p/whole.jsonl", line);
    Behind b;
    Record rec;
    assert(rec.of(said.slice()));
    assert(addDir(b, r, rec));
    assert(b.files == 2);
    assert(b.bytes == 2 * line);
    assert(b.oldest == 1_796_428_800, "the first line not sent, not the first of the file");

    __gshared ZBuf o;
    o.reset();
    behindInto(o, b, b.oldest + 3 * 86_400);
    assert(o.slice() == `{"days":3,"files":2,"bytes":74,"oldest":1796428800,"minutes":0,"rows":0,"since":0}`, o.slice());

    // 「[Fable 5.2] The stream beside the transcripts: how many rows wait, and since when the oldest does.」
    b.rows = 12;
    b.since = b.oldest + 3 * 86_400 - 41 * 60;
    o.reset();
    behindInto(o, b, b.oldest + 3 * 86_400);
    assert(o.slice() == `{"days":3,"files":2,"bytes":74,"oldest":1796428800,"minutes":41,"rows":12,"since":1796685540}`, o.slice());

    sent("/p/part.jsonl", 2 * line);
    sent("/p/s/subagents/agent-a.jsonl", line);
    Behind after;
    assert(rec.of(said.slice()));
    assert(addDir(after, r, rec));
    assert(after.files == 0 && after.bytes == 0 && after.oldest == 0, "all sent is nothing behind");
}
