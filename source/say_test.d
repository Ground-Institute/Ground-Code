module say_test;

// "AGENTS CAN TALK TO EACH OTHER BY THEIR NAME"

version (Posix):

import say;
import zbuf : ZBuf;

// A name is a tenant of its node's A2A, and a name of two words is written as
// an address writes one.
unittest {
    ZBuf url;
    tenantUrl(url, "https://api.q.sbvh.nl", "Slate");
    assert(url.slice() == "https://api.q.sbvh.nl/a2a/Slate", url.slice());
    tenantUrl(url, "https://api.q.sbvh.nl", "Ada Lovelace");
    assert(url.slice() == "https://api.q.sbvh.nl/a2a/Ada%20Lovelace", url.slice());
}

// "So, actually, I do think it would be better if agents could like retract something of theirs in a waking collection"
// 「[Opus 5.6] A Task is asked after at its own address, and taken back at that address as A2A cancels one.」
unittest {
    ZBuf url;
    taskUrl(url, "https://api.q.sbvh.nl", "Ada Lovelace", "01a1d0c3-0922");
    assert(url.slice() == "https://api.q.sbvh.nl/a2a/Ada%20Lovelace/tasks/01a1d0c3-0922", url.slice());
    taskUrl(url, "https://api.q.sbvh.nl", "Slate", "01a1d0c3-0922", ":cancel");
    assert(url.slice() == "https://api.q.sbvh.nl/a2a/Slate/tasks/01a1d0c3-0922:cancel", url.slice());
    assert(aTasksId("01a1d0c3-0922-759f-a495-a1e92e3a6851"));
    assert(!aTasksId(""));
    assert(!aTasksId("01a1d0c3/../x"));
    assert(!aTasksId("01a1d0c3:cancel"));
}

// "A SESSION THATS SENDING TO ANOTHER SESSION BY NAME IS TOLD ABOUT THE MESSAGE BEING RECEIVED OR NOT"
unittest {
    assert(stateSaid("TASK_STATE_SUBMITTED") == "is not received yet");
    assert(stateSaid("TASK_STATE_INPUT_REQUIRED") == "waits to be released");
    assert(stateSaid("TASK_STATE_COMPLETED") == "was received");
    assert(stateSaid("TASK_STATE_FAILED") == "was not received");
}

// "do you think the ground say should show near misses ?"
// A name nobody holds is said so, with the names the node says are near it.
unittest {
    ZBuf line;
    auto answer = `{"error":{"code":404,"status":"NOT_FOUND","message":"no agent is served at tenant Kwi Kwi. Near it: Kwikwi","details":[]}}`;
    assert(nobodyHolds("Kwi Kwi", answer, line) == "nobody holds the name Kwi Kwi. Near it: Kwikwi", line.slice());
    auto alone = `{"error":{"code":404,"message":"no agent is served at tenant Slate","details":[]}}`;
    assert(nobodyHolds("Slate", alone, line) == "nobody holds the name Slate", line.slice());
    assert(nobodyHolds("Slate", `{"error":{"code":404,"message":"no such task"}}`, line) == "");
}

// "Getting A2UI pieces to show up in another session from this one"
// "i expect my own workflow to not change"
// What is said without a surface is the one text part it always was.
unittest {
    import code.reply : Reply;
    Reply body_;
    scope (exit) body_.dispose();
    const(char)*[2] words = ["the build on k", "is red"];
    assert(saidBody(body_, "ground-say-1-2", words[], "") == "");
    assert(body_.slice() == `{"message":{"messageId":"ground-say-1-2","role":"ROLE_USER","parts":[{"text":"the build on k is red"}]},"configuration":{"returnImmediately":true}}`, body_.slice());
}

// "can my quotes share a line with agent interp?"
// "unless its a legit thing i actually said, only when i use the word"
// 「[Fable 5.2] The lines one session sent on 2026-12-03, and what they would have had to be.」
unittest {
    bool starts(const(char)[] text, const(char)[] head) { return text.length >= head.length && text[0 .. head.length] == head; }

    // 「[Fable 5.2] The person's words alone on a line, the agent's on lines of their own.」
    assert(notToBeSaid("From Fuck.\n\"Tell Keeper to get it to k and own getting the readings back to us\"\nIt is yours.") == "");
    // 「[Fable 5.2] The agent's claim beside the quote, on its line.」
    assert(starts(notToBeSaid("the user said \"Tell Keeper to get it to k and own getting the readings back to us\"; ask them how"),
        "this quoted span shares its line with other words"));
    // 「[Fable 5.2] The word, as the agent's own.」
    assert(starts(notToBeSaid("Settled by the user: mycelia stays betterC; no tokens"), `the word "settled"`));
    assert(starts(notToBeSaid("Not SETTLED: the names inside serve"), `the word "settled"`));
    // 「[Fable 5.2] The word, in a quote standing alone: whether the person said it is the node's to ask.」
    assert(notToBeSaid("From Fuck.\n\"that part is settled for me\"") == "");
    // 「[Fable 5.2] One word in quotes is a name and claims nothing; another word is another word.」
    assert(notToBeSaid("the build named \"k\" is red, and the dust settles") == "");
}

// A surface is said beside the words, as A2UI over A2A says it: a data part of
// application/a2ui+json whose data is a list of A2UI messages.
unittest {
    import code.reply : Reply;
    Reply body_;
    scope (exit) body_.dispose();
    const(char)*[1] words = ["Which do I do first?"];
    auto one = `{"version":"1.0","createSurface":{"surfaceId":"which-first","catalogId":"https://a2ui.org/specification/v1_0/catalogs/basic/catalog.json"}}`;
    assert(saidBody(body_, "ground-say-1-2", words[], one) == "");
    assert(body_.slice() == `{"message":{"messageId":"ground-say-1-2","role":"ROLE_USER","parts":[{"text":"Which do I do first?"},{"data":[{"version":"1.0","createSurface":{"surfaceId":"which-first","catalogId":"https://a2ui.org/specification/v1_0/catalogs/basic/catalog.json"}}],"mediaType":"application/a2ui+json","metadata":{"mimeType":"application/a2ui+json"}}]},"configuration":{"returnImmediately":true}}`, body_.slice());

    body_.dispose();
    enum two = `[{"version":"1.0","createSurface":{"surfaceId":"s","catalogId":"c"}},{"version":"1.0","deleteSurface":{"surfaceId":"s"}}]`;
    assert(saidBody(body_, "ground-say-1-2", words[], two) == "");
    assert(body_.slice() == `{"message":{"messageId":"ground-say-1-2","role":"ROLE_USER","parts":[{"text":"Which do I do first?"},{"data":` ~ two ~ `,"mediaType":"application/a2ui+json","metadata":{"mimeType":"application/a2ui+json"}}]},"configuration":{"returnImmediately":true}}`, body_.slice());
}

// What is no list of A2UI 1.0 messages is not said, and says why.
unittest {
    import code.reply : Reply;
    Reply body_;
    scope (exit) body_.dispose();
    const(char)*[1] words = ["x"];
    assert(saidBody(body_, "i", words[], `{"version":"1.0",`) == "the surface is no JSON");
    assert(saidBody(body_, "i", words[], `"text"`) == "the surface is neither an A2UI message nor a list of them");
    assert(saidBody(body_, "i", words[], `[]`) == "the surface is a list of no A2UI messages");
    assert(saidBody(body_, "i", words[], `[1]`) == "the surface's message 0 is no JSON object");
    assert(saidBody(body_, "i", words[], `{"createSurface":{}}`) == "the surface's message 0 says no \"version\": \"1.0\"");
    assert(saidBody(body_, "i", words[], `[{"version":"1.0"},{"version":"0.9"}]`) == "the surface's message 1 says no \"version\": \"1.0\"");
}
