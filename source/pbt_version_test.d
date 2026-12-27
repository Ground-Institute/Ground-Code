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
