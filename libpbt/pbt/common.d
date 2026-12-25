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
    Serve serve;
    Services services;
}

/// "like, mycelia woul define itself in pbt right?"
/// "i accept serve"
/// "What if we are not married to stack the way its implied"
/// "because i left it implied with the idea that its not even what i really want in the longer term"
/// 「[Fable 5.2] That this machine serves a project, and nothing else: serve named a branch」
/// 「[Fable 5.2] (follows) for a day, which wrote down what was left implied on purpose.」
struct Serve {
    bool present;
}

// "for Mycelia to be able to target a secondary branch for following besides main"
// "so the stacks wont actually die in a sense"
// 「[Opus 5.5] What runs on this machine from a project's trees, each by its name: where its tree」
// 「[Opus 5.5] stands, the branches it follows, and what it requires before a commit is put for it.」
struct Service {
    const(char)[] name;
    const(char)[] path;
    enum MOST_FOLLOWED = 4;
    const(char)[][MOST_FOLLOWED] follows;
    size_t followed;
    Requires requires;
    /// "we always want to let a healthy server run for 5m before it next decides to switch again"
    /// "It means i want both, the 10m from start and the 5m since healthy, so QNTX is given 5m at least to do things before it get's killed again."
    /// 「[Opus 5.5] How many seconds what stands has to have answered healthy before another commit」
    /// 「[Opus 5.5] is put in its place; 0 where the service does not say.」
    int healthyFor;
    /// "If steal is occurring, Mycelia prefers not to deploy."
    /// 「[Opus 5.5] The most of the machine's time, in percent, the hypervisor may keep from it while」
    /// 「[Opus 5.5] commits are put on it; -1 where the service does not say.」
    int maxSteal = -1;
    /// 「[Opus 5.5] Where in the text the service begins.」
    size_t at;
}

// 「[Opus 5.5] A commit is put for a service only once the service named in service_ran_hash ran」
// 「[Opus 5.5] that commit, and was healthy as its health says.」
struct Requires {
    bool present;
    const(char)[] ranBy;
    Health health;
}

struct Health {
    bool present;
    const(char)[] get;
    int status;
    /// 「[Opus 5.5] For how many seconds without a break.」
    int seconds;
}

struct Services {
    enum MOST = 8;
    Service[MOST] all;
    size_t count;
    inout(Service)[] list() inout return @safe pure nothrow @nogc { return all[0 .. count]; }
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

/// 「[Fable 5.2] Whether word is a block this schema has in a project. A program that does not use it passes」
/// 「[Fable 5.2] over it by this, so what stands in the block is never that program's to know.」
bool projectBlock(const(char)[] word) { return word == "serve" || word == "service"; }

enum Kind { project, org, laye }

struct Block {
    Kind kind;
    /// 「[Opus 5.5] Where in the text the block begins.」
    size_t at;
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

/// 「[Opus 5.5] A serve block's fields, from just past its {. open is where it begins.」
bool serveBlock(S)(S s, ref size_t pos, ref Serve into, size_t open, ref Bad bad) {
    into.present = true;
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
        if (!st.field) return wrong(bad, "a serve has no such block", at);
        return wrong(bad, "a serve has no such field", at);
    }
}

/// 「[Opus 5.5] A service's fields and blocks, from just past its {, kept in into as the service」
/// 「[Opus 5.5] named name. at is where it begins.」
bool serviceBlock(const(char)[] s, ref size_t pos, const(char)[] name, ref Services into, size_t at, ref Bad bad) {
    if (name.length == 0) return wrong(bad, "a service has no name", at);
    foreach (ref had; into.list)
        if (had.name == name) return wrong(bad, "a project says a service once", at);
    if (into.count >= Services.MOST) return wrong(bad, "a project names more services than are kept", at);
    Service sv;
    sv.name = name;
    sv.at = at;
    while (true) {
        skipBetween(s, pos);
        if (pos >= s.length) return wrong(bad, "a block is not closed", s.length);
        if (s[pos] == '}') {
            pos++;
            break;
        }
        const here = pos;
        Statement st;
        if (!statement(s, pos, st, bad)) return false;
        if (!st.field) {
            if (st.word != "requires") return wrong(bad, "a service has no such block", here);
            if (sv.requires.present) return wrong(bad, "a service requires once", here);
            if (!requiresBlock(s, pos, sv.requires, bad)) return false;
            continue;
        }
        switch (st.word) {
            case "path":
                if (st.val.list) return wrong(bad, "a service says one path", here);
                sv.path = s[st.val.from .. st.val.to];
                break;
            case "follows":
                if (!st.val.list) return wrong(bad, "a service follows a list of branches", here);
                if (!items(s, st.val, sv.follows[], sv.followed, bad)) return false;
                if (sv.followed == 0) return wrong(bad, "a service follows a list of branches", here);
                break;
            case "healthy_for":
                if (st.val.list) return wrong(bad, "a service is healthy for one duration", here);
                sv.healthyFor = seconds(s[st.val.from .. st.val.to]);
                if (sv.healthyFor < 0) return wrong(bad, "a duration is a number of s, m or h", here);
                break;
            case "max_steal":
                if (st.val.list) return wrong(bad, "a service has one max_steal", here);
                sv.maxSteal = percent(s[st.val.from .. st.val.to]);
                if (sv.maxSteal < 0) return wrong(bad, "a percentage is a whole number from 0% to 100%", here);
                break;
            default:
                return wrong(bad, "a service has no such field", here);
        }
    }
    into.all[into.count++] = sv;
    return true;
}

/// 「[Opus 5.5] Every service_ran_hash names another service of the same project.」
bool servicesKnown(ref const Services services, ref Bad bad) {
    foreach (ref sv; services.list) {
        if (!sv.requires.present || sv.requires.ranBy.length == 0) continue;
        if (sv.requires.ranBy == sv.name) return wrong(bad, "a service requires another", sv.at);
        bool known;
        foreach (ref other; services.list)
            if (other.name == sv.requires.ranBy) known = true;
        if (!known) return wrong(bad, "a service requires one its project does not name", sv.at);
    }
    return true;
}

/// 「[Opus 5.5] Every project left in r, one to an origin: the blocks that name one origin are one」
/// 「[Opus 5.5] project, and what each says is kept. Two that say different things of one field are」
/// 「[Opus 5.5] refused. A project that names no origin is one of its own.」
bool gather(ref Reader r, Project[] into, ref size_t n, ref Bad bad) {
    Block b;
    while (next(r, b, bad)) {
        if (b.kind != Kind.project) continue;
        auto p = b.project;
        size_t i = p.origin.length > 0 ? index(into[0 .. n], p.origin) : n;
        if (i == n) {
            if (n >= into.length) return wrong(bad, "more projects than there is room for", b.at);
            into[n++] = p;
            continue;
        }
        auto same = &into[i];
        if (!agree(same.path, p.path)) return wrong(bad, "two blocks of one origin say different paths", b.at);
        if (!agree(same.org, p.org)) return wrong(bad, "two blocks of one origin say different orgs", b.at);
        if (same.name.length == 0) same.name = p.name;
        if (same.serve.present == false) same.serve = p.serve;
        foreach (ref sv; p.services.list) {
            foreach (ref had; same.services.list)
                if (had.name == sv.name) return wrong(bad, "a project says a service once", sv.at);
            if (same.services.count >= Services.MOST) return wrong(bad, "a project names more services than are kept", sv.at);
            same.services.all[same.services.count++] = sv;
        }
    }
    return !bad.any;
}

/// 「[Opus 5.5] The project of an origin, or null.」
const(Project)* find(return scope const(Project)[] projects, const(char)[] origin) {
    const i = index(projects, origin);
    return i < projects.length ? &projects[i] : null;
}

/// 「[Opus 5.5] Where the project of an origin is, or the length when none is.」
size_t index(const(Project)[] projects, const(char)[] origin) {
    foreach (i, ref p; projects)
        if (p.origin == origin) return i;
    return projects.length;
}

private:

/// 「[Opus 5.5] Two say the same, or one of them says nothing and the other is kept.」
bool agree(ref const(char)[] kept, const(char)[] said) {
    if (said.length == 0 || kept == said) return true;
    if (kept.length > 0) return false;
    kept = said;
    return true;
}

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
                b = Block(Kind.project, at);
                b.project.name = st.name;
                if (!fields!projectField(s, r.pos, b.project, bad)) return false;
                const serves = b.project.serve.present || b.project.services.count > 0;
                if (serves && b.project.origin.length == 0) return wrong(bad, "a project that serves names its origin", at);
                return servicesKnown(b.project.services, bad);
            case "org":
                if (st.name.length == 0) return wrong(bad, "an org has no name", at);
                b = Block(Kind.org, at);
                b.org.name = st.name;
                return fields!orgField(s, r.pos, b.org, bad);
            case "laye":
                b = Block(Kind.laye, at);
                return fields!layeField(s, r.pos, b.laye, bad);
            default:
                if (!skip(s, r.pos, bad)) return false;
        }
    }
}

/// 「[Opus 5.5] A requires block, from just past its {: one service_ran_hash, naming the service.」
bool requiresBlock(const(char)[] s, ref size_t pos, ref Requires into, ref Bad bad) {
    into.present = true;
    while (true) {
        skipBetween(s, pos);
        if (pos >= s.length) return wrong(bad, "a block is not closed", s.length);
        if (s[pos] == '}') {
            pos++;
            return true;
        }
        const here = pos;
        Statement st;
        if (!statement(s, pos, st, bad)) return false;
        if (st.field) return wrong(bad, "requires has no such field", here);
        if (st.word != "service_ran_hash") return wrong(bad, "requires has no such block", here);
        if (st.name.length == 0) return wrong(bad, "service_ran_hash names a service", here);
        if (into.ranBy.length) return wrong(bad, "requires names service_ran_hash once", here);
        into.ranBy = st.name;
        if (!ranBlock(s, pos, into.health, bad)) return false;
    }
}

/// 「[Opus 5.5] What a service_ran_hash holds, from just past its {: one health.」
bool ranBlock(const(char)[] s, ref size_t pos, ref Health into, ref Bad bad) {
    while (true) {
        skipBetween(s, pos);
        if (pos >= s.length) return wrong(bad, "a block is not closed", s.length);
        if (s[pos] == '}') {
            pos++;
            return true;
        }
        const here = pos;
        Statement st;
        if (!statement(s, pos, st, bad)) return false;
        if (st.field) return wrong(bad, "service_ran_hash has no such field", here);
        if (st.word != "health") return wrong(bad, "service_ran_hash has no such block", here);
        if (into.present) return wrong(bad, "service_ran_hash says health once", here);
        if (!healthBlock(s, pos, into, bad)) return false;
    }
}

/// 「[Opus 5.5] A health's fields, from just past its {: what is asked, what answers, for how long.」
bool healthBlock(const(char)[] s, ref size_t pos, ref Health into, ref Bad bad) {
    into.present = true;
    while (true) {
        skipBetween(s, pos);
        if (pos >= s.length) return wrong(bad, "a block is not closed", s.length);
        if (s[pos] == '}') {
            pos++;
            return true;
        }
        const here = pos;
        Statement st;
        if (!statement(s, pos, st, bad)) return false;
        if (!st.field) return wrong(bad, "a health has no such block", here);
        if (st.val.list) return wrong(bad, "a health says one of each", here);
        const val = s[st.val.from .. st.val.to];
        switch (st.word) {
            case "get":
                into.get = val;
                break;
            case "status":
                into.status = number(val);
                if (into.status < 100 || into.status > 599) return wrong(bad, "a status is an HTTP status", here);
                break;
            case "for":
                into.seconds = seconds(val);
                if (into.seconds < 0) return wrong(bad, "a duration is a number of s, m or h", here);
                break;
            default:
                return wrong(bad, "a health has no such field", here);
        }
    }
}

bool atInclude(const(char)[] s, size_t pos) {
    return s[pos .. wordEnd(s, pos)] == "include";
}

/// 「[Opus 5.5] A field with its value, or a block up to just past its {. A block's name is bare」
/// 「[Opus 5.5] or quoted, service "devkq" as service devkq, and a list follows its word with or」
/// 「[Opus 5.5] without a colon, follows ["k-stack"] as follows: ["k-stack"].」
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
    if (pos < s.length && s[pos] == '[') {
        st.word = s[at .. wordEnd(s, at)];
        st.field = true;
        return value(s, pos, st.val, bad);
    }
    if (isNameStart(s, pos)) {
        const from = pos;
        pos = wordEnd(s, pos);
        st.name = s[from .. pos];
        skipSpace(s, pos);
    } else if (pos < s.length && s[pos] == '"') {
        const from = pos;
        if (!skipQuoted(s, pos, bad)) return false;
        st.name = s[from + 1 .. pos - 1];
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
                if (st.word == "serve") {
                    if (into.serve.present) return wrong(bad, "a project serves once", at);
                    if (!serveBlock(s, pos, into.serve, at, bad)) return false;
                } else if (st.word == "service") {
                    if (!serviceBlock(s, pos, st.name, into.services, at, bad)) return false;
                } else if (st.word == "scope" ? !noProject(s, pos, bad) : !skip(s, pos, bad))
                    return false;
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
