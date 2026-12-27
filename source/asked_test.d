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
