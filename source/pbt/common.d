/// "project is more common for use availability than just ground"
///
/// 「[Opus 5.5] The blocks a pbt says to more than one program: project, org and laye. Every other」
/// 「[Opus 5.5] block, and every field of a project that is not here, is passed over.」
module pbt.common;

import pbt.read;

@safe pure nothrow @nogc:

struct Project {
    const(char)[] name;
    const(char)[] path;
    /// 「[Opus 5.5] owner/repo.」
    const(char)[] origin;
    /// 「[Opus 5.5] The name of the org it belongs to.」
    const(char)[] org;
}

struct Org {
    const(char)[] name;
    const(char)[] github;
    long actionsMinutes;
    const(char)[] administrator;
}

struct Laye {
    const(char)[] url;
    /// 「[Opus 5.5] The name of the org that governs it.」
    const(char)[] org;
}

/// 「[Opus 5.5] Each says whether key is a field of the block, and keeps it when it is. P, O and L are」
/// 「[Opus 5.5] the structs above, or a program's own with these fields among others.」
bool projectField(P, S)(ref P p, const(char)[] key, S val) {
    switch (key) {
        case "path": p.path = val; return true;
        case "origin": p.origin = val; return true;
        case "org": p.org = val; return true;
        default: return false;
    }
}

bool orgField(O, S)(ref O o, const(char)[] key, S val) {
    switch (key) {
        case "github": o.github = val; return true;
        case "actions_minutes": o.actionsMinutes = number(val); return true;
        case "administrator": o.administrator = val; return true;
        default: return false;
    }
}

bool layeField(L, S)(ref L l, const(char)[] key, S val) {
    switch (key) {
        case "url": l.url = val; return true;
        case "org": l.org = val; return true;
        default: return false;
    }
}

enum Kind { project, org, laye }

struct Block {
    Kind kind;
    Project project;
    Org org;
    Laye laye;
}

/// 「[Opus 5.5] A pbt being read. What a Block says are slices of text, and live as long as it does.」
struct Reader {
    const(char)[] text;
    size_t pos;
    /// 「[Opus 5.5] The scopes pos stands in: a project can stand in one.」
    size_t scopes;
    Bad stopped;
}

/// 「[Opus 5.5] The next project, org or laye. False at the end, and false with bad where the text is」
/// 「[Opus 5.5] wrong: a reader that stopped there stays stopped.」
bool next(ref Reader r, ref Block b, ref Bad bad) {
    if (!r.stopped.any && step(r, b, r.stopped)) return true;
    bad = r.stopped;
    return false;
}

private:

bool step(ref Reader r, ref Block b, ref Bad bad) {
    auto s = r.text;
    while (true) {
        skipBetween(s, r.pos);
        if (r.pos >= s.length)
            return r.scopes > 0 ? wrong(bad, "a block is not closed", s.length) : false;
        if (s[r.pos] == '}') {
            if (r.scopes == 0) return wrong(bad, "a block is closed that was not opened", r.pos);
            r.scopes--;
            r.pos++;
            continue;
        }

        Statement st;
        if (r.scopes == 0 && atInclude(s, r.pos)) {
            Value v;
            r.pos = wordEnd(s, r.pos);
            if (!value(s, r.pos, v, bad)) return false;
            continue;
        }
        const at = r.pos;
        if (!statement(s, r.pos, st, bad)) return false;
        if (st.field) {
            if (r.scopes == 0) return wrong(bad, "a field stands in no block", at);
            continue;
        }
        switch (st.word) {
            case "scope":
                r.scopes++;
                continue;
            case "project":
                b = Block(Kind.project);
                b.project.name = st.name;
                return fields!projectField(s, r.pos, b.project, bad);
            case "org":
                if (st.name.length == 0) return wrong(bad, "an org has no name", at);
                b = Block(Kind.org);
                b.org.name = st.name;
                return fields!orgField(s, r.pos, b.org, bad);
            case "laye":
                b = Block(Kind.laye);
                return fields!layeField(s, r.pos, b.laye, bad);
            default:
                if (!skip(s, r.pos, bad)) return false;
        }
    }
}

bool atInclude(const(char)[] s, size_t pos) {
    return s[pos .. wordEnd(s, pos)] == "include";
}

/// 「[Opus 5.5] A field with its value, or a block up to just past its {.」
struct Statement {
    const(char)[] word;
    const(char)[] name;
    bool field;
    Value val;
}

bool statement(const(char)[] s, ref size_t pos, ref Statement st, ref Bad bad) {
    const at = pos;
    pos = wordEnd(s, pos);
    if (pos == at) return wrong(bad, "a word is missing", at);
    st.word = baseOf(s[at .. pos]);
    skipSpace(s, pos);
    if (pos < s.length && s[pos] == ':') {
        st.word = s[at .. pos];
        while (st.word.length && isSpace(st.word[$ - 1])) st.word = st.word[0 .. $ - 1];
        st.field = true;
        pos++;
        return value(s, pos, st.val, bad);
    }
    if (isNameStart(s, pos)) {
        const from = pos;
        pos = wordEnd(s, pos);
        st.name = s[from .. pos];
        skipSpace(s, pos);
    }
    if (pos >= s.length) return wrong(bad, "a block is not opened", at);
    if (s[pos] != '{') return wrong(bad, "a field has no colon", at);
    pos++;
    return true;
}

bool fields(alias keep, T)(const(char)[] s, ref size_t pos, ref T into, ref Bad bad) {
    while (true) {
        skipBetween(s, pos);
        if (pos >= s.length) return wrong(bad, "a block is not closed", s.length);
        if (s[pos] == '}') {
            pos++;
            return true;
        }
        const at = pos;
        Statement st;
        if (!statement(s, pos, st, bad)) return false;
        if (!st.field) {
            static if (is(T == Project)) {
                if (st.word == "project") return wrong(bad, "a project stands in a project", at);
                if (st.word == "scope" ? !noProject(s, pos, bad) : !skip(s, pos, bad)) return false;
            } else static if (is(T == Org)) {
                if (st.word != "sentry") return wrong(bad, "an org has no such block", at);
                if (!skip(s, pos, bad)) return false;
            } else
                return wrong(bad, "a laye has no such block", at);
            continue;
        }
        static if (is(T == Project)) {
            const ours = st.word == "path" || st.word == "origin" || st.word == "org";
            if (ours && st.val.list) return wrong(bad, "a project says one path, one origin and one org", at);
            if (!st.val.list) keep(into, st.word, s[st.val.from .. st.val.to]);
        } else {
            enum none = is(T == Org) ? "an org has no such field" : "a laye has no such field";
            if (st.val.list || !keep(into, st.word, s[st.val.from .. st.val.to])) return wrong(bad, none, at);
        }
    }
}

/// 「[Opus 5.5] Past a scope a project holds. A project in it would be passed over unread, so it is refused.」
bool noProject(const(char)[] s, ref size_t pos, ref Bad bad) {
    size_t depth = 1;
    while (depth > 0) {
        skipBetween(s, pos);
        if (pos >= s.length) return wrong(bad, "a block is not closed", s.length);
        if (s[pos] == '}') {
            depth--;
            pos++;
            continue;
        }
        const at = pos;
        Statement st;
        if (!statement(s, pos, st, bad)) return false;
        if (st.field) continue;
        if (st.word == "project") return wrong(bad, "a project stands in a project", at);
        if (st.word == "scope") depth++;
        else if (!skip(s, pos, bad)) return false;
    }
    return true;
}
