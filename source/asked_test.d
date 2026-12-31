module asked_test;

import asked;

unittest {
    import libjsonc : parseJson, json_object_put;
    static Became of(const(char)[] said) {
        auto v = parseJson(said);
        scope (exit) json_object_put(v);
        return whatBecameOf(v);
    }
    assert(of(`{"state":"waiting","answered":1,"of":2,"shown":"Yes"}`) == Became.waiting);
    assert(of(`{"state":"answered","by":"a person","answers":{"Which?":"Red"}}`) == Became.answeredOnThePhone);
    assert(of(`{"state":"answered","by":"its terminal","answers":{"Which?":"Red"}}`) == Became.answeredInTheTerminal);
    assert(of(`{"state":"denied","by":"its terminal","answers":{}}`) == Became.answeredInTheTerminal, "dismissed in the terminal");
    assert(of(`{"state":"denied","by":"a person","answers":{}}`) == Became.declinedOnThePhone);
    assert(of(`{"state":"something new"}`) == Became.unread);
}

unittest {
    import libjsonc : parseJson, json_object_put;
    // 「[Fable 5.2] Compared while laye's words still stand: a copy would need D's runtime, which the hooks' tests do not link everywhere.」
    static bool notShownIs(const(char)[] said, string want) {
        auto v = parseJson(said);
        scope (exit) json_object_put(v);
        return notShownOnThePhone(v) == want;
    }
    assert(notShownIs(`{"state":"waiting","answered":0,"of":1,"shown":"Yes"}`, ""), "on the phone as it should be");
    assert(notShownIs(`{"state":"waiting","answered":0,"of":1,"shown":"Yes","phone":"Cumulus was not started: the phone has 3 Live Activities going, and 3 is the most"}`,
        "Cumulus was not started: the phone has 3 Live Activities going, and 3 is the most"));
    assert(notShownIs(`{"state":"answered","by":"a person","answers":{},"phone":"x"}`, ""), "answered: nothing waits to be shown");
}

unittest {
    import libjsonc : parseJson, jsonField, json_object_put, json_object_get_string;
    import core.stdc.string : strcmp;
    __gshared Answer o;
    assert(answerForClaudeCode(`{"questions":[{"question":"Which?"}]}`, `{"Which?":"Red, and \"blue\""}`, o));
    auto v = parseJson(o.slice()[0 .. $ - 1]);
    assert(v !is null, "what Claude Code is handed is JSON");
    scope (exit) json_object_put(v);
    auto decision = jsonField(jsonField(v, "hookSpecificOutput"), "decision");
    assert(strcmp(json_object_get_string(jsonField(decision, "behavior")), "allow") == 0);
    auto updated = jsonField(decision, "updatedInput");
    assert(jsonField(updated, "questions") !is null, "the questions go back with the answers");
    assert(strcmp(json_object_get_string(jsonField(jsonField(updated, "answers"), "Which?")), `Red, and "blue"`) == 0);
    assert(!answerForClaudeCode(`{"questions":[]}`, null, o), "no answers is no answer");
}

unittest {
    auto asked = questionsKey(`{"questions":[{"question":"Which?"}]}`);
    assert(asked != 0);
    assert(asked == questionsKey(`{"questions": [ {"question": "Which?"} ], "answers": {"Which?": "Red"}}`),
           "PostToolUse knows the question PermissionRequest asked");
    assert(asked != questionsKey(`{"questions":[{"question":"What?"}]}`));
    assert(questionsKey(`{}`) == 0);
}

// "this ^ isnt different from a quiz or a perission prompt."
unittest {
    assert(kindOf("AskUserQuestion") == Kind.quiz);
    assert(kindOf("ExitPlanMode") == Kind.plan);
    assert(kindOf("Bash") == Kind.prompt);
    assert(kindOf("mcp__claude-artifacts__create_from_type") == Kind.prompt);
}

// 「[Fable 5.2] What Claude Code 2.1.358 handed a PermissionRequest hook for a Bash prompt on 2026-12-27.」
private enum bashPrompt = `{"session_id":"s","hook_event_name":"PermissionRequest","permission_mode":"default","tool_name":"Bash",`
    ~ `"tool_input":{"command":"python3 -c \"print(1)\" > out.txt","description":"Write 1"},`
    ~ `"permission_suggestions":[{"type":"addRules","rules":[{"toolName":"Bash","ruleContent":"python3 -c:*"}],"behavior":"allow","destination":"localSettings"},`
    ~ `{"type":"addDirectories","directories":["/private/tmp/rig"],"destination":"session"},`
    ~ `{"type":"setMode","mode":"acceptEdits","destination":"session"}]}`;

unittest {
    __gshared Asks a;
    assert(asksOf(bashPrompt, a));
    assert(a.words.slice() == `Bash: python3 -c "print(1)" > out.txt`);
    assert(a.count == SUGGESTED_AT_MOST, "yes, two suggestions and no are the island's four");
    assert(a.suggested[0].label.slice() == "Yes, and don't ask again");
    assert(a.suggested[0].about.slice() == "Bash(python3 -c:*), in this project, for you");
    assert(a.suggested[1].label.slice() == "Yes, and allow the folder");
    assert(a.suggested[1].about.slice() == "/private/tmp/rig, for this session");

    assert(asksOf(`{"tool_name":"mcp__claude-artifacts__create_from_type","tool_input":{"type":"t","title":"A"}}`, a));
    assert(a.words.slice() == `claude-artifacts: create_from_type {"type":"t","title":"A"}`);
    assert(a.count == 0);

    assert(asksOf(`{"tool_name":"Edit","tool_input":{"file_path":"/a/b.d","old_string":"x","new_string":"y"}}`, a));
    assert(a.words.slice() == "Edit: /a/b.d");

    assert(asksOf(`{"tool_name":"ExitPlanMode","tool_input":{"plan":"\n# Move the keys\n\n1. first"}}`, a));
    assert(a.words.slice() == "Plan: Move the keys");
    assert(!asksOf(`{"tool_input":{}}`, a), "an ask names its tool");
}

unittest {
    import libjsonc : parseJson, jsonField, json_object_put, json_object_array_length, json_object_array_get_idx,
        json_object_get_string;
    import core.stdc.string : strcmp;
    import parse : extractToolInputRegion;
    __gshared Asks a;
    __gshared Asking o;
    assert(askingOf(Kind.prompt, bashPrompt, extractToolInputRegion(bashPrompt), "Doc", a, o));
    auto v = parseJson(o.slice());
    assert(v !is null, "what laye is handed is JSON");
    scope (exit) json_object_put(v);
    auto question = json_object_array_get_idx(jsonField(v, "questions"), 0);
    assert(strcmp(json_object_get_string(jsonField(question, "question")), `Bash: python3 -c "print(1)" > out.txt`) == 0);
    auto options = jsonField(question, "options");
    assert(json_object_array_length(options) == 4);
    assert(strcmp(json_object_get_string(jsonField(json_object_array_get_idx(options, 0), "label")), YES) == 0);
    assert(strcmp(json_object_get_string(jsonField(json_object_array_get_idx(options, 3), "label")), NO) == 0);

    enum plan = `{"tool_name":"ExitPlanMode","tool_input":{"plan":"# Move the keys\n1. \"first\""}}`;
    assert(askingOf(Kind.plan, plan, extractToolInputRegion(plan), "Doc", a, o));
    auto p = parseJson(o.slice());
    assert(p !is null);
    scope (exit) json_object_put(p);
    auto said = json_object_array_get_idx(jsonField(p, "said"), 0);
    assert(strcmp(json_object_get_string(jsonField(said, "who")), "Doc") == 0);
    assert(strcmp(json_object_get_string(jsonField(said, "says")), "# Move the keys\n1. \"first\"") == 0, "the plan goes whole");
    assert(json_object_array_length(jsonField(json_object_array_get_idx(jsonField(p, "questions"), 0), "options")) == 2);
}

unittest {
    import libjsonc : json_object, parseJson, jsonField, json_object_put, json_object_get_string, json_object_array_get_idx;
    import core.stdc.string : strcmp;
    import parse : extractToolInputRegion;
    __gshared Asks a;
    __gshared Answer o;
    assert(asksOf(bashPrompt, a));
    static json_object* decision(ref Answer o) {
        auto v = parseJson(o.slice()[0 .. $ - 1]);
        assert(v !is null, "what Claude Code is handed is JSON");
        return v;
    }
    static const(char)* at(json_object* v, const(char)* name) {
        return json_object_get_string(jsonField(jsonField(jsonField(v, "hookSpecificOutput"), "decision"), name));
    }
    auto yes = parseJson(`{"Bash: x":"Yes"}`);
    scope (exit) json_object_put(yes);
    assert(answerOf(Kind.prompt, extractToolInputRegion(bashPrompt), yes, a, o));
    auto y = decision(o);
    scope (exit) json_object_put(y);
    assert(strcmp(at(y, "behavior"), "allow") == 0);

    auto no = parseJson(`{"Bash: x":"No"}`);
    scope (exit) json_object_put(no);
    assert(answerOf(Kind.prompt, extractToolInputRegion(bashPrompt), no, a, o));
    auto n = decision(o);
    scope (exit) json_object_put(n);
    assert(strcmp(at(n, "behavior"), "deny") == 0);
    assert(jsonField(jsonField(jsonField(n, "hookSpecificOutput"), "decision"), "interrupt") is null, "a no on the phone does not stop the session");

    auto always = parseJson(`{"Bash: x":"Yes, and don't ask again"}`);
    scope (exit) json_object_put(always);
    assert(answerOf(Kind.prompt, extractToolInputRegion(bashPrompt), always, a, o));
    auto w = decision(o);
    scope (exit) json_object_put(w);
    assert(strcmp(at(w, "behavior"), "allow") == 0);
    auto rule = json_object_array_get_idx(jsonField(jsonField(jsonField(w, "hookSpecificOutput"), "decision"), "updatedPermissions"), 0);
    assert(strcmp(json_object_get_string(jsonField(rule, "destination")), "localSettings") == 0, "the suggestion goes back as it came");

    auto other = parseJson(`{"Bash: x":"Maybe"}`);
    scope (exit) json_object_put(other);
    assert(!answerOf(Kind.prompt, extractToolInputRegion(bashPrompt), other, a, o), "an answer that was not offered is no answer");

    enum plan = `{"tool_name":"ExitPlanMode","tool_input":{"plan":"# P"}}`;
    assert(answerOf(Kind.plan, extractToolInputRegion(plan), yes, a, o));
    auto p = decision(o);
    scope (exit) json_object_put(p);
    assert(jsonField(jsonField(jsonField(jsonField(p, "hookSpecificOutput"), "decision"), "updatedInput"), "plan") !is null);
    auto keep = parseJson(`{"Plan: P":"No, keep planning"}`);
    scope (exit) json_object_put(keep);
    assert(answerOf(Kind.plan, extractToolInputRegion(plan), keep, a, o));
    auto k = decision(o);
    scope (exit) json_object_put(k);
    assert(strcmp(at(k, "behavior"), "deny") == 0);
}

unittest {
    auto asked = askKey("Bash", `{"command":"ls","description":"List"}`);
    assert(asked != 0);
    assert(asked == askKey("Bash", `{ "command": "ls", "description": "List" }`), "PostToolUse knows the ask PermissionRequest made");
    assert(asked != askKey("Bash", `{"command":"ls -la","description":"List"}`));
    assert(asked != askKey("Read", `{"command":"ls","description":"List"}`));
    assert(askKey("Bash", `not json`) == 0);
    assert(askKey("AskUserQuestion", `{"questions":[{"question":"Which?"}]}`) == questionsKey(`{"questions":[{"question":"Which?"}]}`));
}

// 「[Fable 5.2] Claude Code 2.1.358's own file of a session, as it stood with a dialog open and after a yes.」
unittest {
    assert(atTheTerminal(`{"pid":4431,"sessionId":"s","status":"waiting","waitingFor":"permission prompt"}`, "s") == AtTheTerminal.waiting);
    assert(atTheTerminal(`{"pid":4431,"sessionId":"s","status":"busy"}`, "s") == AtTheTerminal.on);
    assert(atTheTerminal(`{"pid":4431,"sessionId":"s","status":"idle"}`, "s") == AtTheTerminal.on);
    assert(atTheTerminal(`{"pid":4431,"sessionId":"another","status":"busy"}`, "s") == AtTheTerminal.unsaid, "another session's file says nothing of this one");
    assert(atTheTerminal(`{"pid":4431,"sessionId":"s"}`, "s") == AtTheTerminal.unsaid);
    assert(atTheTerminal(`{"pid":44`, "s") == AtTheTerminal.unsaid, "read as it was being written");
    assert(atTheTerminal(null, "s") == AtTheTerminal.unsaid);
}

// 「[Fable 5.2] A connector's form, as Claude Code 2.1.358 hands it to an Elicitation hook, and its two」
// 「[Fable 5.2] Notifications.」
unittest {
    import asked : formWords, formAskingOf, formAnswer, notificationType, A_FORM;
    import libjsonc : parseJson, jsonField, json_object, json_object_put, json_object_array_length, json_object_array_get_idx,
        json_object_get_string;
    import core.stdc.string : strcmp;
    import zbuf : ZBufOf;
    static const(char)* at(json_object* of, const(char)* name) { return json_object_get_string(jsonField(of, name)); }
    ZBufOf!2048 words;
    assert(formWords(`{"hook_event_name":"Elicitation","mcp_server_name":"rigform","message":"Which colour?","mode":"form","requested_schema":{"type":"object"}}`, words));
    assert(words.slice() == "rigform asks: Which colour?");
    assert(formWords(`{"mcp_server_name":"rigform"}`, words));
    assert(words.slice() == "rigform asks a form");
    assert(!formWords(`{"hook_event_name":"Elicitation"}`, words));
    assert(!formWords(`not json`, words));

    __gshared Asking asking;
    assert(formAskingOf("rigform asks: Which \"colour\"?", "Doc", asking));
    auto p = parseJson(asking.slice());
    assert(p !is null, "what laye is handed is JSON");
    scope (exit) json_object_put(p);
    auto q = json_object_array_get_idx(jsonField(p, "questions"), 0);
    assert(strcmp(at(q, "question"), `rigform asks: Which "colour"?`) == 0);
    assert(json_object_array_length(jsonField(q, "options")) == 1, "nothing on the phone answers a form");
    auto only = json_object_array_get_idx(jsonField(q, "options"), 0);
    assert(strcmp(at(only, "label"), "dismiss") == 0);
    assert(strcmp(at(only, "description"), "It is answered at the terminal of Doc.") == 0);

    assert(formAskingOf(null, "Doc", asking), "the Elicitation hook was not heard");
    auto unnamed = parseJson(asking.slice());
    scope (exit) json_object_put(unnamed);
    assert(strcmp(at(json_object_array_get_idx(jsonField(unnamed, "questions"), 0), "question"), A_FORM.ptr) == 0);

    char[64] kept = 0;
    assert(notificationType(`{"hook_event_name":"Notification","message":"Claude Code needs your input","notification_type":"elicitation_dialog"}`, kept[]) == "elicitation_dialog");
    assert(notificationType(`{"hook_event_name":"Notification","message":"x"}`, kept[]).length == 0);
    char[32] how = 0;
    assert(formAnswer(`{"message":"Elicitation response for server \"rigform\": accept","notification_type":"elicitation_response"}`, how[]) == "accept");
    assert(formAnswer(`{"message":"Elicitation response for server \"rigform\": decline"}`, how[]) == "decline");
    assert(formAnswer(`{"message":"something else."}`, how[]).length == 0);
}

// "the phone did not tell me, the activity is still there."
// 「[Opus 5.6] The batch Claude Code 2.1.358 handed a hook on 2026-12-30, of one command that ran and one it refused.」
private enum aBatch = `{"session_id":"s","hook_event_name":"PostToolBatch","tool_calls":[`
    ~ `{"tool_name":"Bash","tool_input":{"command":"echo one","description":"Print the word one"},"tool_use_id":"toolu_1","tool_response":"one"},`
    ~ `{"tool_name":"Bash","tool_input":{"command":"echo two","description":"Print the word two"},"tool_use_id":"toolu_2","tool_response":"Permission to use Bash with command echo two has been denied."}]}`;

unittest {
    import asked : answeredWith;
    import core.stdc.string : strlen;
    import libjsonc : parseJson, jsonField, json_object_put, json_object_array_get_idx, json_object_get_string;
    import zbuf : ZBufOf;
    auto v = parseJson(aBatch);
    scope (exit) json_object_put(v);
    auto call = json_object_array_get_idx(jsonField(v, "tool_calls"), 1);
    ZBufOf!4096 why;
    answeredWith(jsonField(call, "tool_response"), why);
    assert(why.slice() == "Permission to use Bash with command echo two has been denied.", why.slice());
    auto handed = json_object_get_string(jsonField(call, "tool_input"));
    assert(askKey("Bash", handed[0 .. strlen(handed)]) == askKey("Bash", `{ "command": "echo two", "description": "Print the word two" }`),
        "the batch knows the ask PermissionRequest made");

    auto blocks = parseJson(`[{"type":"text","text":"It was"},{"type":"image"},{"type":"text","text":"refused."}]`);
    scope (exit) json_object_put(blocks);
    answeredWith(blocks, why);
    assert(why.slice() == "It was\nrefused.", why.slice());
    answeredWith(null, why);
    assert(why.len == 0);
}

// "almost c down"
unittest {
    // 「[Opus 5.6] Asked by its rule for a night of 10 hours, looked at every 3 seconds.」
    long asked, last;
    for (long waited = ASK_AGAIN_AFTER_SECONDS; waited <= 10 * 3600; waited += ASK_AGAIN_AFTER_SECONDS) {
        if (waited - last < asksLayeEvery(waited)) continue;
        last = waited;
        asked++;
    }
    assert(asksLayeEvery(0) == ASK_AGAIN_AFTER_SECONDS, "who answers at once is heard at once");
    assert(asked < 2000, "a question left open for a night does not use up laye's day");
}
