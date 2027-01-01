module memory;

// "I OPEN MY OBSIDIAN, I SEE LIVE STATE OF AGENT MEMORY"
// "I CAN EDIT IT, IT GOES TO QNTX, IT GOES TO AGENT MEMORY"
// "AND AGENT MEMORIES COME BACK VIA QNTX TO THE VAULT AS WELL"
// "Sessions on l and k,"
// "i care about these"
//
// 「[Fable 5.2] A session's memory is a folder of its own, on the machine the session」
// 「[Fable 5.2] runs on. Its node holds a Memory Store by the session's name (QNTX #1704,」
// 「[Fable 5.2] ADR-055), a folder of the person's vault. Ground carries between the two,」
// 「[Fable 5.2] and keeps each memory as it last stood on either side: what changed at the」
// 「[Fable 5.2] node goes into the harness's store, what changed in the harness goes to the」
// 「[Fable 5.2] node. Changed on both, the node's stands: it is where the person writes.」

import zbuf : ZBuf, ZBufOf;
import code.reply : Reply, putEscaped;

enum BOOK_COMMAND = q"EOS
# bring this session's memory in step with its Memory Store at its node, both ways:
ground memory
EOS";

// 「[Fable 5.2] The most one memory says, and the most a node's answer about one is.」
enum MEMORY_MOST = 262_144;
enum ANSWER_MOST = 2 * MEMORY_MOST + 4096;

// 「[Fable 5.2] What is done with one memory.」
enum Carry { none, toHarness, toNode }

// 「[Fable 5.2] Where one memory goes: by how it stands in the harness and at the node now,」
// 「[Fable 5.2] and how ground last kept it of each.」
Carry carried(bool inHarness, const(char)[] harness, bool wasInHarness, const(char)[] harnessWas,
              bool atNode, const(char)[] node, bool wasAtNode, const(char)[] nodeWas) {
    if (atNode != wasAtNode || (atNode && node != nodeWas)) return Carry.toHarness;
    if (inHarness != wasInHarness || (inHarness && harness != harnessWas)) return Carry.toNode;
    return Carry.none;
}

// 「[Fable 5.2] A name as one segment of a path in an address.」
void putSegment(ref ZBuf url, const(char)[] name) {
    enum hex = "0123456789ABCDEF";
    foreach (c; name) {
        bool plain = (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') || (c >= '0' && c <= '9')
            || c == '-' || c == '_' || c == '.' || c == '~';
        if (plain) { url.putChar(c); continue; }
        url.putChar('%');
        url.putChar(hex[(cast(ubyte) c) >> 4]);
        url.putChar(hex[(cast(ubyte) c) & 15]);
    }
}

// 「[Fable 5.2] Whether name is one memory's own: a note's name, with no path in it and」
// 「[Fable 5.2] nothing that starts with a dot.」
bool aMemoryName(const(char)[] name) {
    if (name.length == 0 || name.length > 200 || name[0] == '.') return false;
    foreach (c; name) if (c == '/' || c == '\\' || c == 0) return false;
    return true;
}

// 「[Opus 5.6] Whether a note is what the person tells the agent, and no memory of its own: AGENTS or」
// 「[Opus 5.6] CLAUDE, in any case, since a Mac's disk holds agents.md and AGENTS.md as one file.」
bool isInstructions(const(char)[] name) {
    static bool same(const(char)[] name, const(char)[] upper) {
        if (name.length != upper.length) return false;
        foreach (i, c; name) if ((c >= 'a' && c <= 'z' ? c - 32 : c) != upper[i]) return false;
        return true;
    }
    return same(name, "AGENTS") || same(name, "CLAUDE");
}

// 「[Fable 5.2] The names kept so far, one after another with a 0 between.」
struct Names {
    char[32_768] data = 0;
    size_t len;
    size_t count;

    bool has(const(char)[] name) {
        size_t at = 0;
        while (at < len) {
            size_t end = at;
            while (end < len && data[end] != 0) end++;
            if (data[at .. end] == name) return true;
            at = end + 1;
        }
        return false;
    }

    // 「[Fable 5.2] Kept whether or not it is there already. False when no room is left.」
    bool append(const(char)[] name) {
        if (len + name.length + 1 > data.length) return false;
        foreach (c; name) data[len++] = c;
        data[len++] = 0;
        count++;
        return true;
    }

    // 「[Fable 5.2] Kept once. False when no room is left.」
    bool add(const(char)[] name) {
        return has(name) || append(name);
    }

    // 「[Fable 5.2] The name that starts at `at`, which is moved past it; null at the end.」
    const(char)[] next(ref size_t at) {
        if (at >= len) return null;
        size_t end = at;
        while (end < len && data[end] != 0) end++;
        auto name = data[at .. end];
        at = end + 1;
        return name;
    }
}

// 「[Fable 5.2] The names of the memories a node's list answers with, and for each when it」
// 「[Fable 5.2] was last written there, in the same order.」
size_t listed(const(char)[] answer, ref Names names, ref Names written) {
    import matcher : indexOf;
    import parse : extractJsonString, extractJsonStringAt;
    enum memories = `"memories"`;
    auto from = indexOf(answer, memories);
    if (from < 0) return 0;
    size_t pos = cast(size_t) from + memories.length;
    size_t found = 0;
    enum key = `"name"`;
    while (pos < answer.length) {
        auto at = indexOf(answer[pos .. $], key);
        if (at < 0) break;
        char[256] nameBuf = 0;
        auto name = extractJsonStringAt(answer, cast(ptrdiff_t)(pos + cast(size_t) at), key, nameBuf.ptr, nameBuf.length);
        pos += cast(size_t) at + key.length;
        if (name is null || !aMemoryName(name) || names.has(name)) continue;
        // 「[Fable 5.2] Its stamp is in the same object: before the next name.」
        auto rest = answer[pos .. $];
        auto nextName = indexOf(rest, key);
        auto own = nextName < 0 ? rest : rest[0 .. cast(size_t) nextName];
        char[64] atBuf = 0;
        auto stamp = extractJsonString(own, `"modified"`, atBuf.ptr, atBuf.length);
        // 「[Fable 5.2] A stamp is found by its place, so a missing one is kept as none.」
        if (stamp is null || stamp.length == 0) stamp = "-";
        if (!names.append(name) || !written.append(stamp)) break;
        found++;
    }
    return found;
}

private extern(C) nothrow @nogc {
    int access(const(char)* path, int mode);
    int unlink(const(char)* path);
}

// 「[Fable 5.2] What the file at path says, into buf: its length, or -1 when it is not there」
// 「[Fable 5.2] or is more than buf holds.」
ptrdiff_t fileSays(const(char)* path, char[] buf) {
    import core.stdc.stdio : fopen, fread, fclose, fgetc, EOF;
    auto f = fopen(path, "rb");
    if (f is null) return -1;
    auto got = fread(buf.ptr, 1, buf.length, f);
    bool more = got == buf.length && fgetc(f) != EOF;
    fclose(f);
    return more ? -1 : cast(ptrdiff_t) got;
}

// 「[Fable 5.2] Every folder on the way to path is made.」
void makeFoldersTo(const(char)[] path) {
    import db : mkdir;
    char[4096] at = 0;
    if (path.length >= at.length) return;
    foreach (i, c; path) {
        if (c == '/' && i > 0) {
            at[i] = 0;
            mkdir(at.ptr, 448);
        }
        at[i] = c;
    }
}

// 「[Fable 5.2] The file at path says said, or is gone when it is to say nothing. False when」
// 「[Fable 5.2] it could not be written.」
bool fileIs(ref ZBuf path, bool says, const(char)[] said) {
    import core.stdc.stdio : fopen, fwrite, fclose;
    if (!says) {
        unlink(path.ptr());
        return true;
    }
    makeFoldersTo(path.slice());
    auto f = fopen(path.ptr(), "wb");
    if (f is null) return false;
    auto wrote = said.length == 0 ? 0 : fwrite(said.ptr, 1, said.length, f);
    return fclose(f) == 0 && wrote == said.length;
}

// 「[Fable 5.2] Where Claude Code keeps things: CLAUDE_CONFIG_DIR, or ~/.claude.」
bool configDir(ref ZBuf dir) {
    import core.stdc.stdlib : getenv;
    dir.reset();
    auto set = getenv("CLAUDE_CONFIG_DIR\0".ptr);
    size_t n = 0;
    if (set !is null) {
        while (set[n] != 0) n++;
        if (n > 0) { dir.put(set[0 .. n]); return true; }
    }
    auto home = getenv("HOME\0".ptr);
    if (home is null) return false;
    n = 0;
    while (home[n] != 0) n++;
    dir.put(home[0 .. n]);
    dir.put("/.claude");
    return true;
}

// "each agent should have their own memories, and not necessarily a collective memory."
//
// 「[Opus 5.6] Claude Code keeps one memory folder for a repository, for every session in it and in its」
// 「[Opus 5.6] worktrees. An agent's own stands beside its key, ~/.qntx/sessions/<session id>/memory: it is」
// 「[Opus 5.6] told of it where it starts, its file tools are let through to it, and a write to a project's」
// 「[Opus 5.6] folder is refused with the way to its own (ownMemoryAnswer). Its Memory Store at the node is」
// 「[Opus 5.6] in step with that folder and with no other.」

// 「[Opus 5.6] The agent's own memory folder, by its key's place. False when it has neither.」
// 「[Opus 5.6] what names another beside it: instructions is ground's own copy of what the person tells the agent.」
bool ownFolder(const(char)[] sessionId, ref ZBuf folder, const(char)[] what = "memory") {
    import naming : sessionKeyFile;
    folder.reset();
    auto keyAt = sessionKeyFile(sessionId);
    if (keyAt is null) return false;
    size_t n = 0;
    while (keyAt[n] != 0) n++;
    folder.put(keyAt[0 .. n - 3]);
    folder.put(what);
    return !folder.over;
}

// 「[Opus 5.6] Whether said begins with frontmatter that names sessionId as the session that wrote it:」
// 「[Opus 5.6] Claude Code writes originSessionId into each memory it is asked to keep.」
bool writtenBy(const(char)[] said, const(char)[] sessionId) {
    import matcher : indexOf;
    if (said.length < 4 || said[0 .. 4] != "---\n") return false;
    auto end = indexOf(said[4 .. $], "\n---");
    if (end < 0) return false;
    auto top = said[4 .. 4 + cast(size_t) end];
    enum key = "originSessionId:";
    auto at = indexOf(top, key);
    if (at < 0) return false;
    auto rest = top[cast(size_t) at + key.length .. $];
    while (rest.length > 0 && (rest[0] == ' ' || rest[0] == '"')) rest = rest[1 .. $];
    size_t n = 0;
    while (n < rest.length && rest[n] != '\n' && rest[n] != '"' && rest[n] != ' ' && rest[n] != '\r') n++;
    return sessionId.length > 0 && rest[0 .. n] == sessionId;
}

// 「[Opus 5.6] The agent's own folder, made once. The memories it wrote into a project's folder before it」
// 「[Opus 5.6] had one come with it, and their lines of the index; they stay in the project's too.」
bool makeOwn(const(char)[] config, const(char)[] sessionId, const(char)[] own) {
    import core.sys.posix.dirent : opendir, readdir, closedir;
    import core.stdc.stdio : fopen, fwrite, fclose;
    import matcher : indexOf;
    __gshared char[MEMORY_MOST] said;
    __gshared Names mine, there;

    ZBuf at;
    at.put(own);
    if (access(at.ptr(), 0) == 0) return true;
    at.put("/");
    makeFoldersTo(at.slice());
    if (access(at.ptr(), 0) != 0) return false;

    ZBuf projects;
    projects.put(config);
    projects.put("/projects");
    auto dir = opendir(projects.ptr());
    if (dir is null) return true;
    scope (exit) closedir(dir);
    for (auto e = readdir(dir); e !is null; e = readdir(dir)) {
        size_t len;
        while (e.d_name[len] != 0) len++;
        if (len == 0 || e.d_name[0] == '.') continue;
        ZBuf folder, from, to;
        folder.put(projects.slice());
        folder.put("/");
        folder.put(e.d_name[0 .. len]);
        folder.put("/memory");
        mine = Names.init;
        there = Names.init;
        memoriesIn(folder.ptr(), there);
        size_t n = 0;
        for (auto name = there.next(n); name !is null; name = there.next(n)) {
            noteAt(from, folder.slice(), name);
            auto got = fileSays(from.ptr(), said[]);
            if (got < 0 || isInstructions(name) || !writtenBy(said[0 .. cast(size_t) got], sessionId)) continue;
            noteAt(to, own, name);
            if (fileIs(to, true, said[0 .. cast(size_t) got])) mine.add(name);
        }
        if (mine.count == 0) continue;

        noteAt(from, folder.slice(), "MEMORY");
        auto got = fileSays(from.ptr(), said[]);
        if (got < 0) continue;
        noteAt(to, own, "MEMORY");
        auto index = fopen(to.ptr(), "ab");
        if (index is null) continue;
        auto rest = said[0 .. cast(size_t) got];
        while (rest.length > 0) {
            auto nl = indexOf(rest, "\n");
            auto line = nl < 0 ? rest : rest[0 .. cast(size_t) nl + 1];
            rest = rest[line.length .. $];
            size_t m = 0;
            for (auto name = mine.next(m); name !is null; name = mine.next(m)) {
                ZBuf link;
                link.put("(");
                link.put(name);
                link.put(".md)");
                if (indexOf(line, link.slice()) < 0) continue;
                fwrite(line.ptr, 1, line.length, index);
                break;
            }
        }
        fclose(index);
    }
    return true;
}

// 「[Opus 5.6] Whose memory a file tool's path is in.」
enum Whose { none, own, project }

// 「[Opus 5.6] The agent's own only for a note directly in its folder: nothing beside it, and no way out.」
Whose whoseMemory(const(char)[] path, const(char)[] config, const(char)[] own) {
    import matcher : indexOf;
    if (own.length > 0 && path.length > own.length + 4 && path[0 .. own.length] == own && path[own.length] == '/'
            && path[$ - 3 .. $] == ".md" && aMemoryName(path[own.length + 1 .. $ - 3]))
        return Whose.own;
    enum projects = "/projects/";
    if (config.length == 0 || path.length <= config.length + projects.length || path[0 .. config.length] != config
            || path[config.length .. config.length + projects.length] != projects) return Whose.none;
    auto rest = path[config.length + projects.length .. $];
    auto slash = indexOf(rest, "/");
    enum memory = "/memory/";
    if (slash <= 0) return Whose.none;
    rest = rest[cast(size_t) slash .. $];
    return rest.length > memory.length && rest[0 .. memory.length] == memory ? Whose.project : Whose.none;
}

// 「[Opus 5.6] Whether what stands at path is a link, which leads to a file that is no memory.」
bool isLink(const(char)[] path) {
    import core.sys.posix.sys.stat : lstat, stat_t, S_IFMT, S_IFLNK;
    ZBuf at;
    at.put(path);
    stat_t st;
    return lstat(at.ptr(), &st) == 0 && (st.st_mode & S_IFMT) == S_IFLNK;
}

// 「[Opus 5.6] Whether a settings file turns Claude Code's memory off.」
bool turnsOff(const(char)[] settings) {
    import matcher : indexOf;
    enum key = `"autoMemoryEnabled"`;
    auto at = indexOf(settings, key);
    if (at < 0) return false;
    auto rest = settings[cast(size_t) at + key.length .. $];
    while (rest.length > 0 && (rest[0] == ' ' || rest[0] == '\n' || rest[0] == '\t' || rest[0] == '\r' || rest[0] == ':')) rest = rest[1 .. $];
    return rest.length >= 5 && rest[0 .. 5] == "false";
}

// 「[Opus 5.6] Whether the person turned memory off, for a session at work in cwd: by the variable, or in」
// 「[Opus 5.6] a settings file of theirs or of the project's.」
bool memoryOff(const(char)[] config, const(char)[] cwd) {
    import core.stdc.stdlib : getenv;
    auto off = getenv("CLAUDE_CODE_DISABLE_AUTO_MEMORY\0".ptr);
    if (off !is null && (off[0] == '1' || off[0] == 't' || off[0] == 'T')) return true;
    __gshared char[MEMORY_MOST] said;
    bool inFile(const(char)[] folder, const(char)[] name) {
        ZBuf at;
        at.put(folder);
        at.put(name);
        auto n = fileSays(at.ptr(), said[]);
        return n > 0 && turnsOff(said[0 .. cast(size_t) n]);
    }
    return inFile(config, "/settings.json") || inFile(cwd, "/.claude/settings.json")
        || inFile(cwd, "/.claude/settings.local.json");
}

// 「[Opus 5.6] What an agent is told of its memory where it starts. Claude Code shows a hook's words up to」
// 「[Opus 5.6] 10,000 characters and puts the whole of more in a file: this is what a full ZBuf leaves of them.」
alias SaidOfMemory = ZBufOf!5800;
// 「[Opus 5.6] What is said around the index, and kept for it where the agent's instructions come first.」
enum AROUND_INDEX = 1200;

void sayOwn(ref SaidOfMemory said, const(char)[] own, const(char)[] index, size_t room = SaidOfMemory.data.length) {
    said.put("Your memory is your own, in ");
    said.put(own);
    said.put(": wherever you are told of a memory folder, it is that one. A memory is a note directly in it, and MEMORY.md is its index. "
        ~ "The project's memory folder is every agent's: read it, and write nothing there.");
    if (index.length == 0) { said.put(" You have no memories yet."); return; }
    said.put(" Your index:\n");
    size_t n = index.length;
    immutable size_t most = room > AROUND_INDEX ? room - AROUND_INDEX : 0;
    if (n > most) {
        // 「[Opus 5.6] Cut between two lines, or where a character ends.」
        n = most;
        while (n > 0 && index[n - 1] != '\n') n--;
        if (n == 0) { n = most; while (n > 0 && (index[n] & 0xC0) == 0x80) n--; }
    }
    said.put(index[0 .. n]);
    if (n < index.length) {
        said.put("\nRead ");
        said.put(own);
        said.put("/MEMORY.md for the rest.");
    }
}

// 「[Opus 5.6] Whether a session is Claude Code's, by where its transcript is: its SessionStart says nothing」
// 「[Opus 5.6] else that Codex's does not (2.1.358 sends no permission_mode there), and only it keeps memory.」
bool claudes(const(char)[] transcript, const(char)[] config) {
    enum projects = "/projects/";
    return config.length > 0 && transcript.length > config.length + projects.length
        && transcript[0 .. config.length] == config
        && transcript[config.length .. config.length + projects.length] == projects;
}

// 「[Opus 5.6] What the session starting in cwd is told of its memory; empty when it keeps none.」
void startOwn(const(char)[] sessionId, const(char)[] transcript, const(char)[] cwd, ref SaidOfMemory said,
              size_t room = SaidOfMemory.data.length) {
    said.reset();
    ZBuf config, own, at;
    if (!configDir(config) || !claudes(transcript, config.slice()) || memoryOff(config.slice(), cwd)) return;
    if (!ownFolder(sessionId, own) || !makeOwn(config.slice(), sessionId, own.slice())) return;
    __gshared char[MEMORY_MOST] index;
    noteAt(at, own.slice(), "MEMORY");
    auto n = fileSays(at.ptr(), index[]);
    // 「[Opus 5.6] A control character does not stand in the JSON a hook answers in.」
    if (n > 0) foreach (ref c; index[0 .. cast(size_t) n]) if (c < 0x20 && c != '\n' && c != '\t' && c != '\r') c = ' ';
    sayOwn(said, own.slice(), n > 0 ? index[0 .. cast(size_t) n] : null, room);
}

// 「[Opus 5.6] What a file tool is answered for a path in a memory folder: let through to the agent's own,」
// 「[Opus 5.6] refused into a project's with the way to its own in why, and otherwise nothing is said.」
enum OwnAnswer { none, allow, deny }

OwnAnswer ownMemoryAnswer(const(char)[] toolName, const(char)[] path, const(char)[] sessionId,
                          const(char)[] cwd, ref ZBuf why) {
    import matcher : indexOf;
    immutable writes = toolName == "Write" || toolName == "Edit";
    if (!writes && toolName != "Read") return OwnAnswer.none;
    if (indexOf(path, "/memory/") < 0) return OwnAnswer.none;
    ZBuf config, own;
    if (!configDir(config) || !ownFolder(sessionId, own)) return OwnAnswer.none;
    auto whose = whoseMemory(path, config.slice(), own.slice());
    if (whose == Whose.own) {
        if (isLink(own.slice()) || isLink(path)) return OwnAnswer.none;
        if (!writes || !isInstructions(path[own.len + 1 .. $ - 3])) return OwnAnswer.allow;
        why.reset();
        why.put("These are your instructions, from the person you work for, and theirs to change. "
            ~ "What you learned is a memory: write it as a note of another name, in ");
        why.put(own.slice());
        why.put(".");
        return OwnAnswer.deny;
    }
    if (whose != Whose.project || !writes || memoryOff(config.slice(), cwd)) return OwnAnswer.none;
    if (!makeOwn(config.slice(), sessionId, own.slice())) return OwnAnswer.none;
    why.reset();
    why.put("This folder is every agent's of the project. Your memory is your own, in ");
    why.put(own.slice());
    why.put(": write the memory there, and its line in MEMORY.md there.");
    return OwnAnswer.deny;
}

// 「[Fable 5.2] The memories in a folder, by name: each note directly in it.」
void memoriesIn(const(char)* folder, ref Names names) {
    import core.sys.posix.dirent : opendir, readdir, closedir;
    auto dir = opendir(folder);
    if (dir is null) return;
    scope (exit) closedir(dir);
    for (auto e = readdir(dir); e !is null; e = readdir(dir)) {
        size_t len;
        while (e.d_name[len] != 0) len++;
        if (len < 4) continue;
        auto name = e.d_name[0 .. len];
        if (name[$ - 3 .. $] != ".md") continue;
        if (!aMemoryName(name[0 .. $ - 3])) continue;
        names.add(name[0 .. $ - 3]);
    }
}

// 「[Opus 5.6] What the person tells the agent goes one way: what the node says of it stands here, whatever」
// 「[Opus 5.6] was written over it. stands is ground's own copy, and the one it speaks from (instructions.d):」
// 「[Opus 5.6] what an agent wrote into its folder is never said back to it as the person's. Whether the」
// 「[Opus 5.6] agent's folder changed.」
bool stepDown(const(char)[] harness, const(char)[] stands, const(char)[] heldNode, const(char)[] name, bool atNode,
              const(char)[] nodeSays, const(char)[] stamp) {
    __gshared char[MEMORY_MOST] here;
    ZBuf path;
    noteAt(path, heldNode, name);
    fileIs(path, atNode, nodeSays);
    noteAt(path, heldNode, name, ".at");
    fileIs(path, atNode && stamp.length > 0, stamp);
    noteAt(path, stands, name);
    fileIs(path, atNode, nodeSays);
    noteAt(path, harness, name);
    auto n = fileSays(path.ptr(), here[]);
    if (atNode ? n >= 0 && here[0 .. cast(size_t) n] == nodeSays : access(path.ptr(), 0) != 0) return false;
    return fileIs(path, atNode, nodeSays);
}

// 「[Fable 5.2] What a pass carried, and why it carried less than everything.」
struct Carried {
    size_t toHarness;
    size_t toNode;
    ZBuf why;
    bool ok;
    // 「[Fable 5.2] Nothing is this session's to carry: it holds no name, no project keeps」
    // 「[Fable 5.2] its memory, or its node keeps none. Said by `ground memory`, and no」
    // 「[Fable 5.2] failure of the carrying.」
    bool nothingToCarry;
    // "Error is the wrong category here"
    // 「[Opus 5.5] The node did not serve the ask (http.d unserved): its outage, said in why, and no」
    // 「[Opus 5.5] failure of the carrying either.」
    bool unserved;
}

// 「[Opus 5.5] notCarried is an ask of url the node answered with status, or did not answer (why):」
// 「[Opus 5.5] the carrying stops there, and says what came back.」
void notCarried(ref Carried done, const(char)[] url, int status, const(char)[] said, const(char)[] why) {
    import http : unserved;
    done.ok = false;
    done.unserved = unserved(status);
    done.why.reset();
    done.why.put(url);
    if (status > 0) {
        done.why.put(" answered ");
        done.why.putUint(status);
        done.why.put(": ");
        done.why.put(said.length > 600 ? said[0 .. 600] : said);
    } else {
        done.why.put(" was not reached: ");
        done.why.put(why);
    }
}

// "an error belongs to whoever's intention failed"
// 「[Opus 5.5] failedCarrying is a carrying that is ground's to say: not done, and neither nothing to」
// 「[Opus 5.5] carry nor a node that did not serve.」
bool failedCarrying(const ref Carried done) {
    return !done.ok && !done.nothingToCarry && !done.unserved;
}

void noteAt(ref ZBuf path, const(char)[] folder, const(char)[] name, const(char)[] ext = ".md") {
    path.reset();
    path.put(folder);
    path.put("/");
    path.put(name);
    path.put(ext);
}

// 「[Fable 5.2] One memory, brought in step between a harness's folder and what a node says」
// 「[Fable 5.2] of it, through what ground kept of each. atNode is whether the node holds」
// 「[Fable 5.2] it, and nodeSays what it says there. toNode is called for what the harness」
// 「[Fable 5.2] changed, and answers what the node keeps of it and when it wrote it; null」
// 「[Fable 5.2] when the node did not take it.」
Carry inStep(const(char)[] harness, const(char)[] heldHarness, const(char)[] heldNode, const(char)[] name,
             bool atNode, const(char)[] nodeSays, const(char)[] stamp,
             scope bool delegate(bool says, const(char)[] said, ref const(char)[] kept, ref const(char)[] at) toNode) {
    __gshared char[MEMORY_MOST] inHarnessBuf, harnessWasBuf, nodeWasBuf;
    ZBuf path, stampPath;
    noteAt(path, harness, name);
    auto hLen = fileSays(path.ptr(), inHarnessBuf[]);
    noteAt(path, heldHarness, name);
    auto hwLen = fileSays(path.ptr(), harnessWasBuf[]);
    noteAt(path, heldNode, name);
    auto nwLen = fileSays(path.ptr(), nodeWasBuf[]);
    noteAt(stampPath, heldNode, name, ".at");

    auto does = carried(hLen >= 0, hLen >= 0 ? inHarnessBuf[0 .. cast(size_t) hLen] : null,
                        hwLen >= 0, hwLen >= 0 ? harnessWasBuf[0 .. cast(size_t) hwLen] : null,
                        atNode, nodeSays,
                        nwLen >= 0, nwLen >= 0 ? nodeWasBuf[0 .. cast(size_t) nwLen] : null);
    if (does == Carry.toHarness) {
        noteAt(path, harness, name);
        bool wrote = fileIs(path, atNode, nodeSays);
        noteAt(path, heldHarness, name);
        wrote = fileIs(path, atNode, nodeSays) && wrote;
        noteAt(path, heldNode, name);
        wrote = fileIs(path, atNode, nodeSays) && wrote;
        wrote = fileIs(stampPath, atNode && stamp.length > 0, stamp) && wrote;
        return wrote ? Carry.toHarness : Carry.none;
    }
    if (does == Carry.toNode) {
        const(char)[] kept, at;
        auto said = hLen >= 0 ? inHarnessBuf[0 .. cast(size_t) hLen] : null;
        if (!toNode(hLen >= 0, said, kept, at)) return Carry.none;
        noteAt(path, heldHarness, name);
        fileIs(path, hLen >= 0, said);
        noteAt(path, heldNode, name);
        fileIs(path, hLen >= 0, kept);
        fileIs(stampPath, hLen >= 0 && at.length > 0, at);
        return Carry.toNode;
    }
    return Carry.none;
}

// 「[Opus 5.6] Where what was last in step is kept, for one store at one node. A store of another name, or at」
// 「[Opus 5.6] another node, was never in step: its being empty is no memory the person let go.」
// 「[Opus 5.6] memory-held, before this, was kept of the project's folder and is not read: against the」
// 「[Opus 5.6] agent's own, another's memory would be one this agent let go, and be forgotten at the node.」
bool heldOf(const(char)[] beside, const(char)[] node, const(char)[] store, ref ZBuf harness, ref ZBuf atNode) {
    void put(ref ZBuf to, const(char)[] side) {
        to.reset();
        to.put(beside);
        to.put("memory-in-step/");
        putSegment(to, node);
        to.put("/");
        putSegment(to, store);
        to.put(side);
    }
    put(harness, "/harness");
    put(atNode, "/node");
    return !harness.over && !atNode.over;
}

// 「[Fable 5.2] One pass: every memory of the session, brought in step with its Memory Store」
// 「[Fable 5.2] at the node. A node that keeps no memory, or a session with no name there,」
// 「[Fable 5.2] carries nothing, and says so.」
//
// 「[Fable 5.2] A node that answered it keeps no memory is not asked again by sky for」
// 「[Fable 5.2] NONE_SEC; `ground memory`, which a person or the session runs, always asks.」
enum NONE_SEC = 600;

Carried carry(const(char)[] sessionId, bool asksAnyway = false) {
    import http : httpGet, httpPostInto, ToNode;
    import nodeconfig : nodeHere;
    import naming : sessionKeyFile, keptName;
    import parse : extractJsonString;

    Carried done;
    void no(const(char)[] why) { done.why.reset(); done.why.put(why); done.nothingToCarry = true; }

    auto here = nodeHere();
    if (here.sandUrl.length == 0) { no("this ground is signed in to no node"); return done; }
    auto keyAt = sessionKeyFile(sessionId);
    if (keyAt is null) { no("this session has no key of its own"); return done; }
    char[256] nameBuf = 0;
    auto called = keptName(keyAt, here.saidAt, nameBuf[], here.sandUrl);
    if (called is null || called.length == 0) { no("this session holds no name at its node, so no Memory Store is its"); return done; }

    // 「[Opus 5.6] Made where the agent starts, or at its first write to a project's folder; a harness that」
    // 「[Opus 5.6] keeps no memory has none.」
    ZBuf harness, stands;
    cast(void) ownFolder(sessionId, stands, "instructions");
    if (!ownFolder(sessionId, harness)) { no("this session keeps no memory of its own here yet"); return done; }

    // 「[Fable 5.2] Beside the session's key: how each memory last stood in the harness, at」
    // 「[Fable 5.2] the node, and when the node said it was written.」
    size_t keyLen = 0;
    while (keyAt[keyLen] != 0) keyLen++;
    if (keyLen < 4) { no("the session's key is kept nowhere"); return done; }
    ZBuf heldHarness, heldNode;
    if (!heldOf(keyAt[0 .. keyLen - 3], here.sandUrl, called, heldHarness, heldNode)) { no("the session's key is kept at too long a path"); return done; }

    ZBuf store;
    store.put(here.sandUrl);
    store.put("/api/memory/");
    putSegment(store, called);

    // 「[Fable 5.2] When the node last answered that it keeps no memory, kept beside the key.」
    ZBuf noneAt;
    noneAt.put(keyAt[0 .. keyLen - 3]);
    noneAt.put("memory-none");
    {
        import core.stdc.time : time;
        char[24] whenBuf = 0;
        auto whenLen = fileSays(noneAt.ptr(), whenBuf[]);
        long when = 0;
        if (whenLen > 0) foreach (c; whenBuf[0 .. cast(size_t) whenLen]) if (c >= '0' && c <= '9') when = when * 10 + (c - '0');
        if (!asksAnyway && when > 0 && cast(long) time(null) - when < NONE_SEC) {
            no("its node answered that it keeps no memory, and is asked again later");
            return done;
        }
    }

    __gshared char[ANSWER_MOST] answer;
    void refused(const(char)[] url, int status, size_t len, const(char)[] why) {
        notCarried(done, url, status, answer[0 .. len], why);
    }

    auto asked = httpGet(store.slice(), ToNode(keyAt), answer[], 20);
    if (asked.status != 200) {
        refused(store.slice(), asked.status, asked.len, asked.why());
        // 「[Fable 5.2] A node that keeps no memory answers that nothing is there; one that」
        // 「[Fable 5.2] is not reached is asked again later, as that one is.」
        done.nothingToCarry = asked.status == 404 || asked.status == 0;
        if (done.nothingToCarry) {
            import core.stdc.time : time;
            ZBuf now;
            now.putUint(cast(ulong) time(null));
            fileIs(noneAt, true, now.slice());
        }
        return done;
    }
    fileIs(noneAt, false, null);

    __gshared Names atNode, writtenAt, all;
    atNode = Names.init;
    writtenAt = Names.init;
    all = Names.init;
    listed(answer[0 .. asked.len], atNode, writtenAt);
    if (access(harness.ptr(), 0) != 0) {
        // 「[Opus 5.6] Instructions the person wrote since it started make it one.」
        bool told = false;
        size_t at = 0;
        for (auto name = atNode.next(at); name !is null; name = atNode.next(at)) if (isInstructions(name)) told = true;
        ZBuf config;
        if (!told || !configDir(config) || !makeOwn(config.slice(), sessionId, harness.slice())) {
            no("this session keeps no memory of its own here yet");
            return done;
        }
    }
    {
        size_t at = 0;
        for (auto name = atNode.next(at); name !is null; name = atNode.next(at)) all.add(name);
    }
    memoriesIn(harness.ptr(), all);
    memoriesIn(heldHarness.ptr(), all);
    memoriesIn(heldNode.ptr(), all);
    memoriesIn(stands.ptr(), all);

    __gshared char[MEMORY_MOST] atNodeBuf, keptBuf;
    done.ok = true;
    size_t at = 0;
    for (auto name = all.next(at); name !is null; name = all.next(at)) {
        // 「[Fable 5.2] The node's stamp for it, by its place in the list.」
        const(char)[] stamp = null;
        bool listedAtNode = false;
        {
            size_t n = 0, s = 0;
            auto nodeName = atNode.next(n);
            auto nodeStamp = writtenAt.next(s);
            while (nodeName !is null) {
                if (nodeName == name) { listedAtNode = true; stamp = nodeStamp; break; }
                nodeName = atNode.next(n);
                nodeStamp = writtenAt.next(s);
            }
        }

        ZBuf url, path;
        url.put(store.slice());
        url.put("/");
        putSegment(url, name);

        // 「[Fable 5.2] What it says at the node: as ground kept it when the node's stamp is」
        // 「[Fable 5.2] the one kept, and asked for otherwise.」
        const(char)[] nodeSays = null;
        if (listedAtNode) {
            char[64] stampWasBuf = 0;
            noteAt(path, heldNode.slice(), name, ".at");
            auto stampWasLen = fileSays(path.ptr(), stampWasBuf[]);
            noteAt(path, heldNode.slice(), name);
            auto wasLen = fileSays(path.ptr(), atNodeBuf[]);
            bool sameStamp = stamp.length > 0 && stampWasLen > 0 && wasLen >= 0 && stamp == stampWasBuf[0 .. cast(size_t) stampWasLen];
            if (sameStamp) {
                nodeSays = atNodeBuf[0 .. cast(size_t) wasLen];
            } else {
                auto read = httpGet(url.slice(), ToNode(keyAt), answer[], 20);
                if (read.status != 200) {
                    // 「[Fable 5.2] Not read is not gone: it is left as it is, and said.」
                    refused(url.slice(), read.status, read.len, read.why());
                    continue;
                }
                auto text = extractJsonString(answer[0 .. read.len], `"text"`, atNodeBuf.ptr, atNodeBuf.length);
                nodeSays = text is null ? atNodeBuf[0 .. 0] : text;
            }
        }

        if (isInstructions(name)) {
            if (stepDown(harness.slice(), stands.slice(), heldNode.slice(), name, listedAtNode, nodeSays, stamp)) done.toHarness++;
            continue;
        }

        auto did = inStep(harness.slice(), heldHarness.slice(), heldNode.slice(), name, listedAtNode, nodeSays, stamp,
            (bool says, const(char)[] said, ref const(char)[] kept, ref const(char)[] writtenNow) {
                if (!says) {
                    ZBuf forget;
                    forget.put(url.slice());
                    forget.put("/forget");
                    auto forgot = httpPostInto(forget.slice(), "{}", ToNode(keyAt), answer[], 30);
                    // 「[Fable 5.2] Already gone there is gone.」
                    if (forgot.status != 200 && forgot.status != 404) {
                        refused(forget.slice(), forgot.status, forgot.len, forgot.why());
                        return false;
                    }
                    return true;
                }
                Reply body_;
                scope (exit) body_.dispose();
                body_.add(`{"text":"`);
                putEscaped(body_, said);
                body_.add(`"}`);
                auto wrote = httpPostInto(url.slice(), body_.slice(), ToNode(keyAt), answer[], 30);
                if (wrote.status != 200) {
                    refused(url.slice(), wrote.status, wrote.len, wrote.why());
                    return false;
                }
                // 「[Fable 5.2] What the node keeps of it is what it answered: an agent's」
                // 「[Fable 5.2] words stand in the agent's own quotation there.」
                __gshared char[64] nowBuf;
                kept = extractJsonString(answer[0 .. wrote.len], `"text"`, keptBuf.ptr, keptBuf.length);
                writtenNow = extractJsonString(answer[0 .. wrote.len], `"modified"`, nowBuf.ptr, nowBuf.length);
                return true;
            });
        if (did == Carry.toHarness) done.toHarness++;
        if (did == Carry.toNode) done.toNode++;
    }
    return done;
}

// 「[Opus 5.6] The agent's instructions, from its store at the node into its folder, for where it starts and」
// 「[Opus 5.6] where it takes a name: the sky's next pass is after its first step. False when the node was」
// 「[Opus 5.6] not heard; what was last kept of them stands then.」
enum START_SEC = 5;

bool instructionsFromNode(const(char)[] sessionId) {
    import http : httpGet, ToNode;
    import nodeconfig : nodeHere;
    import naming : sessionKeyFile, keptName;
    import parse : extractJsonString;
    auto here = nodeHere();
    auto keyAt = sessionKeyFile(sessionId);
    if (here.sandUrl.length == 0 || keyAt is null) return false;
    char[256] nameBuf = 0;
    auto called = keptName(keyAt, here.saidAt, nameBuf[], here.sandUrl);
    if (called is null || called.length == 0) return false;
    size_t keyLen = 0;
    while (keyAt[keyLen] != 0) keyLen++;
    ZBuf config, own, stands, heldHarness, heldNode, store;
    if (keyLen < 4 || !heldOf(keyAt[0 .. keyLen - 3], here.sandUrl, called, heldHarness, heldNode)) return false;
    if (!ownFolder(sessionId, own) || !ownFolder(sessionId, stands, "instructions")) return false;
    store.put(here.sandUrl);
    store.put("/api/memory/");
    putSegment(store, called);

    __gshared char[ANSWER_MOST] answer;
    __gshared char[MEMORY_MOST] says;
    __gshared Names atNode, writtenAt, inFolder;
    auto asked = httpGet(store.slice(), ToNode(keyAt), answer[], START_SEC);
    if (asked.status != 200) return false;
    atNode = Names.init;
    writtenAt = Names.init;
    inFolder = Names.init;
    listed(answer[0 .. asked.len], atNode, writtenAt);
    memoriesIn(own.ptr(), inFolder);
    memoriesIn(stands.ptr(), inFolder);
    size_t n = 0, w = 0;
    for (auto name = atNode.next(n); name !is null; name = atNode.next(n)) {
        auto stamp = writtenAt.next(w);
        if (!isInstructions(name)) continue;
        ZBuf url;
        url.put(store.slice());
        url.put("/");
        putSegment(url, name);
        auto read = httpGet(url.slice(), ToNode(keyAt), answer[], START_SEC);
        if (read.status != 200) return false;
        auto text = extractJsonString(answer[0 .. read.len], `"text"`, says.ptr, says.length);
        // 「[Opus 5.6] Its folder is made as the agent's memory is, with what it wrote before.」
        if (!configDir(config) || !makeOwn(config.slice(), sessionId, own.slice())) return false;
        cast(void) stepDown(own.slice(), stands.slice(), heldNode.slice(), name, true, text is null ? says[0 .. 0] : text, stamp);
    }
    n = 0;
    for (auto name = inFolder.next(n); name !is null; name = inFolder.next(n))
        if (isInstructions(name) && !atNode.has(name))
            cast(void) stepDown(own.slice(), stands.slice(), heldNode.slice(), name, false, null, null);
    return true;
}

// 「[Fable 5.2] ground memory: one pass for the session it is run in.」
int handleMemory(int argc, const(char)** argv) {
    import core.stdc.stdio : stderr, stdout, fputs;
    import core.stdc.stdlib : getenv;
    auto sid = getenv("CLAUDE_CODE_SESSION_ID\0".ptr);
    if (sid is null) {
        fputs("ground memory: CLAUDE_CODE_SESSION_ID is not set, so this is no session's memory\n", stderr);
        return 1;
    }
    size_t n = 0;
    while (sid[n] != 0) n++;
    auto done = carry(sid[0 .. n], true);
    __gshared ZBuf line;
    line.reset();
    if (done.why.slice().length > 0) {
        line.put("ground memory: ");
        line.put(done.why.slice());
        line.put("\n");
        fputs(line.ptr(), stderr);
        line.reset();
    }
    if (!done.ok) return 1;
    line.put("Memory is in step with the node: ");
    line.putUint(done.toNode);
    line.put(" to the node, ");
    line.putUint(done.toHarness);
    line.put(" from it.\n");
    fputs(line.ptr(), stdout);
    return 0;
}
