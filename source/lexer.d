module lexer;

// 「[Opus 5.5] pbt.read as a build reads with it: what is wrong stops the build.」
import pbt.read : Bad, bareEnd, number, skipQuoted, skipSpace, wordEnd;
static import pbt.read;

void skipWS(ref string s, ref size_t pos) { skipSpace(s, pos); }

void skipLine(ref string s, ref size_t pos) { pbt.read.skipLine(s, pos); }

void expect(ref string s, ref size_t pos, char ch) {
    assert(pos < s.length && s[pos] == ch);
    pos++;
}

// Split "control.rw" into ("control", "rw"). No dot returns (word, "").
struct WordMode { string base; string mode; }
WordMode splitMode(string word) {
    foreach (i; 0 .. word.length) {
        if (word[i] == '.') return WordMode(word[0 .. i], word[i + 1 .. $]);
    }
    return WordMode(word, "");
}

string readWord(ref string s, ref size_t pos) {
    auto start = pos;
    pos = wordEnd(s, pos);
    assert(pos > start);
    return s[start .. pos];
}

// 「[Opus 5.5] Past the colon after a field's word; a list may stand in its place, follows」
// 「[Opus 5.5] ["k-stack"] as follows: ["k-stack"], as pbt.common's statement reads it.」
void colon(ref string s, ref size_t pos) {
    if (pos < s.length && s[pos] == '[') return;
    expect(s, pos, ':');
}

// 「[Opus 5.5] A block's name, bare or quoted, as pbt.common's statement reads it; null where」
// 「[Opus 5.5] no name stands.」
string readName(ref string s, ref size_t pos) {
    if (pos < s.length && s[pos] == '"') return readValue(s, pos);
    if (pbt.read.isNameStart(s, pos)) return readWord(s, pos);
    return null;
}

string readValue(ref string s, ref size_t pos) {
    auto start = pos;
    if (pos < s.length && (s[pos] == '"' || s[pos] == '`')) {
        Bad bad;
        const closed = skipQuoted(s, pos, bad);
        assert(closed);
        return s[start + 1 .. pos - 1];
    }
    if (pos < s.length && s[pos] == '[') {
        pos++; // consume '['
        return null; // signal list to caller
    }
    // Unquoted value (true, false, integer)
    pos = bareEnd(s, pos);
    return s[start .. pos];
}

int parseInt(string s) { return number(s); }
