module skillload;

// "right, so, it's like read demand for skill,"
//
// 「[Opus 5.5] A hook's row for a skill holds its name and no file. What the session was given is in」
// 「[Opus 5.5] the transcript: the skill's folder, its text, and Claude Code's own name for it,」
// 「[Opus 5.5] <source>:<name>. Each load is a row of its own, skill:loaded, naming its SKILL.md as a」
// 「[Opus 5.5] Read names its file (touch.d).」

import db : sqlite3, sqlite3_stmt, sqlite3_prepare_v2, sqlite3_bind_text, sqlite3_bind_int64,
            sqlite3_step, sqlite3_finalize, sqlite3_changes, sqlite3_column_text, sqlite3_column_bytes,
            SQLITE_OK, SQLITE_ROW, SQLITE_DONE, SQLITE_TRANSIENT;
import transcript : Derived, refused;
import zbuf : ZBuf;

// 「[Opus 5.5] What Claude Code writes before the text of a skill that has a folder.」
enum FOLDER = "Base directory for this skill: ";

private const(char)[] trimmed(const(char)[] s) {
    bool blank(char c) { return c == ' ' || c == '\n' || c == '\r' || c == '\t'; }
    while (s.length > 0 && blank(s[0])) s = s[1 .. $];
    while (s.length > 0 && blank(s[$ - 1])) s = s[0 .. $ - 1];
    return s;
}

// 「[Opus 5.5] A SKILL.md without its front matter, which is what a session is given of it.」
const(char)[] bodyOf(const(char)[] whole) {
    enum open = "---\n", close = "\n---\n";
    if (whole.length >= open.length && whole[0 .. open.length] == open)
        foreach (i; open.length - 1 .. whole.length)
            if (i + close.length <= whole.length && whole[i .. i + close.length] == close)
                return trimmed(whole[i + close.length .. $]);
    return trimmed(whole);
}

private bool sameText(const(char)[] atHead, const(char)[] text) { return bodyOf(atHead) == text; }

// 「[Opus 5.5] A row is the load itself: Claude Code's id of the line that gave it, which a resumed」
// 「[Opus 5.5] session's copy of the line keeps.」
enum LOADS_SQL = "WITH v AS MATERIALIZED (SELECT json_extract(attributes, '$.end') AS e, "
    ~ "json_extract(attributes, '$.line') AS line FROM attestations "
    ~ "WHERE json_extract(predicates, '$[0]') = 'transcript:line' AND json_extract(attributes, '$.path') = ?1 "
    ~ "AND json_extract(attributes, '$.end') > ?2), "
    ~ "w AS MATERIALIZED (SELECT e, line FROM v WHERE (instr(line, '" ~ FOLDER ~ "') > 0 "
    ~ "OR instr(line, '\"invokedSkill\"') > 0) AND json_valid(line)) "
    ~ "SELECT json_extract(line, '$.uuid'), json_extract(line, '$.invokedSkill.path'), "
    ~ "json_extract(line, '$.message.content[0].text'), json_extract(line, '$.timestamp') FROM w "
    ~ "WHERE json_extract(line, '$.type') = 'user' AND (json_extract(line, '$.invokedSkill.path') IS NOT NULL "
    ~ "OR (json_extract(line, '$.sourceToolUseID') IS NOT NULL "
    ~ "AND instr(json_extract(line, '$.message.content[0].text'), '" ~ FOLDER ~ "') = 1)) ORDER BY e\0";

// 「[Opus 5.5] Each skill given among the lines of `path` kept past byte `from`; how many were new.」
Derived skillsFrom(sqlite3* db, const(char)[] path, long from, const(char)[] session) {
    import collected : epochOf;
    import sha256 : Sha256;
    import touch : putHeld;
    Derived d;
    if (db is null) return d;

    sqlite3_stmt* s;
    if (sqlite3_prepare_v2(db, LOADS_SQL.ptr, -1, &s, null) != SQLITE_OK)
        return refused(db, "the skills given could not be read out of the kept lines");
    scope (exit) sqlite3_finalize(s);
    sqlite3_bind_text(s, 1, path.ptr, cast(int) path.length, SQLITE_TRANSIENT);
    sqlite3_bind_int64(s, 2, from);

    const(char)[] str(int col) {
        auto p = cast(const(char)*) sqlite3_column_text(s, col);
        return p is null ? null : p[0 .. sqlite3_column_bytes(s, col)];
    }

    enum ins = "INSERT OR IGNORE INTO attestations "
        ~ "(id, subjects, predicates, contexts, actors, timestamp, source, attributes) VALUES ("
        ~ "'ground:skill-loaded:' || ?1, json_array('session:' || ?2), '[\"skill:loaded\"]', ?3, '[\"ground\"]', "
        ~ "strftime('%Y-%m-%dT%H:%M:%SZ', ?4, 'unixepoch'), 'ground', "
        ~ "json_patch('{}', json_object('tool_name', 'Skill', 'file_path', ?5, 'skill', ?6, 'hash', ?7)))\0";

    int rc;
    while ((rc = sqlite3_step(s)) == SQLITE_ROW) {
        auto uuid = str(0);
        auto skill = str(1);
        auto text = str(2);
        auto when = epochOf(str(3));
        if (uuid is null || text is null || when < 0) continue;

        __gshared ZBuf file, contexts;
        file.reset();
        if (text.length > FOLDER.length && text[0 .. FOLDER.length] == FOLDER) {
            size_t end = FOLDER.length;
            while (end < text.length && text[end] != '\n') end++;
            file.put(text[FOLDER.length .. end]);
            file.put("/SKILL.md");
            text = text[end .. $];
        }
        text = trimmed(text);

        contexts.reset();
        contexts.put(`["session:`);
        contexts.put(session);
        if (file.len > 0) putHeld(contexts, file.slice(), &sameText, text);
        contexts.put(`"]`);

        Sha256 h;
        h.put(cast(const(ubyte)[]) text);
        char[64] hex;
        h.hexInto(hex);

        sqlite3_stmt* one;
        if (sqlite3_prepare_v2(db, ins.ptr, -1, &one, null) != SQLITE_OK)
            return refused(db, "a skill given was not stored");
        void bind(int at, const(char)[] v) {
            if (v.length > 0) sqlite3_bind_text(one, at, v.ptr, cast(int) v.length, SQLITE_TRANSIENT);
        }
        bind(1, uuid);
        bind(2, session);
        bind(3, contexts.slice());
        sqlite3_bind_int64(one, 4, when);
        bind(5, file.slice());
        bind(6, skill);
        bind(7, hex[]);
        bool done = sqlite3_step(one) == SQLITE_DONE;
        sqlite3_finalize(one);
        if (!done) return refused(db, "a skill given was not stored");
        d.added += sqlite3_changes(db);
    }
    if (rc != SQLITE_DONE) return refused(db, "the skills given were not read to the end");
    return d;
}
