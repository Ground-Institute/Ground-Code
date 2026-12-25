module startpbt_test;

// "I can write what governs the agents myself, in my Obsidian, as pbt, and it reaches them without any agent in between."

import startpbt : startDigest, startSpeaks, keepStart;
import hooks : Scope, Control, Msg;

private Scope at(string path, const(Control)[] controls) {
    Scope s;
    s.paths[0] = path;
    s.pathCount = 1;
    s.controls = controls;
    return s;
}

private Control says(string name, string words) {
    Control c;
    c.name = name;
    c.msg = Msg(words);
    return c;
}

// 「[Opus 5.6] What the pbt says at a start is told apart by where the session works, and by each word of it.」
unittest {
    static immutable one = [says("garden", "water it")];
    static immutable two = [says("garden", "water it twice")];
    static immutable moved = [says("gardenw", "ater it")];
    const(Scope)[1] first = [at("/garden/", one)];
    const(Scope)[1] second = [at("/garden/", two)];
    const(Scope)[1] third = [at("/garden/", moved)];
    char[16] a = 0, b = 0, c = 0;
    assert(startDigest(first[], "/agents/orchard/work", a) == "", "pbt for elsewhere is nothing here");
    assert(startDigest(first[], "/agents/garden/work", a).length == 16);
    assert(startDigest(first[], "/agents/garden/work", b) == a);
    assert(startDigest(second[], "/agents/garden/work", b) != a, "other words are other pbt");
    assert(startDigest(third[], "/agents/garden/work", c) != a, "a name's end is not its words' start");
}

// 「[Opus 5.6] A new session is always spoken to. One that goes on is spoken to where the pbt is other than」
// 「[Opus 5.6] what it last heard, and only then; where there is none for it, nothing is said.」
unittest {
    import core.sys.posix.stdlib : mkdtemp, setenv, unsetenv;
    import core.stdc.stdlib : getenv, system;

    __gshared char[4096] was = 0;
    auto old = getenv("HOME");
    size_t ol = 0;
    if (old !is null) { while (old[ol] != 0) { was[ol] = old[ol]; ol++; } }
    __gshared char[64] home = "/tmp/ground-startpbt-XXXXXX\0";
    assert(mkdtemp(home.ptr) !is null);
    // 「[Opus 5.6] The home holds no .qntx yet: nothing was kept there, and each start said it all again.」
    size_t hl = 0;
    while (home[hl] != 0) hl++;
    setenv("HOME", home.ptr, 1);

    enum before = "aaaaaaaaaaaaaaaa", after = "bbbbbbbbbbbbbbbb";
    assert(startSpeaks("startup", "s-1", before));
    assert(startSpeaks("clear", "s-1", before));
    assert(startSpeaks(null, "s-1", before));
    keepStart("s-1", before);
    assert(startSpeaks("startup", "s-1", before));
    assert(!startSpeaks("resume", "s-1", before), "it heard this");
    assert(startSpeaks("resume", "s-1", after), "the pbt changed");
    keepStart("s-1", after);
    assert(!startSpeaks("resume", "s-1", after));
    assert(!startSpeaks("compact", "s-1", before), "compacting is no start");
    assert(startSpeaks("resume", "s-2", before), "it never heard any");
    assert(!startSpeaks("resume", "s-2", ""), "there is none for it");
    keepStart("s-1", "");
    assert(startSpeaks("resume", "s-1", after), "taken away and written again, it is said again");

    if (ol > 0) setenv("HOME", was.ptr, 1); else unsetenv("HOME");
    __gshared char[128] rm = 0;
    size_t n = 0;
    foreach (c; "rm -rf ") rm[n++] = c;
    foreach (c; home[0 .. hl]) rm[n++] = c;
    rm[n] = 0;
    system(rm.ptr);
}
