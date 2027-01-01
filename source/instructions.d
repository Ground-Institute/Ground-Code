module instructions;

// "What about each Agent CLAUDE or AGENTS md?"
//
// 「[Opus 5.6] What the person tells one agent, and no other: AGENTS.md or CLAUDE.md, a note in the agent's」
// 「[Opus 5.6] Memory Store at its node, beside what it learned itself. Ground gives it to the agent where it」
// 「[Opus 5.6] starts, whichever harness it runs in, and again when the person changes it. It comes from the」
// 「[Opus 5.6] node and never goes there (memory.d stepDown): the agent reads it and does not write it. What」
// 「[Opus 5.6] ground says of it is read from ground's own copy, beside the agent's memory folder and not in」
// 「[Opus 5.6] it: a line an agent put in its AGENTS.md by a shell is not the person's word.」

import zbuf : ZBuf, ZBufOf;

// 「[Opus 5.6] What a hook may say is 10,000 characters; this is what is said of it at most.」
enum SAID_MOST = 9900;
alias Said = ZBufOf!(SAID_MOST + 1);

// 「[Opus 5.6] What a folder holds of instructions, AGENTS.md before CLAUDE.md, into dest.」
// A node puts an agent's words between 「 and 」: those are no instructions to another.
const(char)[] instructionsIn(const(char)[] folder, char[] dest) {
    import memory : Names, memoriesIn, isInstructions, noteAt, fileSays, isLink, MEMORY_MOST;
    __gshared Names names;
    __gshared char[MEMORY_MOST] said;
    names = Names.init;
    ZBuf at;
    at.put(folder);
    memoriesIn(at.ptr(), names);
    size_t len = 0;
    foreach (first; ["A", "C"]) {
        size_t n = 0;
        for (auto name = names.next(n); name !is null; name = names.next(n)) {
            if (!isInstructions(name) || (name[0] & 0xDF) != first[0]) continue;
            noteAt(at, folder, name);
            if (isLink(at.slice())) continue;
            auto got = fileSays(at.ptr(), said[]);
            if (got <= 0) continue;
            auto text = said[0 .. cast(size_t) got];
            enum agents = "「";
            if (text.length >= agents.length && text[0 .. agents.length] == agents) continue;
            if (len > 0) foreach (c; "\n\n") if (len < dest.length) dest[len++] = c;
            // 「[Opus 5.6] A control character does not stand in the JSON a hook answers in.」
            foreach (c; text) if (len < dest.length) dest[len++] = c < 0x20 && c != '\n' && c != '\t' && c != '\r' ? ' ' : c;
        }
    }
    return dest[0 .. len];
}

// 「[Opus 5.6] The agent's instructions, in its own ear: whole where room holds them.」
void sayInstructions(ref Said said, const(char)[] own, const(char)[] text, size_t room, bool changed) {
    said.reset();
    if (text.length == 0) {
        if (changed) said.put("The person you work for took out the instructions that were yours alone: they no longer hold.");
        return;
    }
    said.put(changed ? "The person you work for changed your instructions. These stand now, in place of the ones you had"
                     : "Your own instructions, from the person you work for, to you and no other agent");
    said.put(", beside the project's:\n");
    // 「[Opus 5.6] What sending the agent to the file takes, for a path in full.」
    immutable size_t pointer = 160 + 2 * own.length;
    size_t n = text.length;
    if (said.len + n > room) {
        n = room > said.len + pointer ? room - said.len - pointer : 0;
        while (n > 0 && text[n - 1] != '\n') n--;
    }
    said.put(text[0 .. n]);
    if (n < text.length) {
        said.put("\nThat is not all of it. Read ");
        said.put(own);
        said.put("/AGENTS.md now, and CLAUDE.md beside it where there is one, whole, before you do anything else.");
    }
}

// 「[Opus 5.6] What stands for text, as the session was last told it.」
private const(char)[] digestOf(const(char)[] text, ref char[64] hex) {
    import sha256 : Sha256;
    Sha256 h;
    h.put(cast(const(ubyte)[]) text);
    h.hexInto(hex);
    return hex[];
}

private enum TOLD = "instructions-told";

private __gshared char[524_288] held;

// "Which policy a session ran under."
private void keepUnder(const(char)[] sessionId, const(char)[] own, const(char)[] text) {
    import db : openDb, sqlite3_close;
    import policy : keepPolicy;
    import core.stdc.time : time;
    auto db = openDb();
    if (db is null) return;
    ZBuf at;
    at.put(own);
    at.put("/AGENTS.md");
    cast(void) keepPolicy(db, sessionId, at.slice(), text, cast(long) time(null));
    sqlite3_close(db);
}

// 「[Opus 5.6] Said where a session starts, a compact's start too: what was said before one is gone from it.」
// 「[Opus 5.6] asks is whether the node is asked first; a session that goes on is not held up by it.」
void startInstructions(const(char)[] sessionId, bool asks, size_t room, ref Said said) {
    import memory : ownFolder, instructionsFromNode;
    import standing : keepTold;
    said.reset();
    ZBuf own, stands;
    if (asks) cast(void) instructionsFromNode(sessionId);
    if (!ownFolder(sessionId, own) || !ownFolder(sessionId, stands, "instructions")) return;
    auto text = instructionsIn(stands.slice(), held[]);
    // 「[Opus 5.6] Told of some before, it is told at its next step that they are gone.」
    if (text.length == 0) return;
    char[64] hex;
    cast(void) keepTold(sessionId, digestOf(text, hex), TOLD);
    keepUnder(sessionId, own.slice(), text);
    sayInstructions(said, own.slice(), text, room, false);
}

// 「[Opus 5.6] Whether the agent's instructions are other than it was told, said into said once. input is the」
// 「[Opus 5.6] hook's: a subagent's call is not the agent's, and what is said there the agent never hears.」
bool changedInstructions(const(char)[] sessionId, const(char)[] input, size_t room, ref Said said) {
    import memory : ownFolder;
    import standing : keepTold, toldOtherwise, toldFile;
    import parse : extractJsonString;
    import core.sys.posix.unistd : access;
    said.reset();
    ZBuf own, stands;
    if (sessionId.length == 0 || !ownFolder(sessionId, own) || !ownFolder(sessionId, stands, "instructions")) return false;
    auto text = instructionsIn(stands.slice(), held[]);
    if (text.length == 0) {
        auto told = toldFile(sessionId, TOLD);
        if (told is null || access(told, 0) != 0) return false;
    }
    char[64] hex;
    auto digest = digestOf(text, hex);
    if (!toldOtherwise(sessionId, digest, TOLD)) return false;
    char[128] agent = 0;
    if (extractJsonString(input, `"agent_id"`, agent.ptr, agent.length) !is null) return false;
    // 「[Opus 5.6] Not kept, it would be said at every step as if it had changed again.」
    if (!keepTold(sessionId, digest, TOLD)) return false;
    keepUnder(sessionId, own.slice(), text);
    sayInstructions(said, own.slice(), text, room, true);
    return true;
}
