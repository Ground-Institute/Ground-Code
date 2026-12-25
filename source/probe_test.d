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

// "Every PR answers made: []"
// 「[Opus 5.5] Every file a commit changes is named from its diff, prose or none: what a」
// 「[Opus 5.5] session committed is attested whether or not it wrote a comment. A file the」
// 「[Opus 5.5] commit deleted is no file of it now.」
unittest {
    import probe : eachFile;
    enum diff = "diff --git a/source/x.d b/source/x.d\n"
        ~ "--- a/source/x.d\n"
        ~ "+++ b/source/x.d\n"
        ~ "@@ -1,0 +2,1 @@\n"
        ~ "+int x = 1;\n"
        ~ "diff --git a/ci/t.sh b/ci/t.sh\n"
        ~ "--- a/ci/t.sh\n"
        ~ "+++ b/ci/t.sh\n"
        ~ "@@ -1,0 +2,1 @@\n"
        ~ "+# a shell comment\n"
        ~ "diff --git a/old.d b/old.d\n"
        ~ "--- a/old.d\n"
        ~ "+++ /dev/null\n";
    __gshared char[64][8] files;
    __gshared size_t[8] lens;
    __gshared size_t n;
    n = 0;
    eachFile(diff, (const(char)[] path) { foreach (i, c; path) files[n][i] = c; lens[n] = path.length; n++; });
    assert(n == 2);
    assert(files[0][0 .. lens[0]] == "source/x.d");
    assert(files[1][0 .. lens[1]] == "ci/t.sh");
}

// 「[Opus 5.5] What a commit is looked up by is an index, not the whole store: a commit just」
// 「[Opus 5.5] made is in none of it, so nothing found meant every row was read. Each lookup」
// 「[Opus 5.5] still finds the commit it is asked for, and not another.」
unittest {
    import probe : COMMITTED, COMMITTED_SQL, PREDICATE, PROBED_SQL;
    import quoteremoval : QUOTE_REMOVED, REMOVED_SQL;
    import db : sqlite3_stmt, sqlite3_prepare_v2, sqlite3_step, sqlite3_finalize, sqlite3_column_text,
                sqlite3_bind_text, sqlite3_close, attestEvent, SQLITE_OK, SQLITE_ROW, SQLITE_TRANSIENT;
    import matcher : contains;
    import db : sqlite3, sqlite3_open, applySchema;
    sqlite3* db;
    assert(sqlite3_open(":memory:\0".ptr, &db) == SQLITE_OK);
    assert(applySchema(db));

    void lookup(string sql, string plan, string predicate) {
        sqlite3_stmt* s;
        assert(sqlite3_prepare_v2(db, plan.ptr, -1, &s, null) == SQLITE_OK);
        bool byIndex;
        while (sqlite3_step(s) == SQLITE_ROW) {
            auto d = sqlite3_column_text(s, 3);
            size_t n = 0;
            while (d[n] != 0) n++;
            if (contains(d[0 .. n], "idx_attestations_pred")) byIndex = true;
        }
        sqlite3_finalize(s);
        assert(byIndex, predicate);

        bool holds(string sha) {
            sqlite3_stmt* q;
            assert(sqlite3_prepare_v2(db, sql.ptr, -1, &q, null) == SQLITE_OK);
            sqlite3_bind_text(q, 1, sha.ptr, cast(int) sha.length, SQLITE_TRANSIENT);
            auto found = sqlite3_step(q) == SQLITE_ROW;
            sqlite3_finalize(q);
            return found;
        }
        assert(!holds("d4bf9cd"), predicate);
        attestEvent(db, predicate, "/tmp", "sess-lookup", `{"commit":"d4bf9cd"}`, "lookup");
        assert(holds("d4bf9cd"), predicate);
        assert(!holds("3a1b2c4"), predicate);
    }
    lookup(COMMITTED_SQL, "EXPLAIN QUERY PLAN " ~ COMMITTED_SQL, COMMITTED);
    lookup(PROBED_SQL, "EXPLAIN QUERY PLAN " ~ PROBED_SQL, PREDICATE);
    lookup(REMOVED_SQL, "EXPLAIN QUERY PLAN " ~ REMOVED_SQL, QUOTE_REMOVED);
    sqlite3_close(db);
}
