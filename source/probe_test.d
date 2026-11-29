module probe_test;

// "1991 of 11704 probe rows hold a 7-8 char sha from git commit's [branch sha] line, which never equals a PR head's 40-char sha"
// 「[Opus 5.5] The commit a probe names is the commit's whole id, as a pull request's head is」
// 「[Opus 5.5] named: `git commit` prints a short one on its first line.」

import probe : commitOf;
import libgit2_test : sh, gitOut, scratch;

unittest {
    auto root = scratch("probe");
    auto r = root.text();
    sh("git init -q -b main '", r, "'");
    sh("git -C '", r, "' config user.name ground");
    sh("git -C '", r, "' config user.email ground@localhost");
    sh("printf 'one\\n' > '", r, "/a.d'");
    sh("git -C '", r, "' add -A");
    sh("git -C '", r, "' commit -q -m first");
    auto whole = gitOut(r, "rev-parse HEAD");
    assert(whole.n == 40, whole.text());

    char[128] printed = 0;
    size_t n;
    void put(const(char)[] s) { foreach (c; s) printed[n++] = c; }
    put("[main (root-commit) ");
    put(whole.text()[0 .. 7]);
    put("] first\n 1 file changed, 1 insertion(+)\n");
    auto got = commitOf(printed[0 .. n], r);
    assert(got == whole.text(), got);

    // 「[Opus 5.5] Silence names HEAD whole, as before.」
    assert(commitOf("", r) == whole.text());
}

// "ground on l wrote its last AIProseScoreProbeVariantA1 row 2026-11-28 16:41:58; commits after got none"
// 「[Opus 5.5] Of 116 commits after it, 107 printed something besides git commit's own line:」
// 「[Opus 5.5] pre-commit's [WARNING] and [INFO], or `git commit -q && git log --oneline -1`.」
// 「[Opus 5.5] The commit is still the one the command made.」
unittest {
    auto root = scratch("probe-said");
    auto r = root.text();
    sh("git init -q -b main '", r, "'");
    sh("git -C '", r, "' config user.name ground");
    sh("git -C '", r, "' config user.email ground@localhost");
    sh("printf 'one\\n' > '", r, "/a.d'");
    sh("git -C '", r, "' add -A");
    sh("git -C '", r, "' commit -q -m first");
    auto whole = gitOut(r, "rev-parse HEAD");

    char[512] printed = 0;
    size_t n;
    void put(const(char)[] s) { foreach (c; s) printed[n++] = c; }
    put("[WARNING] Unstaged files detected.\n[INFO] Stashing unstaged files to /tmp/patch1.\n");
    put("ats.wasm into this checkout......Passed\n[main ");
    put(whole.text()[0 .. 7]);
    put("] first\n 1 file changed, 1 insertion(+)\n[INFO] Restored changes from /tmp/patch1.\n");
    assert(commitOf(printed[0 .. n], r) == whole.text(), commitOf(printed[0 .. n], r));

    n = 0;
    put(whole.text()[0 .. 7]);
    put(" first\n");
    assert(commitOf(printed[0 .. n], r) == whole.text(), "`git commit -q && git log --oneline -1` names HEAD");

    // 「[Opus 5.5] A HEAD committed long before names no commit this command made.」
    auto old = scratch("probe-old");
    auto o = old.text();
    sh("git init -q -b main '", o, "'");
    sh("git -C '", o, "' config user.name ground");
    sh("git -C '", o, "' config user.email ground@localhost");
    sh("printf 'one\\n' > '", o, "/a.d'");
    sh("git -C '", o, "' add -A");
    sh("GIT_COMMITTER_DATE='2026-01-01T00:00:00Z' git -C '", o, "' commit -q -m old");
    assert(commitOf("nothing to commit, working tree clean\n", o) == "", "an old HEAD is no commit made now");
}
