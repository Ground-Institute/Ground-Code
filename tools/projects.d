/// 「[Opus 5.6] projects — what wind reads in a pbt: its projects, the directories it includes, and the files its evals name.」
module projects;

import pbt.read : atInclude, Bad, skip, skipBetween, Statement, statement, Value, value, wordEnd, wrong;

struct Project {
    string path;
    string origin;
    string openapi;
    /// 「[Opus 5.6] Whether it holds an env block.」
    bool env;
    /// 「[Opus 5.6] Where its } stands: what wind writes back into the project goes before it.」
    size_t close;
}

/// 「[Opus 5.6] An eval: open is where its { stands, and from and to are its file field, where it has one.」
struct Eval {
    string name;
    string file;
    size_t open;
    size_t from, to;
}

struct Said {
    Project[] projects;
    string[] includes;
    Eval[] evals;
    Bad bad;
}

// "right, i thought this part wasnt nicely done yet."
/// 「[Opus 5.6] Every project at the top of text that says a path, in the order written, every include and every eval.」
/// 「[Opus 5.6] Where text is wrong, bad says what and where, and what was read before it is no answer.」
Said readPbt(string text) {
    Said said;
    size_t pos;
    while (true) {
        skipBetween(text, pos);
        if (pos >= text.length) return said;
        if (text[pos] == '}') {
            wrong(said.bad, "a block is closed that was not opened", pos);
            return said;
        }
        if (atInclude(text, pos)) {
            Value v;
            pos = wordEnd(text, pos);
            if (!value(text, pos, v, said.bad)) return said;
            said.includes ~= text[v.from .. v.to];
            continue;
        }
        const at = pos;
        Statement st;
        if (!statement(text, pos, st, said.bad)) return said;
        if (st.field) {
            wrong(said.bad, "a field stands in no block", at);
            return said;
        }
        if (st.word == "eval") {
            Eval e;
            e.name = st.name.idup;
            e.open = pos - 1;
            if (!readEval(text, pos, e, st.val.to > 0, at, said.bad)) return said;
            said.evals ~= e;
            continue;
        }
        if (st.word != "project") {
            if (!skip(text, pos, said.bad)) return said;
            continue;
        }
        Project p;
        if (!readProject(text, pos, p, said.bad)) return said;
        if (p.path.length > 0) said.projects ~= p;
    }
}

// "instead i would want to see that next to the file if you get what i mean, so it tracks as python in git"
private bool readEval(string text, ref size_t pos, ref Eval e, bool command, size_t at, ref Bad bad) {
    while (true) {
        skipBetween(text, pos);
        if (pos >= text.length) return wrong(bad, "a block is not closed", text.length);
        if (text[pos] == '}') {
            pos++;
            if (command || e.file.length > 0) return true;
            return wrong(bad, "an eval has a command or a file, and this one has neither", at);
        }
        const from = pos;
        Statement st;
        if (!statement(text, pos, st, bad)) return false;
        if (!st.field) {
            if (!skip(text, pos, bad)) return false;
            continue;
        }
        if (st.word != "file") continue;
        if (command) return wrong(bad, "an eval has a command or a file, and this one has both", from);
        if (e.file.length > 0) return wrong(bad, "an eval has one file, and this one names a second", from);
        e.file = text[st.val.from .. st.val.to];
        if (st.val.list || !isPyName(e.file)) return wrong(bad, "an eval's file is a .py next to its pbt, by its name", from);
        e.from = from;
        e.to = pos;
    }
}

private bool isPyName(string name) {
    if (name.length < 4 || name[$ - 3 .. $] != ".py") return false;
    foreach (c; name) if (c == '/' || c == ' ' || c == '\t' || c == '\n' || c == '\r') return false;
    return true;
}

private bool readProject(string text, ref size_t pos, ref Project p, ref Bad bad) {
    while (true) {
        skipBetween(text, pos);
        if (pos >= text.length) return wrong(bad, "a block is not closed", text.length);
        if (text[pos] == '}') {
            p.close = pos++;
            return true;
        }
        Statement st;
        if (!statement(text, pos, st, bad)) return false;
        if (!st.field) {
            if (st.word == "env") p.env = true;
            if (!skip(text, pos, bad)) return false;
            continue;
        }
        if (st.val.list) continue;
        auto val = text[st.val.from .. st.val.to];
        switch (st.word) {
            case "path": p.path = val; break;
            case "origin": p.origin = val; break;
            case "openapi": p.openapi = val; break;
            default:
        }
    }
}
