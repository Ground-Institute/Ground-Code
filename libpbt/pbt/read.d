/// 「[Opus 5.5] How a pbt is written: words, values and blocks. It imports nothing, and what is wrong」
/// 「[Opus 5.5] comes back as data, so a running program reads with it as a build does.」
module pbt.read;

@safe pure nothrow @nogc:

/// 「[Opus 5.5] What is wrong with a text, and where in it.」
struct Bad {
    string what;
    size_t at;
    bool any() const pure nothrow @nogc { return what.length > 0; }
}

bool wrong(ref Bad bad, string what, size_t at) {
    bad = Bad(what, at);
    return false;
}

/// 「[Opus 5.5] The line `at` is on, counted from 1.」
size_t lineOf(const(char)[] s, size_t at) {
    size_t line = 1;
    foreach (i, c; s) {
        if (i >= at) break;
        if (c == '\n') line++;
    }
    return line;
}

bool isSpace(char c) { return c == ' ' || c == '\t' || c == '\n' || c == '\r'; }

/// 「[Opus 5.5] Whether a block's name begins here.」
bool isNameStart(const(char)[] s, size_t pos) {
    if (pos >= s.length) return false;
    auto c = s[pos];
    return (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z')
        || (c >= '0' && c <= '9') || c == '_' || c == '-';
}

void skipSpace(const(char)[] s, ref size_t pos) {
    while (pos < s.length && isSpace(s[pos])) pos++;
}

void skipLine(const(char)[] s, ref size_t pos) {
    while (pos < s.length && s[pos] != '\n') pos++;
    if (pos < s.length) pos++;
}

/// 「[Opus 5.5] Past the space and the comments between two statements.」
void skipBetween(const(char)[] s, ref size_t pos) {
    while (true) {
        skipSpace(s, pos);
        if (pos >= s.length || s[pos] != '#') return;
        skipLine(s, pos);
    }
}

/// 「[Opus 5.5] The end of the word that begins here.」
size_t wordEnd(const(char)[] s, size_t pos) {
    while (pos < s.length && !isSpace(s[pos]) && s[pos] != ':' && s[pos] != '{' && s[pos] != '}')
        pos++;
    return pos;
}

/// 「[Opus 5.5] The end of the value with no quotes that begins here.」
size_t bareEnd(const(char)[] s, size_t pos) {
    while (pos < s.length && !isSpace(s[pos]) && s[pos] != '}') pos++;
    return pos;
}

/// 「[Opus 5.5] Past the quote or backtick that closes the one here. Nothing is escaped in either.」
bool skipQuoted(const(char)[] s, ref size_t pos, ref Bad bad) {
    const open = pos, mark = s[pos];
    pos++;
    while (pos < s.length && s[pos] != mark) pos++;
    if (pos >= s.length)
        return wrong(bad, mark == '"' ? "a quoted value is not closed" : "a backtick value is not closed", open);
    pos++;
    return true;
}

/// 「[Opus 5.5] Past the } that closes the block pos stands in, whatever the block holds. A # is a」
/// 「[Opus 5.5] comment where a statement could begin, in a sequence too, and a value's in a value.」
bool skip(const(char)[] s, ref size_t pos, ref Bad bad) {
    size_t depth = 1, lists;
    while (pos < s.length) {
        const c = s[pos];
        if (c == '"' || c == '`') {
            if (!skipQuoted(s, pos, bad)) return false;
        } else if (c == '{') {
            depth++;
            pos++;
        } else if (c == '}') {
            depth--;
            pos++;
            if (depth == 0) return true;
        } else if (c == '[') {
            if (lists > 0 || afterParen(s, pos)) lists++;
            pos++;
        } else if (c == ']') {
            if (lists > 0) lists--;
            pos++;
        } else if (c == ':') {
            pos++;
            skipSpace(s, pos);
            if (pos < s.length && s[pos] == '#') pos = bareEnd(s, pos);
            else if (pos < s.length && s[pos] == '[') {
                lists++;
                pos++;
            }
        } else if (c == '#' && lists == 0) {
            skipLine(s, pos);
        } else if (isSpace(c) || c == '#') {
            pos++;
        } else {
            while (pos < s.length && !isSpace(s[pos]) && s[pos] != ':' && s[pos] != '"' && s[pos] != '`'
                    && s[pos] != '{' && s[pos] != '}' && s[pos] != '[' && s[pos] != ']')
                pos++;
        }
    }
    return wrong(bad, "a block is not closed", s.length);
}

/// 「[Opus 5.5] Whether a ( is what stands before pos: a list of words, as oneof's, and no sequence.」
private bool afterParen(const(char)[] s, size_t pos) {
    while (pos > 0 && isSpace(s[pos - 1])) pos--;
    return pos > 0 && s[pos - 1] == '(';
}

/// 「[Opus 5.5] Past the ] that closes the list here.」
bool skipList(const(char)[] s, ref size_t pos, ref Bad bad) {
    const open = pos;
    pos++;
    while (pos < s.length && s[pos] != ']' && s[pos] != '}') {
        if (s[pos] == '"' || s[pos] == '`') {
            if (!skipQuoted(s, pos, bad)) return false;
        } else
            pos++;
    }
    if (pos >= s.length || s[pos] == '}') return wrong(bad, "a list is not closed", open);
    pos++;
    return true;
}

/// 「[Opus 5.5] One value as it is written: where its text is, and whether it is a list instead.」
struct Value {
    size_t from, to;
    bool list;
}

bool value(const(char)[] s, ref size_t pos, ref Value v, ref Bad bad) {
    skipSpace(s, pos);
    v = Value.init;
    if (pos >= s.length) return wrong(bad, "a field has no value", pos);
    if (s[pos] == '"' || s[pos] == '`') {
        v.from = pos + 1;
        if (!skipQuoted(s, pos, bad)) return false;
        v.to = pos - 1;
        return true;
    }
    if (s[pos] == '[') {
        // 「[Opus 5.5] A list's text is from its [ to past its ], for a reader that keeps its items.」
        v.list = true;
        v.from = pos;
        if (!skipList(s, pos, bad)) return false;
        v.to = pos;
        return true;
    }
    v.from = pos;
    pos = v.to = bareEnd(s, pos);
    return v.to > v.from || wrong(bad, "a field has no value", pos);
}

/// 「[Opus 5.5] The items of the list value v, quoted or bare, in the order written. False where」
/// 「[Opus 5.5] there are more than into holds.」
bool items(S)(S s, Value v, const(char)[][] into, ref size_t n, ref Bad bad) {
    n = 0;
    size_t pos = v.from + 1;
    const end = v.to - 1;
    while (pos < end) {
        const c = s[pos];
        if (isSpace(c) || c == ',') {
            pos++;
            continue;
        }
        if (n >= into.length) return wrong(bad, "a list holds more than is kept", pos);
        if (c == '"' || c == '`') {
            const from = pos + 1;
            if (!skipQuoted(s, pos, bad)) return false;
            into[n++] = s[from .. pos - 1];
            continue;
        }
        const from = pos;
        while (pos < end && !isSpace(s[pos]) && s[pos] != ',') pos++;
        into[n++] = s[from .. pos];
    }
    return true;
}

/// 「[Opus 5.6] Whether an include stands here: a word and a value, with no colon and no block.」
bool atInclude(const(char)[] s, size_t pos) {
    return s[pos .. wordEnd(s, pos)] == "include";
}

/// 「[Opus 5.5] A field with its value, or a block up to just past its {. A block's name is bare」
/// 「[Opus 5.5] or quoted, service "devkq" as service devkq, and a list follows its word with or」
/// 「[Opus 5.5] without a colon, follows ["k-stack"] as follows: ["k-stack"].」
/// 「[Opus 5.6] An eval says its command between its name and its {: val is the command, and field is false.」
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
    if (st.word == "eval" && pos < s.length && (s[pos] == '"' || s[pos] == '`')) {
        if (!value(s, pos, st.val, bad)) return false;
        skipSpace(s, pos);
    }
    if (pos >= s.length) return wrong(bad, "a block is not opened", at);
    if (s[pos] != '{') return wrong(bad, "a field has no colon", at);
    pos++;
    return true;
}

/// 「[Opus 5.5] A number of seconds, minutes or hours, as 30s, 5m or 1h, in seconds; -1 for anything else.」
int seconds(const(char)[] s) {
    if (s.length < 2) return -1;
    int n;
    foreach (c; s[0 .. $ - 1]) {
        if (c < '0' || c > '9') return -1;
        n = n * 10 + (c - '0');
    }
    switch (s[$ - 1]) {
        case 's': return n;
        case 'm': return n * 60;
        case 'h': return n * 3600;
        default: return -1;
    }
}

/// 「[Opus 5.5] A whole percentage, as 0%, 5% or 100%; -1 for anything else.」
int percent(const(char)[] s) {
    if (s.length < 2 || s.length > 4 || s[$ - 1] != '%') return -1;
    int n;
    foreach (c; s[0 .. $ - 1]) {
        if (c < '0' || c > '9') return -1;
        n = n * 10 + (c - '0');
    }
    return n <= 100 ? n : -1;
}

/// 「[Opus 5.5] "control.rw" is its word and its mode; a word with no dot has no mode.」
const(char)[] baseOf(return scope const(char)[] word) {
    foreach (i, c; word) if (c == '.') return word[0 .. i];
    return word;
}

/// 「[Opus 5.5] The digits a value begins with, as the number they are.」
int number(const(char)[] s) {
    int n;
    size_t i;
    const neg = s.length > 0 && s[0] == '-';
    if (neg) i++;
    for (; i < s.length && s[i] >= '0' && s[i] <= '9'; i++) n = n * 10 + (s[i] - '0');
    return neg ? -n : n;
}
