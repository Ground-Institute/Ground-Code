module ritual.evalfile;

// "i need to be able to tell what version a ritual was given ritual performances"
// 「[Opus 5.6] An eval's Python is in a file of its own, so the pbt's version does not say which Python it was.」

import ritual.position : MAX_RITES;

struct EvalFile {
    const(char)[] eval;     // 「[Opus 5.6] the eval that runs it」
    const(char)[] file;     // 「[Opus 5.6] its name, next to the pbt of that eval」
    const(char)[] repo;     // 「[Opus 5.6] the repository it is of, as owner/repo」
    const(char)[] version_; // 「[Opus 5.6] the id git gives its bytes」
    const(char)[] text;     // 「[Opus 5.6] what that version says」
}

struct EvalFiles {
    EvalFile[MAX_RITES] items;
    size_t count;
}

// 「[Opus 5.6] The files behind the evals a ritual's rites name, each eval once, in the order they are walked.」
EvalFiles evalFiles(PR)(auto ref const PR r, size_t ritualIdx) {
    EvalFiles f;
    if (ritualIdx >= r.ritualCount) return f;
    size_t walked;
    foreach (ri; 0 .. r.rituals[ritualIdx].refCount)
        foreach (gi; 0 .. r.ritesCount) {
            if (r.rites[gi].name != r.rituals[ritualIdx].refs[ri].name) continue;
            foreach (i; 0 .. r.rites[gi].riteCount) {
                // 「[Opus 5.6] As far as the walk goes and no further (resolve.d, flatten).」
                if (walked++ >= MAX_RITES) return f;
                auto named = r.rites[gi].rites[i].named;
                if (named.length == 0 || has(f, named)) continue;
                foreach (ei; 0 .. r.evalCount) {
                    if (r.evals[ei].name != named) continue;
                    if (r.evals[ei].file.length > 0)
                        f.items[f.count++] = EvalFile(r.evals[ei].name, r.evals[ei].file, r.evals[ei].fileRepo,
                                                      r.evals[ei].fileVersion, r.evals[ei].fileText);
                    break;
                }
            }
        }
    return f;
}

private bool has(ref const EvalFiles f, const(char)[] eval) {
    foreach (ref it; f.items[0 .. f.count]) if (it.eval == eval) return true;
    return false;
}

enum EVAL_FILES_MAX = 8192;

// 「[Opus 5.6] The list as the row and the record carry it. over is a list that does not fit, which no sand」
// 「[Opus 5.6] is built with (sand/builtin.d), so a performance never carries part of one.」
struct SaidFiles {
    char[EVAL_FILES_MAX] buf = 0;
    size_t len;
    bool over;
    const(char)[] text() const return { return buf[0 .. len]; }

    private void put(const(char)[] s) {
        foreach (c; s) {
            if (len >= buf.length) { over = true; return; }
            buf[len++] = c;
        }
    }
}

SaidFiles saidFiles(const EvalFiles f) {
    SaidFiles s;
    if (f.count == 0) return s;
    foreach (i, ref it; f.items[0 .. f.count]) {
        s.put(i == 0 ? `[{"eval":"` : `,{"eval":"`);
        s.put(it.eval);
        s.put(`","file":"`);
        s.put(it.file);
        s.put(`","repo":"`);
        s.put(it.repo);
        s.put(`","version":"`);
        s.put(it.version_);
        s.put(`"}`);
    }
    s.put(`]`);
    return s;
}

// 「[Opus 5.6] The ritual whose list is over, or that has a name JSON does not take as it is; empty where none is.」
const(char)[] unsaidFiles(PR)(auto ref const PR r) {
    foreach (i; 0 .. r.ritualCount) {
        auto f = evalFiles(r, i);
        if (saidFiles(f).over) return r.rituals[i].name;
        foreach (ref it; f.items[0 .. f.count]) {
            const(char)[][3] names = [it.eval, it.file, it.repo];
            foreach (name; names)
                foreach (c; name) if (c == '"' || c == '\\' || c < ' ') return r.rituals[i].name;
        }
    }
    return "";
}
