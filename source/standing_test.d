module standing_test;

// "to just take into account the worktree"
// "and make it clear that that ground is active for that worktree"

import standing : worktreeOf, worktreeOfProgram;

// 「[Opus 5.5] A program is a worktree's when it stands at <worktree>/.ground/bin/<name>.」
static assert(worktreeOfProgram("/w/ground-wt-x/.ground/bin/ground_hook") == "/w/ground-wt-x");
static assert(worktreeOfProgram("/Users/u/.local/bin/ground_hook") == "");
static assert(worktreeOfProgram("/nix/store/abc-ground/bin/ground") == "");
static assert(worktreeOfProgram("ground_hook") == "");
static assert(worktreeOfProgram("/.ground/bin/ground") == "");

// 「[Opus 5.5] The worktree a session stands in is the nearest tree up whose .git is a file; a checkout」
// 「[Opus 5.5] whose .git is a directory stands in no worktree, and neither does a place outside git.」
unittest {
    import core.sys.posix.stdlib : mkdtemp;
    import db : mkdir;
    import core.stdc.stdio : fopen, fputs, fclose;
    import core.stdc.stdlib : system;

    __gshared char[64] root = "/tmp/ground-standing-XXXXXX\0";
    assert(mkdtemp(root.ptr) !is null);
    size_t rl = 0;
    while (root[rl] != 0) rl++;
    __gshared char[256] p = 0;
    // 「[Opus 5.5] root ~ tail, as a C string in p」
    const(char)[] at(const(char)[] tail) {
        size_t n = 0;
        foreach (c; root[0 .. rl]) p[n++] = c;
        foreach (c; tail) p[n++] = c;
        p[n] = 0;
        return p[0 .. n];
    }
    foreach (d; ["/Ground-Code", "/Ground-Code/.git", "/Ground-Code/source",
                 "/ground-wt-x", "/ground-wt-x/source", "/ground-wt-x/source/sand", "/elsewhere"])
        assert(mkdir(at(d).ptr, 493 /* 0755 */) == 0);
    auto f = fopen(at("/ground-wt-x/.git").ptr, "w");
    assert(f !is null);
    fputs("gitdir: elsewhere\n", f);
    fclose(f);

    __gshared char[256] wt = 0;
    auto w = at("/ground-wt-x");
    foreach (i, c; w) wt[i] = c;
    auto wtPath = wt[0 .. w.length];

    __gshared char[4096] buf = 0;
    assert(worktreeOf(at("/ground-wt-x"), buf[]) == wtPath);
    assert(worktreeOf(at("/ground-wt-x/source/sand"), buf[]) == wtPath);
    assert(worktreeOf(at("/ground-wt-x/"), buf[]) == wtPath);
    assert(worktreeOf(at("/Ground-Code/source"), buf[]) == "");
    assert(worktreeOf(at("/Ground-Code"), buf[]) == "");
    assert(worktreeOf(at("/elsewhere"), buf[]) == "");
    assert(worktreeOf("", buf[]) == "");

    __gshared char[300] rm = 0;
    size_t n = 0;
    foreach (c; "rm -rf ") rm[n++] = c;
    foreach (c; root[0 .. rl]) rm[n++] = c;
    rm[n] = 0;
    system(rm.ptr);
}

// "right, to me it makes sense a session should know, but opportunistically,"
// 「[Opus 5.5] A session is told its ground when it is other than what it was last told, and only then.」
unittest {
    import standing : keepTold, toldOtherwise;
    import core.sys.posix.stdlib : mkdtemp, setenv, unsetenv;
    import core.stdc.stdlib : getenv, system;
    import db : mkdir;

    __gshared char[4096] was = 0;
    auto old = getenv("HOME");
    size_t ol = 0;
    if (old !is null) { while (old[ol] != 0) { was[ol] = old[ol]; ol++; } }
    __gshared char[64] home = "/tmp/ground-told-XXXXXX\0";
    assert(mkdtemp(home.ptr) !is null);
    size_t hl = 0;
    while (home[hl] != 0) hl++;
    setenv("HOME", home.ptr, 1);

    enum machine = "ground 6be4de6 is active for this session: the machine's.";
    enum worktree = "ground v0.20.0-38 is active for this session: the ground installed in the worktree /w";
    // 「[Opus 5.6] A home that never signed in to a node holds no ~/.qntx: what the session was told」
    // 「[Opus 5.6] was kept nowhere there, and every tool use told it that its ground had changed.」
    assert(toldOtherwise("told-1", machine));   // never told
    assert(keepTold("told-1", machine));
    assert(!toldOtherwise("told-1", machine));  // told this already
    {
        // 「[Opus 5.6] The key a sign-in makes is put there later: the folder is the person's alone.」
        import core.sys.posix.sys.stat : stat, stat_t;
        __gshared char[128] qntx = 0;
        foreach (i, c; home[0 .. hl]) qntx[i] = c;
        foreach (i, c; "/.qntx") qntx[hl + i] = c;
        stat_t st;
        assert(stat(qntx.ptr, &st) == 0);
        assert((st.st_mode & 511) == 448); // 0700
    }
    assert(toldOtherwise("told-1", worktree));  // moved into a worktree
    assert(keepTold("told-1", worktree));
    assert(!toldOtherwise("told-1", worktree));
    assert(toldOtherwise("told-1", machine));   // moved back
    assert(!toldOtherwise("../x", machine));    // an id that is no file name is never told

    if (ol > 0) setenv("HOME", was.ptr, 1); else unsetenv("HOME");
    __gshared char[128] rm = 0;
    size_t n = 0;
    foreach (c; "rm -rf ") rm[n++] = c;
    foreach (c; home[0 .. hl]) rm[n++] = c;
    rm[n] = 0;
    system(rm.ptr);
}

// 「[Opus 5.6] A sand this engine refused is part of what a session is told of its ground, so it is told」
// 「[Opus 5.6] once, and told again when that sand is held: its controls went unsaid, and unguarded.」
unittest {
    import standing : sayWhichGround;
    import sand.load : holdLanded, SandHeld, refusedSand;
    import controls : holdSand;
    import matcher : indexOf;
    import zbuf : ZBuf;
    import core.sys.posix.stdlib : setenv, unsetenv;

    scope (exit) { unsetenv("GROUND_SAND"); cast(void) holdLanded("/tmp/ground-no-such-home", ""); holdSand(null); }
    __gshared ZBuf said;

    unsetenv("GROUND_SAND");
    assert(holdLanded("/tmp/ground-no-such-home", "").what == SandHeld.builtin);
    assert(refusedSand().length == 0);
    said.reset();
    sayWhichGround(said);
    assert(indexOf(said.slice(), "do not run") < 0, said.slice());

    setenv("GROUND_SAND", "/tmp/ground-no-such-sand.so", 1);
    assert(holdLanded("/tmp/ground-no-such-home", "").what == SandHeld.refused);
    said.reset();
    sayWhichGround(said);
    assert(indexOf(said.slice(), "is active for this session") >= 0, said.slice());
    assert(indexOf(said.slice(), "Controls do not run: ") >= 0, said.slice());
    assert(indexOf(said.slice(), "/tmp/ground-no-such-sand.so") >= 0, said.slice());
    assert(indexOf(said.slice(), "held: the floor") >= 0, said.slice());

    unsetenv("GROUND_SAND");
    assert(holdLanded("/tmp/ground-no-such-home", "").what == SandHeld.builtin);
    said.reset();
    sayWhichGround(said);
    assert(indexOf(said.slice(), "do not run") < 0, said.slice());
}
