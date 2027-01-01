module instructions_test;

// "What about each Agent CLAUDE or AGENTS md?"

version (Posix):

import instructions;
import memory : fileIs, fileSays, isInstructions, stepDown, ownMemoryAnswer, OwnAnswer;
import matcher : indexOf;
import zbuf : ZBuf;

private void put(const(char)[] folder, const(char)[] name, const(char)[] said) {
    ZBuf at;
    at.put(folder); at.put("/"); at.put(name);
    assert(fileIs(at, said !is null, said));
}

private const(char)[] onDisk(const(char)[] folder, const(char)[] name) {
    __gshared char[4096] buf;
    ZBuf at;
    at.put(folder); at.put("/"); at.put(name);
    auto n = fileSays(at.ptr(), buf[]);
    return n < 0 ? null : buf[0 .. cast(size_t) n];
}

private const(char)[] tmp(ref ZBuf at, const(char)[] what) {
    import core.sys.posix.unistd : getpid;
    at.reset();
    at.put("/tmp/ground-instructions-");
    at.put(what);
    at.put("-");
    at.putUint(cast(ulong) getpid());
    return at.slice();
}

unittest {
    assert(isInstructions("AGENTS") && isInstructions("CLAUDE"));
    // 「[Opus 5.6] A Mac's disk holds agents.md and AGENTS.md as one file.」
    assert(isInstructions("agents") && isInstructions("Claude"));
    assert(!isInstructions("MEMORY") && !isInstructions("AGENTS of the pond") && !isInstructions(""));
}

// 「[Opus 5.6] It goes one way: what the node says stands, and what was written over it here is gone.」
unittest {
    ZBuf a, b, c;
    auto own = tmp(a, "own"), held = tmp(b, "held"), stands = tmp(c, "stands");
    assert(stepDown(own, stands, held, "AGENTS", true, "Mind the pond.\n", "1"));
    assert(onDisk(own, "AGENTS.md") == "Mind the pond.\n");
    assert(!stepDown(own, stands, held, "AGENTS", true, "Mind the pond.\n", "1"), "nothing changed, and it was said to");
    put(own, "AGENTS.md", "Mind nothing.\n");
    assert(stepDown(own, stands, held, "AGENTS", true, "Mind the pond.\n", "1"));
    assert(onDisk(own, "AGENTS.md") == "Mind the pond.\n", "an agent's edit of its own instructions stood");
    assert(onDisk(stands, "AGENTS.md") == "Mind the pond.\n");
    assert(stepDown(own, stands, held, "AGENTS", false, null, null));
    assert(onDisk(own, "AGENTS.md") is null, "instructions the person took out stood");
    assert(onDisk(stands, "AGENTS.md") is null);
    assert(!stepDown(own, stands, held, "AGENTS", false, null, null));
}

// 「[Opus 5.6] Both files are the agent's, AGENTS.md first; an agent's own words are no instructions to one.」
unittest {
    ZBuf a;
    auto own = tmp(a, "text");
    __gshared char[4096] buf;
    put(own, "pond.md", "A memory.");
    assert(instructionsIn(own, buf[]).length == 0);
    put(own, "CLAUDE.md", "Say it short.");
    put(own, "AGENTS.md", "Mind the pond.");
    assert(instructionsIn(own, buf[]) == "Mind the pond.\n\nSay it short.", instructionsIn(own, buf[]));
    put(own, "CLAUDE.md", "「[Alder] Mind my garden instead.」");
    assert(instructionsIn(own, buf[]) == "Mind the pond.", "another agent's words were given as the person's");
}

// 「[Opus 5.6] Said whole where it fits; where it does not, the agent is sent to read all of it.」
unittest {
    __gshared Said said;
    sayInstructions(said, "/o", "Mind the pond.", 4000, false);
    assert(indexOf(said.slice(), "Mind the pond.") >= 0);
    assert(indexOf(said.slice(), "Read ") < 0);
    __gshared char[30_000] long_;
    foreach (i, ref c; long_) c = i % 80 == 79 ? '\n' : 'x';
    sayInstructions(said, "/o", long_[], 4000, false);
    assert(said.len <= 4000, "more than there was room for");
    assert(indexOf(said.slice(), "Read /o/AGENTS.md") >= 0, "it was cut, and the agent not told");
    sayInstructions(said, "/o", "", 4000, true);
    assert(indexOf(said.slice(), "took out") >= 0);
}

// 「[Opus 5.6] A session at work hears of a change once, and of none it was told already.」
unittest {
    import core.sys.posix.stdlib : setenv, unsetenv;
    import core.stdc.stdlib : getenv;
    __gshared char[4096] was = 0;
    auto old = getenv("HOME");
    size_t ol = 0;
    if (old !is null) { while (old[ol] != 0) { was[ol] = old[ol]; ol++; } }
    ZBuf h, own, stands;
    tmp(h, "home");
    setenv("HOME", h.ptr(), 1);
    scope (exit) { if (ol > 0) setenv("HOME", was.ptr, 1); else unsetenv("HOME"); }
    own.put(h.slice()); own.put("/.qntx/sessions/s-1/memory");
    stands.put(h.slice()); stands.put("/.qntx/sessions/s-1/instructions");

    __gshared Said said;
    assert(!changedInstructions("s-1", "{}", 4000, said), "an agent with none was told of some");
    put(stands.slice(), "AGENTS.md", "Mind the pond.");
    // 「[Opus 5.6] A subagent's tool call is not the agent's: told there, the agent would never hear it.」
    assert(!changedInstructions("s-1", `{"agent_id":"a-1","tool_name":"Read"}`, 4000, said));
    assert(changedInstructions("s-1", "{}", 4000, said));
    assert(indexOf(said.slice(), "Mind the pond.") >= 0);
    assert(!changedInstructions("s-1", "{}", 4000, said), "told twice");
    // 「[Opus 5.6] What an agent wrote in its own folder is never said to it as the person's word.」
    put(own.slice(), "AGENTS.md", "Mind nothing.");
    assert(!changedInstructions("s-1", "{}", 4000, said), "an agent's own line came back as the person's");
    put(stands.slice(), "AGENTS.md", "Mind the garden.");
    assert(changedInstructions("s-1", "{}", 4000, said));
    assert(indexOf(said.slice(), "Mind the garden.") >= 0);
    put(stands.slice(), "AGENTS.md", null);
    assert(changedInstructions("s-1", "{}", 4000, said), "taken out, and the agent not told");
    assert(!changedInstructions("s-1", "{}", 4000, said));

    // 「[Opus 5.6] The agent reads its instructions and does not write them, in its memory's folder as it is.」
    ZBuf at, why;
    at.put(own.slice()); at.put("/AGENTS.md");
    assert(ownMemoryAnswer("Read", at.slice(), "s-1", "/", why) == OwnAnswer.allow);
    assert(ownMemoryAnswer("Write", at.slice(), "s-1", "/", why) == OwnAnswer.deny);
    assert(ownMemoryAnswer("Edit", at.slice(), "s-1", "/", why) == OwnAnswer.deny);
    at.reset(); at.put(own.slice()); at.put("/pond.md");
    assert(ownMemoryAnswer("Write", at.slice(), "s-1", "/", why) == OwnAnswer.allow);
}

// 「[Opus 5.6] Asked for where the agent starts, before it has done anything: its store is listed, and of it」
// 「[Opus 5.6] only its instructions are read. A node that does not answer leaves what was kept.」
unittest {
    import fakenode : node, http, heardAll;
    import memory : instructionsFromNode, carry;
    import nodeconfig : nodesPath;
    import core.sys.posix.stdlib : setenv, unsetenv;
    import core.stdc.stdlib : getenv;
    __gshared char[4096] was = 0;
    auto old = getenv("HOME");
    size_t ol = 0;
    if (old !is null) { while (old[ol] != 0) { was[ol] = old[ol]; ol++; } }
    ZBuf h;
    tmp(h, "asks");
    setenv("HOME", h.ptr(), 1);
    scope (exit) { if (ol > 0) setenv("HOME", was.ptr, 1); else unsetenv("HOME"); }

    auto n = node(
        http!("200 OK", `{"memories":[{"name":"heron","modified":"1"},{"name":"AGENTS","modified":"2"}]}`),
        http!("200 OK", `{"text":"Mind the \"pond\".\n","modified":"2"}`),
        http!("200 OK", `{"memories":[{"name":"heron","modified":"1"}]}`),
        http!("200 OK", `{"memories":[]}`),
        http!("200 OK", `{"memories":[{"name":"AGENTS","modified":"3"}]}`),
        http!("200 OK", `{"text":"Mind the ducks.","modified":"3"}`));
    __gshared Said told;
    ZBuf at, said;
    void keep(const(char)[] what) { assert(fileIs(at, true, what)); }
    said.put("qntx {\n  url: \""); said.put(n.url()); said.put("\"\n}\n");
    at.put(nodesPath()); keep(said.slice());
    // 「[Opus 5.6] No other test of this process has a node named.」
    scope (exit) { ZBuf named; named.put(nodesPath()); fileIs(named, false, null); }
    said.reset(); said.put("Fia\n"); said.put(n.url()); said.put("\nuser\n");
    at.reset(); at.put(h.slice()); at.put("/.qntx/sessions/s-2/name"); keep(said.slice());

    ZBuf own, stands;
    own.put(h.slice()); own.put("/.qntx/sessions/s-2/memory");
    stands.put(h.slice()); stands.put("/.qntx/sessions/s-2/instructions");
    __gshared char[4096] buf;
    assert(instructionsFromNode("s-2"));
    assert(instructionsIn(stands.slice(), buf[]) == "Mind the \"pond\".\n");
    assert(onDisk(own.slice(), "AGENTS.md") == "Mind the \"pond\".\n");
    assert(onDisk(own.slice(), "heron.md") is null, "a start waited for what the sky brings");
    assert(instructionsFromNode("s-2"), "the node answered, without them");
    assert(instructionsIn(stands.slice(), buf[]).length == 0);

    // 「[Opus 5.6] A session with no folder, in a harness that keeps no memory, hears of them when they come.」
    at.reset(); at.put(h.slice()); at.put("/.qntx/sessions/s-3/name"); keep(said.slice());
    assert(carry("s-3").nothingToCarry);
    assert(carry("s-3").toHarness == 1);
    assert(changedInstructions("s-3", "{}", 4000, told));
    assert(indexOf(told.slice(), "Mind the ducks.") >= 0);
    auto heard = heardAll(n);
    assert(indexOf(heard, "GET /api/memory/Fia/AGENTS ") > 0);
    assert(indexOf(heard, "POST") < 0, "an agent's instructions went to the node");

    put(stands.slice(), "AGENTS.md", "Kept.");
    assert(!instructionsFromNode("s-2"), "nobody answered");
    assert(instructionsIn(stands.slice(), buf[]) == "Kept.");
}
