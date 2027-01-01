module memory_test;

// "I OPEN MY OBSIDIAN, I SEE LIVE STATE OF AGENT MEMORY"
// "I CAN EDIT IT, IT GOES TO QNTX, IT GOES TO AGENT MEMORY"
// "AND AGENT MEMORIES COME BACK VIA QNTX TO THE VAULT AS WELL"

version (Posix):

import memory;
import zbuf : ZBuf;

// 「[Fable 5.2] Where one memory goes, by how it stands on each side and how ground kept it.」
unittest {
    // 「[Fable 5.2] Nothing changed on either side.」
    assert(carried(true, "a", true, "a", true, "a", true, "a") == Carry.none);
    // 「[Fable 5.2] The session wrote one the node has not seen.」
    assert(carried(true, "a", false, null, false, null, false, null) == Carry.toNode);
    // 「[Fable 5.2] The session wrote on.」
    assert(carried(true, "b", true, "a", true, "a", true, "a") == Carry.toNode);
    // 「[Fable 5.2] The session let one go.」
    assert(carried(false, null, true, "a", true, "a", true, "a") == Carry.toNode);
    // 「[Fable 5.2] The person edited it in the vault.」
    assert(carried(true, "a", true, "a", true, "b", true, "a") == Carry.toHarness);
    // 「[Fable 5.2] The person wrote one the session never had.」
    assert(carried(false, null, false, null, true, "a", false, null) == Carry.toHarness);
    // 「[Fable 5.2] The person deleted it.」
    assert(carried(true, "a", true, "a", false, null, true, "a") == Carry.toHarness);
    // 「[Fable 5.2] Written on both since ground kept it: the person's stands.」
    assert(carried(true, "the session's", true, "a", true, "the person's", true, "a") == Carry.toHarness);
    // 「[Fable 5.2] The node keeps an agent's words in the agent's quotation: what the」
    // 「[Fable 5.2] session wrote and what the node keeps of it differ, and nothing moves.」
    assert(carried(true, "a", true, "a", true, "「[Alder] a」", true, "「[Alder] a」") == Carry.none);
}

// 「[Fable 5.2] A name with a space or a slash in it is one segment of an address.」
unittest {
    ZBuf url;
    putSegment(url, "Ada Lovelace");
    assert(url.slice() == "Ada%20Lovelace", url.slice());
    url.reset();
    putSegment(url, "feedback_a-b.c");
    assert(url.slice() == "feedback_a-b.c", url.slice());
    assert(!aMemoryName("../key") && !aMemoryName(".obsidian") && !aMemoryName("") && !aMemoryName("a/b"));
    assert(aMemoryName("the pond"));
}

// 「[Fable 5.2] What a node's list answers with: each memory's name, and when it was written.」
unittest {
    enum answer = `{"store":"Alder","memories":[{"store":"Alder","name":"MEMORY","text":"","modified":"2026-11-13T06:00:00Z"},{"store":"Alder","name":"the pond","text":"","modified":"2026-11-13T06:00:05Z"}]}`;
    __gshared Names names, written;
    names = Names.init;
    written = Names.init;
    assert(listed(answer, names, written) == 2);
    size_t n = 0, w = 0;
    assert(names.next(n) == "MEMORY");
    assert(written.next(w) == "2026-11-13T06:00:00Z");
    assert(names.next(n) == "the pond");
    assert(written.next(w) == "2026-11-13T06:00:05Z");
    assert(names.next(n) is null);

    // 「[Fable 5.2] A store with no memory answers none.」
    names = Names.init;
    written = Names.init;
    assert(listed(`{"store":"Alder","memories":[]}`, names, written) == 0);
}

// 「[Fable 5.2] One memory through its whole life, with a stand-in for the node: the session」
// 「[Fable 5.2] writes it, the person edits it at the node, the person deletes it.」
unittest {
    import core.stdc.stdio : snprintf, fopen, fputs, fclose;
    import core.sys.posix.unistd : getpid;

    char[256] top = 0;
    auto tn = snprintf(top.ptr, top.length, "/tmp/ground-memory-%d", getpid());
    ZBuf harness, heldHarness, heldNode, path;
    harness.put(top[0 .. tn]); harness.put("/harness");
    heldHarness.put(top[0 .. tn]); heldHarness.put("/held/harness");
    heldNode.put(top[0 .. tn]); heldNode.put("/held/node");

    __gshared char[4096] said;
    const(char)[] onDisk(const(char)[] folder) {
        path.reset();
        path.put(folder);
        path.put("/frost.md");
        auto len = fileSays(path.ptr(), said[]);
        return len < 0 ? null : said[0 .. cast(size_t) len];
    }

    // 「[Fable 5.2] The node, standing in: what it holds of the memory, and what it was sent.」
    __gshared bool nodeHolds;
    __gshared char[256] nodeSays;
    __gshared size_t nodeLen;
    nodeHolds = false;
    nodeLen = 0;
    bool toNode(bool says, const(char)[] text, ref const(char)[] kept, ref const(char)[] at) {
        nodeHolds = says;
        nodeLen = 0;
        if (says) {
            // 「[Fable 5.2] It stands what an agent wrote in the agent's own quotation.」
            enum opens = "「[Alder] ", closes = "」";
            foreach (c; opens) nodeSays[nodeLen++] = c;
            foreach (c; text) nodeSays[nodeLen++] = c;
            foreach (c; closes) nodeSays[nodeLen++] = c;
            kept = nodeSays[0 .. nodeLen];
            at = "2026-11-13T06:00:00Z";
        }
        return true;
    }

    // 「[Fable 5.2] The session writes a memory: it goes to the node.」
    path.put(harness.slice()); path.put("/frost.md");
    assert(fileIs(path, true, "Cover the beds."));
    auto did = inStep(harness.slice(), heldHarness.slice(), heldNode.slice(), "frost", false, null, null, &toNode);
    assert(did == Carry.toNode);
    assert(nodeHolds && nodeSays[0 .. nodeLen] == "「[Alder] Cover the beds.」", nodeSays[0 .. nodeLen]);
    assert(onDisk(harness.slice()) == "Cover the beds.", "what the session wrote was changed under it");

    // 「[Fable 5.2] In step: a second pass moves nothing.」
    did = inStep(harness.slice(), heldHarness.slice(), heldNode.slice(), "frost", true, nodeSays[0 .. nodeLen], "2026-11-13T06:00:00Z", &toNode);
    assert(did == Carry.none);

    // 「[Fable 5.2] The person edits it in the vault: it is the session's memory.」
    did = inStep(harness.slice(), heldHarness.slice(), heldNode.slice(), "frost", true, "Never cover the beds.", "2026-11-13T06:10:00Z", &toNode);
    assert(did == Carry.toHarness);
    assert(onDisk(harness.slice()) == "Never cover the beds.", onDisk(harness.slice()));

    // 「[Fable 5.2] The person deletes it: the session holds it no more.」
    did = inStep(harness.slice(), heldHarness.slice(), heldNode.slice(), "frost", false, null, null, &toNode);
    assert(did == Carry.toHarness);
    assert(onDisk(harness.slice()) is null, "a memory the person deleted is still the session's");
    assert(onDisk(heldHarness.slice()) is null && onDisk(heldNode.slice()) is null);

    // 「[Fable 5.2] A node that did not take what the session wrote: nothing is kept as」
    // 「[Fable 5.2] carried, so it is carried again.」
    path.reset();
    path.put(harness.slice()); path.put("/frost.md");
    assert(fileIs(path, true, "Again."));
    bool refuses(bool says, const(char)[] text, ref const(char)[] kept, ref const(char)[] at) { return false; }
    did = inStep(harness.slice(), heldHarness.slice(), heldNode.slice(), "frost", false, null, null, &refuses);
    assert(did == Carry.none);
    assert(onDisk(heldHarness.slice()) is null, "what the node refused was kept as carried");
    did = inStep(harness.slice(), heldHarness.slice(), heldNode.slice(), "frost", false, null, null, &toNode);
    assert(did == Carry.toNode);
}

// "each agent should have their own memories, and not necessarily a collective memory."
// 「[Opus 5.6] Two agents of one project, one of them in a worktree: each has the memories it wrote, and no other's.」
unittest {
    import core.stdc.stdio : snprintf;
    import core.sys.posix.unistd : getpid;
    char[256] topBuf = 0;
    auto tn = snprintf(topBuf.ptr, topBuf.length, "/tmp/ground-memory-own-%d", getpid());
    auto top = topBuf[0 .. tn];
    void put(const(char)[] at, const(char)[] said) {
        ZBuf path;
        path.put(top);
        path.put(at);
        assert(fileIs(path, true, said));
    }
    enum SHARED = "/claude/projects/-home-ada-garden/memory/";
    put(SHARED ~ "pond.md", "---\nname: pond\nmetadata:\n  originSessionId: s-1\n---\nThe pond is deep.\n");
    put(SHARED ~ "frost.md", "---\nname: frost\nmetadata:\n  originSessionId: s-2\n---\nFrost comes late.\n");
    put(SHARED ~ "old.md", "The gate sticks. originSessionId: s-1 stands here in the words, and not at the top.\n");
    put(SHARED ~ "MEMORY.md", "- [Pond](pond.md) — how deep\n- [Frost](frost.md) — when\n- [Old](old.md) — the gate\n");

    ZBuf config, one, two;
    config.put(top); config.put("/claude");
    one.put(top); one.put("/sessions/s-1/memory");
    two.put(top); two.put("/sessions/s-2/memory");
    assert(makeOwn(config.slice(), "s-1", one.slice()));
    assert(makeOwn(config.slice(), "s-2", two.slice()));

    const(char)[] own(ref ZBuf folder, const(char)[] name) {
        __gshared char[4096] buf;
        ZBuf path;
        path.put(folder.slice()); path.put("/"); path.put(name);
        auto n = fileSays(path.ptr(), buf[]);
        return n < 0 ? null : buf[0 .. cast(size_t) n];
    }
    assert(own(one, "pond.md") !is null, "an agent was not given the memory it wrote");
    assert(own(one, "frost.md") is null, "an agent was given another's memory");
    assert(own(one, "old.md") is null, "a memory no agent is named in was given to one");
    assert(own(one, "MEMORY.md") == "- [Pond](pond.md) — how deep\n", own(one, "MEMORY.md"));
    assert(own(two, "frost.md") !is null && own(two, "pond.md") is null);
    assert(own(two, "MEMORY.md") == "- [Frost](frost.md) — when\n");

    // 「[Opus 5.6] Made once: what the agent let go since does not come back.」
    ZBuf gone;
    gone.put(one.slice()); gone.put("/pond.md");
    assert(fileIs(gone, false, null));
    assert(makeOwn(config.slice(), "s-1", one.slice()));
    assert(own(one, "pond.md") is null, "a memory the agent let go came back from the project's folder");

    // 「[Opus 5.6] What is the project's stays where it is.」
    ZBuf shared_;
    shared_.put(top); shared_.put("/claude/projects/-home-ada-garden/memory");
    assert(own(shared_, "pond.md") !is null);

    // 「[Opus 5.6] An agent that wrote nothing yet starts with a folder, and nothing in it.」
    ZBuf three;
    three.put(top); three.put("/sessions/s-3/memory");
    assert(makeOwn(config.slice(), "s-3", three.slice()));
    assert(own(three, "MEMORY.md") is null);
}

// 「[Opus 5.6] Where a file tool's path stands: in the agent's own memory, in a project's, or in neither.」
unittest {
    enum config = "/home/ada/.claude";
    enum own = "/home/ada/.qntx/sessions/s-1/memory";
    assert(whoseMemory("/home/ada/.qntx/sessions/s-1/memory/pond.md", config, own) == Whose.own);
    assert(whoseMemory("/home/ada/.qntx/sessions/s-1/memory/MEMORY.md", config, own) == Whose.own);
    assert(whoseMemory("/home/ada/.claude/projects/-home-ada-garden/memory/pond.md", config, own) == Whose.project);
    assert(whoseMemory("/home/ada/.claude/projects/-home-ada-garden/memory/team/pond.md", config, own) == Whose.project);

    // 「[Opus 5.6] No way out of the folder, no other agent's, no key beside it, nothing that is no note.」
    assert(whoseMemory("/home/ada/.qntx/sessions/s-1/memory/../key", config, own) == Whose.none);
    assert(whoseMemory("/home/ada/.qntx/sessions/s-1/memory/../key.md", config, own) == Whose.none);
    assert(whoseMemory("/home/ada/.qntx/sessions/s-2/memory/pond.md", config, own) == Whose.none);
    assert(whoseMemory("/home/ada/.qntx/sessions/s-1/memory/run.sh", config, own) == Whose.none);
    assert(whoseMemory("/home/ada/.qntx/sessions/s-1/memory-held/pond.md", config, own) == Whose.none);
    assert(whoseMemory("/home/ada/.claude/projects/-home-ada-garden/s-1.jsonl", config, own) == Whose.none);
    assert(whoseMemory("/home/ada/garden/memory/pond.md", config, own) == Whose.none);
}

// 「[Opus 5.6] A link in the agent's folder leads out of it: what it leads to is not let through as a memory.」
unittest {
    import core.stdc.stdio : snprintf;
    import core.sys.posix.unistd : getpid, symlink;
    char[256] topBuf = 0;
    auto tn = snprintf(topBuf.ptr, topBuf.length, "/tmp/ground-memory-link-%d", getpid());
    ZBuf note, link;
    note.put(topBuf[0 .. tn]); note.put("/pond.md");
    assert(fileIs(note, true, "deep"));
    link.put(topBuf[0 .. tn]); link.put("/frost.md");
    assert(fileIs(link, false, null));
    assert(symlink("/etc/hosts", link.ptr()) == 0);
    assert(!isLink(note.slice()));
    assert(isLink(link.slice()));
    ZBuf none;
    none.put(topBuf[0 .. tn]); none.put("/not yet.md");
    assert(!isLink(none.slice()), "a note not written yet is no link");
}

// 「[Opus 5.6] An agent that takes another name has another store, and that one was never in step: nothing」
// 「[Opus 5.6] of what was is held against it, and every memory the agent has goes there.」
unittest {
    ZBuf h1, n1, h2, n2, h3, n3;
    assert(heldOf("/home/ada/.qntx/sessions/s-1/", "https://n.example", "Fia", h1, n1));
    assert(heldOf("/home/ada/.qntx/sessions/s-1/", "https://n.example", "Ada Lovelace", h2, n2));
    assert(heldOf("/home/ada/.qntx/sessions/s-1/", "https://m.example", "Fia", h3, n3));
    assert(h1.slice() != n1.slice());
    assert(h1.slice() != h2.slice() && n1.slice() != n2.slice());
    assert(h1.slice() != h3.slice() && n1.slice() != n3.slice());
}

// 「[Opus 5.6] Only Claude Code's sessions keep memory here, and where the transcript is says whose one is.」
unittest {
    enum config = "/home/ada/.claude";
    assert(claudes("/home/ada/.claude/projects/-home-ada-garden/s-1.jsonl", config));
    assert(!claudes("/home/ada/.codex/sessions/2026/12/31/rollout-s-1.jsonl", config));
    assert(!claudes(null, config));
}

// 「[Opus 5.6] What a person turned off stays off.」
unittest {
    assert(turnsOff(`{"autoMemoryEnabled": false}`));
    assert(turnsOff("{\n  \"model\": \"x\",\n  \"autoMemoryEnabled\" :false\n}"));
    assert(!turnsOff(`{"autoMemoryEnabled": true}`));
    assert(!turnsOff(`{"model": "x"}`));
}

// 「[Opus 5.6] What an agent is told where it starts: whose the folder is, and its index, within what a hook may say.」
unittest {
    import matcher : indexOf;
    __gshared SaidOfMemory said;
    said = SaidOfMemory.init;
    sayOwn(said, "/home/ada/.qntx/sessions/s-1/memory", "- [Pond](pond.md) — how deep\n");
    assert(indexOf(said.slice(), "/home/ada/.qntx/sessions/s-1/memory") >= 0);
    assert(indexOf(said.slice(), "- [Pond](pond.md) — how deep") >= 0);
    __gshared char[40_000] long_;
    long_[] = 'x';
    said = SaidOfMemory.init;
    sayOwn(said, "/m", long_[]);
    assert(!said.over, "the index was cut with nothing said of it");
    assert(said.len < 5800, "more than a hook may say");
    assert(indexOf(said.slice(), "Read /m/MEMORY.md for the rest") >= 0);
}

// "Error is the wrong category here"
// 「[Opus 5.5] A node that did not serve the memory is the node's: laye's 503 is said in why, and the」
// 「[Opus 5.5] carrying is no failure of ground's. A refusal of what was asked with is.」
unittest {
    import matcher : indexOf;
    Carried away;
    notCarried(away, "https://n/api/memory/Fia", 503, "QNTX did not answer, and laye is still here: client error (Connect)", "");
    assert(!away.ok);
    assert(away.unserved, "a 503 was not the node's");
    assert(!failedCarrying(away), "a node that is not there was said as ground's failure");
    assert(indexOf(away.why.slice(), "laye is still here") >= 0, away.why.slice());

    Carried refused;
    notCarried(refused, "https://n/api/memory/Fia", 401, `{"error":"no client"}`, "");
    assert(!refused.unserved);
    assert(failedCarrying(refused), "a refusal of what ground asked with went unsaid");
    assert(indexOf(refused.why.slice(), " answered 401") >= 0, refused.why.slice());

    Carried done;
    done.ok = true;
    assert(!failedCarrying(done));
}
