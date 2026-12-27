module pbt_version_test;

// "i need to be able to tell what version a ritual was given ritual performances"
// "every ritual performance to say which version of its .pbt file it was given"

import proto : parsePbt;

private enum FIRST = "1111111111111111111111111111111111111111";
private enum SECOND = "2222222222222222222222222222222222222222";

private enum sand = parsePbt(
    "#pbt orchard.pbt " ~ FIRST ~ "\n"
    ~ "rites fruit { APPLE { run: `true` } }\n"
    ~ "project { path: \"/alice/orchard\" ritual pick { fruit } }\n"
    ~ "#pbt pond.pbt " ~ SECOND ~ "\n"
    ~ "# a comment, which names no file\n"
    ~ "project { path: \"/alice/pond\" ritual swim { fruit } }\n");

static assert(sand.ritualCount == 2);
static assert(sand.rituals[0].pbt == "orchard.pbt" && sand.rituals[0].pbtVersion == FIRST);
static assert(sand.rituals[1].pbt == "pond.pbt" && sand.rituals[1].pbtVersion == SECOND);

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
