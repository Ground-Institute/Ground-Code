module started_test;

// 「[Opus 5.5] What ground ritual prints of a performance it started, after its rites: where」
// 「[Opus 5.5] it performs, then the id its rite rows name in performance:.」

import core.stdc.stdio : fclose, fread, rewind, tmpfile;
import ritual.position : Position, printWhere;

unittest {
    Position p;
    p.id = "screenshots-1796745600";
    p.worktree = "/home/u/src/grove/.trees/screenshots-1796745600";

    auto f = tmpfile();
    assert(f !is null);
    printWhere(f, p);
    rewind(f);
    char[256] buf = 0;
    auto n = fread(buf.ptr, 1, buf.length, f);
    fclose(f);

    assert(buf[0 .. n] == "/home/u/src/grove/.trees/screenshots-1796745600\nscreenshots-1796745600\n");
}

// 「[Opus 5.5] A ritual with no tree of its own performs in the project: the second line is」
// 「[Opus 5.5] still its id, though nothing in the first names it.」
unittest {
    Position p;
    p.id = "grove-1796745600";
    p.worktree = "/home/u/src/grove";

    auto f = tmpfile();
    printWhere(f, p);
    rewind(f);
    char[256] buf = 0;
    auto n = fread(buf.ptr, 1, buf.length, f);
    fclose(f);

    assert(buf[0 .. n] == "/home/u/src/grove\ngrove-1796745600\n");
}
