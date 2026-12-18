module skillload_test;

// "right, so, it's like read demand for skill,"

version (Posix):

import skillload : skillsFrom, bodyOf;
import transcript : keepLines;

// 「[Opus 5.5] What stands after the front matter is what a session is given.」
static assert(bodyOf("---\nname: a\n---\n\n# A\n") == "# A");
static assert(bodyOf("# A\n") == "# A");
static assert(bodyOf("---\nname: a\n") == "---\nname: a");

private enum HERE = __FILE_FULL_PATH__;
private enum TOP = HERE[0 .. $ - "/source/skillload_test.d".length];

unittest {
    import db : sqlite3, sqlite3_open, sqlite3_close, applySchema, SQLITE_OK,
        sqlite3_prepare_v2, sqlite3_step, sqlite3_column_int64, sqlite3_finalize, sqlite3_stmt, SQLITE_ROW;
    import zbuf : ZBuf;
    import libgit2 : Repo;

    sqlite3* db;
    assert(sqlite3_open(":memory:\0".ptr, &db) == SQLITE_OK);
    assert(applySchema(db));
    scope (exit) sqlite3_close(db);

    long count(string where) {
        sqlite3_stmt* st;
        ZBuf q;
        q.put("SELECT count(*) FROM attestations WHERE json_extract(predicates, '$[0]') = 'skill:loaded' AND ");
        q.put(where);
        assert(sqlite3_prepare_v2(db, q.ptr(), -1, &st, null) == SQLITE_OK, where);
        scope (exit) sqlite3_finalize(st);
        return sqlite3_step(st) == SQLITE_ROW ? sqlite3_column_int64(st, 0) : -1;
    }

    // 「[Opus 5.5] As Claude Code 2.1.351 writes a skill it gives a session.」
    enum GIVEN = `{"isSidechain":false,"type":"user","message":{"role":"user","content":[{"type":"text",`
        ~ `"text":"Base directory for this skill: /u/.claude/skills/obsidian-markdown\n\n# Obsidian\n"}]},`
        ~ `"isMeta":true,"invokedSkill":{"name":"obsidian-markdown","path":"userSettings:obsidian-markdown"},`
        ~ `"uuid":"u-1","timestamp":"2026-12-17T11:20:38.000Z","sourceToolUseID":"toolu_1","sessionId":"s-1"}`;
    // 「[Opus 5.5] One inside Claude Code itself has no folder, and Claude Code's own name for it.」
    enum BUNDLED = `{"type":"user","message":{"role":"user","content":[{"type":"text","text":"# Computer use\n"}]},`
        ~ `"isMeta":true,"invokedSkill":{"name":"computer-use","path":"bundled:computer-use"},`
        ~ `"uuid":"u-2","timestamp":"2026-12-13T05:52:27.000Z","sourceToolUseID":"toolu_2","sessionId":"s-1"}`;
    // 「[Opus 5.5] The words said by somebody are no load.」
    enum SAID = `{"type":"assistant","message":{"role":"assistant","content":[{"type":"text",`
        ~ `"text":"Base directory for this skill: /u/x"}]},"uuid":"u-3","timestamp":"2026-12-17T11:21:00.000Z"}`;
    enum TYPED = `{"type":"user","message":{"role":"user","content":[{"type":"text",`
        ~ `"text":"Base directory for this skill: /u/x"}]},"uuid":"u-4","timestamp":"2026-12-17T11:21:00.000Z"}`;

    enum lines = GIVEN ~ "\n" ~ BUNDLED ~ "\n" ~ SAID ~ "\n" ~ TYPED ~ "\n";
    assert(keepLines(db, "/t/a.jsonl", "s-1", lines, 0).ok);
    assert(skillsFrom(db, "/t/a.jsonl", 0, "s-1").added == 2, "two skills were loaded");
    assert(skillsFrom(db, "/t/a.jsonl", 0, "s-1").added == 0, "read again, nothing new");

    assert(count("json_extract(attributes, '$.file_path') = '/u/.claude/skills/obsidian-markdown/SKILL.md' "
        ~ "AND json_extract(attributes, '$.skill') = 'userSettings:obsidian-markdown' "
        ~ "AND json_extract(attributes, '$.tool_name') = 'Skill' "
        ~ "AND contexts = '[\"session:s-1\"]' AND timestamp = '2026-12-17T11:20:38Z'") == 1);
    assert(count("json_extract(attributes, '$.file_path') IS NULL "
        ~ "AND json_extract(attributes, '$.skill') = 'bundled:computer-use'") == 1);

    // 「[Opus 5.5] A resumed session carries the lines of the one before it: the same load, once.」
    assert(keepLines(db, "/t/b.jsonl", "s-2", lines, 0).ok);
    assert(skillsFrom(db, "/t/b.jsonl", 0, "s-2").added == 0, "a copy is no second load");

    // 「[Opus 5.5] A skill of a repository: the commit is named when the text given is that commit's.」
    enum P = ".claude/skills/ground-commands/SKILL.md";
    Repo g;
    assert(g.open(TOP));
    scope (exit) g.close();
    __gshared char[262144] held;
    auto whole = g.atHead(P, held[]);
    assert(whole.length > 0, "ground's own skill is at HEAD");

    string load(const(char)[] text, string uuid) {
        string line = `{"type":"user","message":{"role":"user","content":[{"type":"text","text":"Base directory for this skill: `
            ~ TOP ~ `/.claude/skills/ground-commands\n\n`;
        foreach (c; text) {
            if (c == '\n') line ~= `\n`;
            else if (c == '\t') line ~= `\t`;
            else if (c == '"') line ~= `\"`;
            else if (c == '\\') line ~= `\\`;
            else line ~= c;
        }
        return line ~ `"}]},"uuid":"` ~ uuid ~ `","timestamp":"2026-12-18T10:00:00.000Z","sourceToolUseID":"t"}` ~ "\n";
    }
    assert(keepLines(db, "/t/c.jsonl", "s-3", load(bodyOf(whole), "u-5"), 0).ok);
    assert(skillsFrom(db, "/t/c.jsonl", 0, "s-3").added == 1);
    assert(count("contexts LIKE '%\"file:%@%:.claude/skills/ground-commands/SKILL.md\"]' AND id LIKE '%u-5'") == 1);

    assert(keepLines(db, "/t/d.jsonl", "s-4", load("another text", "u-6"), 0).ok);
    assert(skillsFrom(db, "/t/d.jsonl", 0, "s-4").added == 1);
    assert(count("contexts = '[\"session:s-4\"]' AND id LIKE '%u-6'") == 1, "a text HEAD does not hold names no commit");
}
