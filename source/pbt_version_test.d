module pbt_version_test;

// "i need to be able to tell what version a ritual was given ritual performances"
// "every ritual performance to say which version of its .pbt file it was given"

import proto : parsePbt;

private enum FIRST = "1111111111111111111111111111111111111111";
private enum SECOND = "2222222222222222222222222222222222222222";

private enum sand = parsePbt(
    "#pbt " ~ FIRST ~ " alice/orchard orchard.pbt\n"
    ~ "rites fruit { APPLE { run: `true` } }\n"
    ~ "project { path: \"/alice/orchard\" ritual pick { fruit } }\n"
    ~ "#pbt " ~ SECOND ~ " - pond.pbt\n"
    ~ "# a comment, which names no file\n"
    ~ "project { path: \"/alice/pond\" ritual swim { fruit } }\n");

static assert(sand.ritualCount == 2);
static assert(sand.rituals[0].pbt == "orchard.pbt" && sand.rituals[0].pbtVersion == FIRST);
static assert(sand.rituals[1].pbt == "pond.pbt" && sand.rituals[1].pbtVersion == SECOND);
// 「[Opus 5.6] The repository the file is of; one whose repository nothing named says none.」
static assert(sand.rituals[0].pbtRepo == "alice/orchard" && sand.rituals[1].pbtRepo == "");

// 「[Opus 5.6] A ritual in a text no file was named for says no version, rather than a wrong one.」
private enum bare = parsePbt("rites fruit { APPLE { run: `true` } }\n"
    ~ "project { path: \"/alice/orchard\" ritual pick { fruit } }\n");
static assert(bare.rituals[0].pbt.length == 0 && bare.rituals[0].pbtVersion.length == 0);

// 「[Opus 5.6] The performance is given it at its start, and keeps it through the store and every write after.」
import ritual : writePosition, byPerformanceId, preparePerformance, Staged;
import db : sqlite3, sqlite3_open, sqlite3_close, applySchema, SQLITE_OK;

unittest {
    static immutable parsed = sand;
    Staged st;
    auto p = preparePerformance(parsed, 1, "/alice/pond", 1_798_000_000, st);
    assert(p.pbt == "pond.pbt" && p.pbtVersion == SECOND);

    sqlite3* db;
    assert(sqlite3_open(":memory:\0".ptr, &db) == SQLITE_OK);
    scope (exit) sqlite3_close(db);
    assert(applySchema(db));
    assert(writePosition(db, p));
    auto got = byPerformanceId(db, p.id);
    assert(got.valid && got.p.pbt == "pond.pbt" && got.p.pbtVersion == SECOND);

    // 「[Opus 5.6] A later ground, with a newer file, does not rewrite what this performance was given.」
    auto later = p;
    later.pbtVersion = FIRST;
    assert(writePosition(db, later));
    got = byPerformanceId(db, p.id);
    assert(got.valid && got.p.pbtVersion == SECOND);
}

// "but what if its not git tracked"
// "what if i make a small change, run the ritual again,"
// 「[Opus 5.6] The text a version names is kept by ground the first time it is performed, so a version」
// 「[Opus 5.6] no commit holds is opened from the store.」
private enum pond = "project { path: \"/alice/pond\" ritual swim { fruit } }\n";
private enum withTexts = parsePbt(
    "rites fruit { APPLE { run: `true` } }\n#pbt " ~ SECOND ~ " alice/pond pond.pbt\n" ~ pond,
    FIRST ~ " 9\nnot this\n\n" ~ SECOND ~ " 54\n" ~ pond ~ "\n");
static assert(pond.length == 54);
static assert(withTexts.rituals[0].pbtText == pond);

private long oneNumber(sqlite3* db, string sql) {
    import db : sqlite3_prepare_v2, sqlite3_step, sqlite3_finalize, sqlite3_stmt, sqlite3_column_int64, SQLITE_ROW;
    sqlite3_stmt* st;
    assert(sqlite3_prepare_v2(db, sql.ptr, -1, &st, null) == SQLITE_OK);
    scope (exit) sqlite3_finalize(st);
    assert(sqlite3_step(st) == SQLITE_ROW);
    return sqlite3_column_int64(st, 0);
}

unittest {
    static immutable parsed = withTexts;
    sqlite3* db;
    assert(sqlite3_open(":memory:\0".ptr, &db) == SQLITE_OK);
    scope (exit) sqlite3_close(db);
    assert(applySchema(db));
    foreach (at; [1_798_000_000L, 1_798_000_060L]) {
        Staged st;
        assert(writePosition(db, preparePerformance(parsed, 0, "/alice/pond", at, st)));
    }
    assert(oneNumber(db, "SELECT count(*) FROM ritual_position\0") == 2);
    assert(oneNumber(db, "SELECT count(*) FROM pbt_text\0") == 1, "each version's text once");
    assert(oneNumber(db, "SELECT count(*) FROM ritual_position WHERE pbt_repo = 'alice/pond'\0") == 2);
    // 「[Opus 5.6] And one row for the node, which waits in the stream as every row does.」
    assert(oneNumber(db, "SELECT count(*) FROM attestations WHERE json_extract(predicates, '$[0]') = 'pbt:text' "
        ~ "AND json_extract(attributes, '$.version') = '" ~ SECOND ~ "' AND json_extract(attributes, '$.repo') = 'alice/pond' "
        ~ "AND json_extract(attributes, '$.pbt') = 'pond.pbt' "
        ~ "AND json_extract(attributes, '$.text') = (SELECT text FROM pbt_text) AND qntx_at = 0\0") == 1);
    assert(oneNumber(db, "SELECT count(*) FROM attestations\0") == 1);
    assert(oneNumber(db, "SELECT count(*) FROM ritual_position r JOIN pbt_text t ON t.version = r.pbt_version "
        ~ "WHERE t.text = 'project { path: \"/alice/pond\" ritual swim { fruit } }\n'\0") == 2);
}

// 「[Opus 5.6] The Python is in a file of its own, so the pbt's version no longer says which Python it was.」
private enum PY = "print(1)\n";
private enum withPython = parsePbt(
    "eval ripe `python3 ...` {\n#py " ~ FIRST ~ " alice/tools ripe.py\n description: \"Ripe?\" }\n"
    ~ "eval picked `true` { description: \"Picked?\" }\n"
    ~ "eval sold `python3 ...` {\n#py 3333333333333333333333333333333333333333 - sold.py\n description: \"Sold?\" }\n"
    ~ "rites fruit { APPLE { eval: ripe } PEAR { eval: picked } PLUM { eval: ripe } }\n"
    ~ "rites market { STALL { eval: sold } }\n"
    ~ "#pbt " ~ SECOND ~ " alice/pond pond.pbt\n"
    ~ "project { path: \"/alice/pond\" ritual swim { fruit } ritual dive { fruit market } }\n",
    FIRST ~ " 9\n" ~ PY ~ "\n");
static assert(withPython.evals[0].fileText == PY && withPython.evals[1].fileText == "");

import ritual : evalFiles, saidFiles;
// 「[Opus 5.6] Each file its evals run, once, and whose it is: an eval can come from another repository than the ritual.」
static assert(saidFiles(evalFiles(withPython, 0)).text()
    == `[{"eval":"ripe","file":"ripe.py","repo":"alice/tools","version":"1111111111111111111111111111111111111111"}]`);
static assert(saidFiles(evalFiles(withPython, 1)).text()
    == `[{"eval":"ripe","file":"ripe.py","repo":"alice/tools","version":"1111111111111111111111111111111111111111"},`
    ~ `{"eval":"sold","file":"sold.py","repo":"","version":"3333333333333333333333333333333333333333"}]`);
// 「[Opus 5.6] A ritual whose evals name no file says nothing of one.」
static assert(saidFiles(evalFiles(sand, 0)).text() == "");

// 「[Opus 5.6] A list too long to be recorded whole, and a name JSON does not take as it is, are said by the」
// 「[Opus 5.6] ritual that has them: no sand is built with either (sand/builtin.d).」
import ritual : unsaidFiles;
static assert(unsaidFiles(withPython) == "");
private template times(string s, int n) {
    static if (n <= 0) enum times = "";
    else enum times = s ~ times!(s, n - 1);
}
private auto withName(P)(P p, string name) { p.evals[2].file = name; return p; }
static assert(unsaidFiles(withName(withPython, times!(times!("sold", 50), 50) ~ ".py")) == "dive");
static assert(unsaidFiles(withName(withPython, "so\"ld.py")) == "dive");

unittest {
    import ritual : riteRecord;
    import rite : Verdict;
    static immutable parsed = withPython;
    sqlite3* db;
    assert(sqlite3_open(":memory:\0".ptr, &db) == SQLITE_OK);
    scope (exit) sqlite3_close(db);
    assert(applySchema(db));
    Staged st;
    auto p = preparePerformance(parsed, 0, "/alice/pond", 1_798_000_000, st);
    assert(writePosition(db, p));

    // 「[Opus 5.6] On the row, and still there when the row is read back by whoever walks the next rite.」
    auto got = byPerformanceId(db, p.id);
    assert(got.valid && got.p.evalFiles == saidFiles(evalFiles(parsed, 0)).text());
    assert(oneNumber(db, "SELECT count(*) FROM ritual_position WHERE json_extract(eval_files, '$[0].version') = '" ~ FIRST ~ "'\0") == 1);

    // 「[Opus 5.6] In the record of every rite, as the list it is and no text in quotes.」
    auto rec = riteRecord(got.p, "APPLE", Verdict.Advance, 0, "", -1).text();
    enum want = `,"eval_files":[{"eval":"ripe","file":"ripe.py",`;
    bool found;
    foreach (i; 0 .. rec.length - want.length) if (rec[i .. i + want.length] == want) found = true;
    assert(found);

    // 「[Opus 5.6] A later write does not change what the performance was given.」
    auto later = got.p;
    later.evalFiles = "[]";
    assert(writePosition(db, later));
    assert(oneNumber(db, "SELECT count(*) FROM ritual_position WHERE json_extract(eval_files, '$[0].version') = '" ~ FIRST ~ "'\0") == 1);

    // 「[Opus 5.6] The text of each version is kept the first time it is performed, and told to the node, as a pbt's is.」
    Staged again;
    assert(writePosition(db, preparePerformance(parsed, 0, "/alice/pond", 1_798_000_060, again)));
    assert(oneNumber(db, "SELECT count(*) FROM eval_text\0") == 1);
    assert(oneNumber(db, "SELECT count(*) FROM eval_text WHERE version = '" ~ FIRST ~ "' AND text = 'print(1)\n'\0") == 1);
    assert(oneNumber(db, "SELECT count(*) FROM attestations WHERE json_extract(predicates, '$[0]') = 'eval:text' "
        ~ "AND json_extract(subjects, '$[0]') = 'eval:" ~ FIRST ~ "' "
        ~ "AND json_extract(attributes, '$.repo') = 'alice/tools' AND json_extract(attributes, '$.file') = 'ripe.py' "
        ~ "AND json_extract(attributes, '$.text') = 'print(1)\n' AND qntx_at = 0\0") == 1);
}
