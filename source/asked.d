module asked;

// "the next time i will be randomly facing a multiple choice question in a terminal screen in tmux on my laptop, while i am somewhere else"
// "it arrives to me on my phone / via laye / as a live activity / and i answer from my phone"
// "the harnewss speaks some language, it wants to quiz, we capture it and give it to theuser"
// "we make sure its not hidden, and there are no goal surprises"
// "this ^ isnt different from a quiz or a perission prompt."
// "if i dont answer in like 4 minutes"
//
// 「[Opus 5.6] Claude Code shows the dialog while a PermissionRequest hook runs, and takes whichever answers」
// 「[Opus 5.6] first (2.1.358). It ends the hook with SIGTERM when the dialog is dismissed, and leaves it running」
// 「[Opus 5.6] when the dialog is answered: PostToolUse is what says that.」
// 「[Fable 5.2] Seen on 2.1.358, 2026-12-27: a no at the terminal is that SIGTERM, at once. A yes says nothing to」
// 「[Fable 5.2] the hook, and PostToolUse comes only when the tool is done. What says a yes is Claude Code's own」
// 「[Fable 5.2] file of the session: its status is waiting while a dialog is open, and busy after.」

import zbuf : ZBuf, ZBufOf;
import libjsonc : json_object;

enum ON_THE_PHONE_AFTER_SECONDS = 4 * 60;
enum ASK_AGAIN_AFTER_SECONDS = 3;

// "almost c down"
// 「[Opus 5.6] A question open for a night asked laye 1,200 times an hour. The terminal is looked at as often as」
// 「[Opus 5.6] before; laye is asked less the longer the person has not answered.」
int asksLayeEvery(long waitedSeconds) {
    if (waitedSeconds < 10 * 60) return ASK_AGAIN_AFTER_SECONDS;
    return waitedSeconds < 60 * 60 ? 9 : 30;
}
enum ANSWERED_IN_THE_TERMINAL = "its terminal"; // 「[Opus 5.6] as laye-said's asked_here names it」

enum ON_THE_PHONE = "asked-";
enum NOT_ON_THE_PHONE = "unasked-";
enum ALLOWED_ON_THE_PHONE = "allowed-";

// 「[Fable 5.2] What Claude Code stops to ask: its quiz, its plan, or leave to use a tool.」
enum Kind { quiz, plan, prompt }

Kind kindOf(const(char)[] toolName) {
    if (toolName == "AskUserQuestion") return Kind.quiz;
    if (toolName == "ExitPlanMode") return Kind.plan;
    return Kind.prompt;
}

enum YES = "Yes";
enum NO = "No";
enum KEEP_PLANNING = "No, keep planning";
enum SUGGESTED_AT_MOST = 2; // 「[Fable 5.2] with yes and no, the four the island has room for (laye rns.rs OPTIONS_AT_MOST)」

// 「[Fable 5.2] One of Claude Code's permission_suggestions as an answer: a hook hands it back as it came.」
struct Suggested {
    ZBufOf!96 label;
    ZBufOf!1024 about;
    ZBufOf!4096 entry;
}

// 「[Fable 5.2] What is asked of the person, in the words they read, and the answers beside yes and no.」
struct Asks {
    ZBufOf!2048 words;
    Suggested[SUGGESTED_AT_MOST] suggested;
    size_t count;
}

alias Asking = ZBufOf!(192 * 1024);

enum Became { waiting, answeredOnThePhone, declinedOnThePhone, answeredInTheTerminal, unread }

Became whatBecameOf(json_object* saidByLaye) {
    auto state = text(saidByLaye, "state");
    if (state == "waiting") return Became.waiting;
    if (state != "answered" && state != "denied") return Became.unread;
    if (text(saidByLaye, "by") == ANSWERED_IN_THE_TERMINAL) return Became.answeredInTheTerminal;
    return state == "answered" ? Became.answeredOnThePhone : Became.declinedOnThePhone;
}

// "we make sure its not hidden"
// 「[Fable 5.2] Why laye could not put a waiting ask on the phone as it should be, in laye's words; empty where it could.」
// 「[Fable 5.2] On 2026-12-29 the phone took no fourth activity for hours, and every session that asked waited as if shown.」
const(char)[] notShownOnThePhone(json_object* saidByLaye) {
    return text(saidByLaye, "state") == "waiting" ? text(saidByLaye, "phone") : null;
}

alias Answer = ZBufOf!(128 * 1024);

bool answerForClaudeCode(const(char)[] toolInput, const(char)[] answers, ref Answer o) {
    o.reset();
    if (toolInput.length < 3 || toolInput[$ - 1] != '}' || answers.length == 0) return false;
    o.put(`{"hookSpecificOutput":{"hookEventName":"PermissionRequest","decision":{"behavior":"allow","updatedInput":`);
    o.put(toolInput[0 .. $ - 1]);
    o.put(`,"answers":`);
    o.put(answers);
    o.put("}}}}\n");
    return !o.over;
}

private const(char)[] str(json_object* v) {
    import libjsonc : json_object_get_type, json_type, json_object_get_string, json_object_get_string_len;
    if (v is null || json_object_get_type(v) != json_type.string_) return null;
    return json_object_get_string(v)[0 .. json_object_get_string_len(v)];
}

private const(char)[] text(json_object* of, const(char)* name) {
    import libjsonc : jsonField;
    return of is null ? null : str(jsonField(of, name));
}

private const(char)[] json(json_object* v) {
    import core.stdc.string : strlen;
    import libjsonc : json_object_to_json_string_ext, JSON_C_TO_STRING_PLAIN;
    if (v is null) return null;
    auto s = json_object_to_json_string_ext(v, JSON_C_TO_STRING_PLAIN);
    return s[0 .. strlen(s)];
}

// 「[Opus 5.6] PermissionRequest carries no tool_use_id, so a question is known by its own words.」
ulong questionsKey(const(char)[] toolInput) {
    import fingerprint : fnv1a64;
    import libjsonc : parseJson, jsonField, json_object_put;
    auto input = parseJson(toolInput);
    if (input is null) return 0;
    scope (exit) json_object_put(input);
    auto questions = json(jsonField(input, "questions"));
    return questions.length == 0 ? 0 : fnv1a64(questions);
}

// 「[Fable 5.2] PostToolUse knows the ask PermissionRequest made by the tool and what it was handed.」
ulong askKey(const(char)[] toolName, const(char)[] toolInput) {
    import fingerprint : fnv1a64;
    import libjsonc : parseJson, json_object_put;
    if (kindOf(toolName) == Kind.quiz) return questionsKey(toolInput);
    auto handed = parseJson(toolInput);
    if (handed is null) return 0;
    scope (exit) json_object_put(handed);
    auto key = fnv1a64(json(handed)) ^ (fnv1a64(toolName) * 1099511628211UL);
    return key == 0 ? 1 : key;
}

enum WHAT_AT_MOST = 1200;

// 「[Fable 5.2] No more than atMost bytes of s, and no character cut in two.」
private const(char)[] clip(const(char)[] s, size_t atMost) {
    if (s.length <= atMost) return s;
    auto cut = atMost;
    while (cut > 0 && (s[cut] & 0xC0) == 0x80) cut--;
    return s[0 .. cut];
}

private void putText(B)(ref B o, const(char)[] s) {
    static immutable hex = "0123456789abcdef";
    foreach (char c; s) {
        if (c == '"') o.put(`\"`);
        else if (c == '\\') o.put(`\\`);
        else if (c == '\n') o.put(`\n`);
        else if (c == '\r') o.put(`\r`);
        else if (c == '\t') o.put(`\t`);
        else if (c < 0x20) { o.put(`\u00`); o.putChar(hex[c >> 4]); o.putChar(hex[c & 15]); }
        else o.putChar(c);
    }
}

private const(char)[] firstLine(const(char)[] s) {
    size_t from = 0;
    while (from < s.length && (s[from] == '#' || s[from] == ' ' || s[from] == '\n' || s[from] == '\r' || s[from] == '\t')) from++;
    size_t to = from;
    while (to < s.length && s[to] != '\n' && s[to] != '\r') to++;
    return s[from .. to];
}

// 「[Fable 5.2] Where Claude Code keeps what a suggestion adds, as the person reads it.」
private const(char)[] whereKept(const(char)[] destination) {
    if (destination == "session") return "for this session";
    if (destination == "localSettings") return "in this project, for you";
    if (destination == "projectSettings") return "in this project, for everyone";
    if (destination == "userSettings") return "in every project";
    return null;
}

private bool suggestedOf(json_object* s, ref Suggested o) {
    import libjsonc : jsonField, json_object_get_type, json_type, json_object_array_length, json_object_array_get_idx;
    o.label.reset();
    o.about.reset();
    o.entry.reset();
    auto type = text(s, "type");
    if (type == "addRules") {
        auto rules = jsonField(s, "rules");
        if (text(s, "behavior") != "allow" || rules is null || json_object_get_type(rules) != json_type.array) return false;
        auto n = json_object_array_length(rules);
        if (n == 0) return false;
        o.label.put("Yes, and don't ask again");
        foreach (i; 0 .. n) {
            auto rule = json_object_array_get_idx(rules, i);
            if (i > 0) o.about.put(", ");
            o.about.put(text(rule, "toolName"));
            auto content = text(rule, "ruleContent");
            if (content.length > 0) {
                o.about.put("(");
                o.about.put(clip(content, 300));
                o.about.put(")");
            }
        }
    } else if (type == "addDirectories") {
        auto folders = jsonField(s, "directories");
        if (folders is null || json_object_get_type(folders) != json_type.array) return false;
        auto n = json_object_array_length(folders);
        if (n == 0) return false;
        o.label.put("Yes, and allow the folder");
        foreach (i; 0 .. n) {
            if (i > 0) o.about.put(", ");
            o.about.put(clip(str(json_object_array_get_idx(folders, i)), 300));
        }
    } else if (type == "setMode") {
        auto mode = text(s, "mode");
        if (mode.length == 0) return false;
        o.label.put("Yes, and switch to ");
        o.label.put(mode);
        o.label.put(" mode");
    } else return false;
    auto where = whereKept(text(s, "destination"));
    if (where.length > 0) {
        if (o.about.len > 0) o.about.put(", ");
        o.about.put(where);
    }
    o.entry.put(json(s));
    return !o.label.over && !o.entry.over;
}

// 「[Fable 5.2] A tool's ask in the words the person reads, and its answers beside yes and no, from what」
// 「[Fable 5.2] Claude Code handed the hook. The dialog's own list of answers is not handed to a hook:」
// 「[Fable 5.2] permission_suggestions is what a hook may answer with.」
bool asksOf(const(char)[] hookInput, ref Asks a) {
    import libjsonc : parseJson, jsonField, json_object_put, json_object_get_type, json_type,
        json_object_array_length, json_object_array_get_idx;
    a.words.reset();
    a.count = 0;
    auto v = parseJson(hookInput);
    if (v is null) return false;
    scope (exit) json_object_put(v);
    auto tool = text(v, "tool_name");
    if (tool.length == 0) return false;
    auto handed = jsonField(v, "tool_input");

    if (kindOf(tool) == Kind.plan) {
        a.words.put("Plan");
        auto title = firstLine(text(handed, "plan"));
        if (title.length > 0) {
            a.words.put(": ");
            a.words.put(clip(title, 300));
        }
        return true;
    }

    if (tool.length > 5 && tool[0 .. 5] == "mcp__") {
        auto rest = tool[5 .. $];
        size_t at = 0;
        while (at + 1 < rest.length && !(rest[at] == '_' && rest[at + 1] == '_')) at++;
        if (at + 1 < rest.length) {
            a.words.put(rest[0 .. at]);
            a.words.put(": ");
            a.words.put(rest[at + 2 .. $]);
        } else a.words.put(rest);
    } else a.words.put(tool);

    auto what = text(handed, "command");
    if (what.length == 0) what = text(handed, "file_path");
    if (what.length == 0) what = text(handed, "url");
    if (what.length > 0) {
        a.words.put(": ");
        a.words.put(clip(what, WHAT_AT_MOST));
    } else {
        auto all = json(handed);
        if (all.length > 2) {
            a.words.put(" ");
            a.words.put(clip(all, WHAT_AT_MOST));
        }
    }

    auto suggestions = jsonField(v, "permission_suggestions");
    if (suggestions !is null && json_object_get_type(suggestions) == json_type.array) {
        foreach (i; 0 .. json_object_array_length(suggestions)) {
            if (a.count == SUGGESTED_AT_MOST) break;
            auto next = &a.suggested[a.count];
            if (!suggestedOf(json_object_array_get_idx(suggestions, i), *next)) continue;
            bool offered;
            foreach (ref before; a.suggested[0 .. a.count])
                if (before.label.slice() == next.label.slice()) offered = true;
            if (!offered) a.count++;
        }
    }
    return true;
}

// 「[Fable 5.2] What laye is handed: questions as AskUserQuestion holds them, which is what laye asks a」
// 「[Fable 5.2] person (laye-front ASKED_PATH). A plan goes with it as what the session said.」
bool askingOf(Kind kind, const(char)[] hookInput, const(char)[] toolInput, const(char)[] sessionName, ref Asks a, ref Asking o) {
    import libjsonc : parseJson, json_object_put;
    o.reset();
    if (kind == Kind.quiz) {
        o.put(toolInput);
        return !o.over;
    }
    if (!asksOf(hookInput, a)) return false;
    o.put(`{"questions":[{"question":"`);
    putText(o, a.words.slice());
    if (kind == Kind.plan) {
        o.put(`","header":"Plan","options":[{"label":"` ~ YES ~ `","description":"Claude starts on this plan."},{"label":"`
            ~ KEEP_PLANNING ~ `","description":""}],"multiSelect":false}]`);
        auto handed = parseJson(toolInput);
        scope (exit) if (handed !is null) json_object_put(handed);
        auto plan = text(handed, "plan");
        if (plan.length > 0) {
            o.put(`,"said":[{"who":"`);
            putText(o, sessionName);
            o.put(`","says":"`);
            putText(o, clip(plan, 90 * 1024));
            o.put(`"}]`);
        }
        o.put("}");
        return !o.over;
    }
    o.put(`","header":"Proceed?","options":[{"label":"` ~ YES ~ `","description":""}`);
    foreach (ref s; a.suggested[0 .. a.count]) {
        o.put(`,{"label":"`);
        putText(o, s.label.slice());
        o.put(`","description":"`);
        putText(o, s.about.slice());
        o.put(`"}`);
    }
    o.put(`,{"label":"` ~ NO ~ `","description":""}],"multiSelect":false}]}`);
    return !o.over;
}

// 「[Fable 5.2] The one answer given, of laye's answers by question.」
private const(char)[] chosen(json_object* answers) {
    import libjsonc : json_object_get_type, json_type, json_object_iter_begin, json_object_iter_end,
        json_object_iter_equal, json_object_iter_peek_value;
    if (answers is null || json_object_get_type(answers) != json_type.object) return null;
    auto it = json_object_iter_begin(answers);
    auto end = json_object_iter_end(answers);
    if (json_object_iter_equal(&it, &end)) return null;
    return str(json_object_iter_peek_value(&it));
}

// 「[Fable 5.2] What Claude Code is handed for the answer given on the phone. A no there is a deny that」
// 「[Fable 5.2] does not interrupt: the session goes on knowing it, with nobody at its terminal.」
bool answerOf(Kind kind, const(char)[] toolInput, json_object* answers, ref Asks a, ref Answer o) {
    if (kind == Kind.quiz) return answerForClaudeCode(toolInput, json(answers), o);
    enum allow = `{"hookSpecificOutput":{"hookEventName":"PermissionRequest","decision":{"behavior":"allow"`;
    enum deny = `{"hookSpecificOutput":{"hookEventName":"PermissionRequest","decision":{"behavior":"deny","message":"`;
    o.reset();
    auto chose = chosen(answers);
    if (kind == Kind.plan) {
        if (chose == YES) {
            // 「[Fable 5.2] Without updatedInput Claude Code ignores an allow for ExitPlanMode and still shows the dialog (hooks guide).」
            o.put(allow);
            o.put(`,"updatedInput":`);
            o.put(toolInput);
            o.put("}}}\n");
            return toolInput.length > 0 && !o.over;
        }
        if (chose != KEEP_PLANNING) return false;
        o.put(deny);
        o.put("The person said on their phone to keep planning.\"}}}\n");
        return true;
    }
    if (chose == YES) {
        o.put(allow);
        o.put("}}}\n");
        return true;
    }
    if (chose == NO) {
        o.put(deny);
        o.put("The person said no to this on their phone.\"}}}\n");
        return true;
    }
    foreach (ref s; a.suggested[0 .. a.count]) {
        if (chose != s.label.slice()) continue;
        o.put(allow);
        o.put(`,"updatedPermissions":[`);
        o.put(s.entry.slice());
        o.put("]}}}\n");
        return !o.over;
    }
    return false;
}

// 「[Fable 5.2] Whether the session's dialog is open, as Claude Code's own file of the session says it」
// 「[Fable 5.2] (naming.harnessFile): unsaid where the file is another session's or says no status.」
enum AtTheTerminal { unsaid, waiting, on }

AtTheTerminal atTheTerminal(const(char)[] harnessFile, const(char)[] sessionId) {
    import libjsonc : parseJson, json_object_put;
    auto v = parseJson(harnessFile);
    if (v is null) return AtTheTerminal.unsaid;
    scope (exit) json_object_put(v);
    auto status = text(v, "status");
    if (status.length == 0 || text(v, "sessionId") != sessionId) return AtTheTerminal.unsaid;
    return status == "waiting" ? AtTheTerminal.waiting : AtTheTerminal.on;
}

private struct Terminal {
    int claudeCode;
    const(char)[] sessionId;
    bool wasWaiting;

    // 「[Fable 5.2] A yes at the terminal: its dialog was open, and is not now.」
    bool answered() {
        import naming : harnessFile;
        __gshared char[8192] said;
        final switch (atTheTerminal(harnessFile(claudeCode, said[]), sessionId)) {
            case AtTheTerminal.unsaid: return false;
            case AtTheTerminal.waiting: wasWaiting = true; return false;
            case AtTheTerminal.on: return wasWaiting;
        }
    }
}

private const(char)* besideTheSessionKey(const(char)[] sessionId, const(char)[] name, ulong key) {
    import core.stdc.string : strlen;
    import naming : sessionKeyFile;
    __gshared ZBuf path;
    auto at = sessionKeyFile(sessionId);
    if (at is null || key == 0) return null;
    path.reset();
    path.put(at[0 .. strlen(at) - "key".length]);
    path.put(name);
    path.putUint(key);
    return path.ptr();
}

private struct Laye {
    ZBuf url;
    const(char)* signsWith;
    char[65536] reply = 0;
    size_t replied;

    const(char)[] said() return { return reply[0 .. replied]; }

    int ask(const(char)[] toolInput) {
        import http : httpPostInto, ToNode;
        return kept(httpPostInto(url.slice(), toolInput, ToNode(signsWith), reply[], 15));
    }

    int whatBecame() {
        import http : httpGet, ToNode;
        return kept(httpGet(url.slice(), ToNode(signsWith), reply[], 15));
    }

    // 「[Opus 5.6] 404 is laye already knowing the answer: the phone was first.」
    bool answeredHere(const(char)[] answers) {
        import http : httpPostInto, ToNode;
        __gshared Answer body_;
        body_.reset();
        body_.put(`{"answers":`);
        body_.put(answers.length > 0 ? answers : "{}");
        body_.put("}");
        url.put("/answered");
        auto status = kept(httpPostInto(url.slice(), body_.slice(), ToNode(signsWith), reply[], 15));
        return status == 200 || status == 404;
    }

    bool refusedAfter(const(char)[] why) {
        import http : httpPostInto, ToNode;
        __gshared ZBufOf!(16 * 1024) body_;
        body_.reset();
        body_.put(`{"why":"`);
        putText(body_, why);
        body_.put(`"}`);
        url.put("/refused");
        return kept(httpPostInto(url.slice(), body_.slice(), ToNode(signsWith), reply[], 15)) == 200;
    }

    private int kept(H)(H r) {
        replied = r.len;
        if (r.status == 0) {
            replied = r.why().length < reply.length ? r.why().length : reply.length;
            foreach (i, c; r.why()[0 .. replied]) reply[i] = c;
        }
        return r.status;
    }
}

private void failed(string origin, string what, const(char)[] sessionId, const(char)[] saidByLaye) {
    import exec : emitError;
    emitError(origin, what, 0, 1, cast(string) sessionId, "asked", "", cast(string) saidByLaye, "");
}

// 「[Opus 5.6] While the dialog is open Claude Code shows nothing a hook says, so what went wrong is kept」
// 「[Opus 5.6] for PostToolUse, which says it under the answer.」
// 「[Fable 5.2] PostToolUse says it under a quiz's answer alone: under another tool's it has its own to say.」
private int notOnThePhone(string why, const(char)[] sessionId, Kind kind, ulong key, const(char)[] more = "") {
    import core.stdc.stdio : fopen, fclose, fwrite;
    failed("asked.ask", why, sessionId, more);
    if (kind != Kind.quiz) return 0;
    auto path = besideTheSessionKey(sessionId, NOT_ON_THE_PHONE, key);
    auto f = path is null ? null : fopen(path, "wb");
    if (f is null) return 0;
    fwrite(why.ptr, 1, why.length, f);
    fwrite(more.ptr, 1, more.length, f);
    fclose(f);
    return 0;
}

private __gshared bool dialogDismissed;
private extern (C) void onDismissed(int) nothrow @nogc { dialogDismissed = true; }

// 「[Fable 5.2] Set once a hook waits on the person: its time is theirs, and not a hook's (hookrun).」
__gshared bool waitedOnThePerson;

// 「[Fable 5.2] The yes the terminal gave, as laye keeps an answer: by the ask's own words.」
private const(char)[] yesTo(const(char)[] words) {
    __gshared ZBufOf!8192 o;
    o.reset();
    o.put(`{"`);
    putText(o, words);
    o.put(`":"` ~ YES ~ `"}`);
    return o.over ? null : o.slice();
}

int askOnThePhone(const(char)[] input, const(char)[] sessionId) {
    import core.stdc.time : time;
    import core.stdc.stdio : stdout, fputs, fflush, fopen, fclose, fwrite, remove;
    import core.stdc.string : strlen;
    import core.sys.posix.signal : sigaction, sigaction_t, sigemptyset, SIGTERM, SIGHUP, SIGINT;
    import core.sys.posix.unistd : sleep, getppid, access, F_OK;
    import libjsonc : parseJson, jsonField, json_object_put;
    import naming : sessionKeyFile, keptName;
    import nodeconfig : nodeHere;
    import parse : extractToolName, extractToolInputRegion;

    auto kind = kindOf(extractToolName(input));
    auto toolInput = extractToolInputRegion(input);
    auto key = askKey(extractToolName(input), toolInput);
    if (key == 0) return notOnThePhone("Claude Code handed ground nothing to ask", sessionId, kind, key);

    sigaction_t act;
    act.sa_handler = &onDismissed;
    sigemptyset(&act.sa_mask);
    sigaction(SIGTERM, &act, null);
    // "there si something stuck on my phone"
    // 「[Fable 5.2] A terminal that closes ends the hook with SIGHUP, which said nothing to laye: on 2026-12-28」
    // 「[Fable 5.2] an ask of a closed session stood on the phone, and laye started it again at its five hours.」
    sigaction(SIGHUP, &act, null);
    sigaction(SIGINT, &act, null);
    auto claudeCode = getppid();
    waitedOnThePerson = true;

    // 「[Opus 5.6] The same words allowed before, and never seen to run or to be refused: this is another ask.」
    char[128] before = 0;
    taken(besideTheSessionKey(sessionId, ALLOWED_ON_THE_PHONE, key), before[]);

    // 「[Fable 5.2] Kept beside the session key from the start, empty until the ask is at laye: PostToolUse」
    // 「[Fable 5.2] takes it, and that is the tool having run, so the terminal answered.」
    __gshared ZBuf file;
    bool kept;
    if (auto beside = besideTheSessionKey(sessionId, ON_THE_PHONE, key)) {
        file.put(beside[0 .. strlen(beside)]);
        if (auto f = fopen(file.ptr(), "wb")) {
            fclose(f);
            kept = true;
        }
    }
    bool toolRan() { return kept && access(file.ptr(), F_OK) != 0; }
    void forget() { if (kept) remove(file.ptr()); }

    // "if i dont answer in like 4 minutes"
    auto terminal = Terminal(claudeCode, sessionId);
    foreach (second; 0 .. ON_THE_PHONE_AFTER_SECONDS) {
        if (!dialogDismissed) sleep(1);
        if (toolRan()) return 0;
        if (dialogDismissed || getppid() != claudeCode || terminal.answered()) {
            forget();
            return 0;
        }
    }

    auto here = nodeHere();
    auto signsWith = sessionKeyFile(sessionId);
    string unreachable = here.saidAt.length == 0 ? "ground names no laye here"
        : signsWith is null || access(signsWith, F_OK) != 0 ? "this session has no name at laye yet" : null;
    if (unreachable !is null) {
        forget();
        return notOnThePhone(unreachable, sessionId, kind, key);
    }

    __gshared Asks asks;
    __gshared Asking asking;
    char[256] called = 0;
    if (!askingOf(kind, input, toolInput, keptName(signsWith, here.saidAt, called[]), asks, asking)) {
        forget();
        return notOnThePhone("ground could not word what Claude Code asks", sessionId, kind, key);
    }

    __gshared Laye laye;
    laye.signsWith = signsWith;
    laye.url.put(here.saidAt);
    laye.url.put("/laye/asked");
    auto status = laye.ask(asking.slice());
    __gshared ZBuf id;
    if (status == 200) {
        auto said = parseJson(laye.said());
        id.put(text(said, "id"));
        if (said !is null) json_object_put(said);
    }
    if (id.len == 0) {
        forget();
        return notOnThePhone("laye did not take it: ", sessionId, kind, key, laye.said());
    }
    laye.url.put("/");
    laye.url.put(id.slice());

    auto f = kept ? fopen(file.ptr(), "wb") : null;
    if (f is null) failed("asked.kept", "the ask's id at laye was not kept: answered in the terminal, the phone still shows it", sessionId, id.slice());
    else { fwrite(id.data.ptr, 1, id.len, f); fclose(f); }

    bool toldUnreached;
    bool toldNotShown;
    auto askedAt = time(null);
    auto layeAskedAt = askedAt;
    while (true) {
        if (!dialogDismissed) sleep(ASK_AGAIN_AFTER_SECONDS);
        // 「[Fable 5.2] PostToolUse took the id and said it to laye.」
        if (toolRan()) return 0;
        // 「[Fable 5.2] A no is the SIGTERM, which may come a moment after the file says the dialog closed.」
        if (!dialogDismissed && getppid() == claudeCode && terminal.answered()) {
            sleep(1);
            if (!dialogDismissed) {
                // 「[Fable 5.2] A quiz's answers are PostToolUse's to say, which comes as it is answered.」
                if (kind == Kind.quiz) return 0;
                if (!laye.answeredHere(yesTo(asks.words.slice())))
                    failed("asked.answered", "laye was not told the terminal answered this: the phone still shows it", sessionId, laye.said());
                forget();
                return 0;
            }
        }
        if (dialogDismissed || getppid() != claudeCode) {
            // 「[Fable 5.2] laye first: a hook that is ended while it tells laye leaves the id for whoever comes next.」
            if (!laye.answeredHere(null))
                failed("asked.dismissed", "laye was not told this was dismissed: the phone still shows it", sessionId, laye.said());
            forget();
            return 0;
        }
        // 「[Opus 5.6] By the clock: a Mac that slept asks at once when it wakes.」
        auto now = time(null);
        if (now - layeAskedAt < asksLayeEvery(now - askedAt)) continue;
        layeAskedAt = now;
        status = laye.whatBecame();
        if (status == 404) {
            failed("asked.gone", "laye no longer knows this ask: it can only be answered in the terminal", sessionId, laye.said());
            return 0;
        }
        auto said = status == 200 ? parseJson(laye.said()) : null;
        scope (exit) if (said !is null) json_object_put(said);
        final switch (said is null ? Became.unread : whatBecameOf(said)) {
            case Became.waiting:
                toldUnreached = false;
                auto notShown = notShownOnThePhone(said);
                if (notShown.length && !toldNotShown)
                    failed("asked.not-shown", "this is asked at laye, and is not on the phone as it should be", sessionId, notShown);
                toldNotShown = notShown.length != 0;
                break;
            case Became.unread:
                if (!toldUnreached) failed("asked.unread", "laye did not say what became of this ask; it is asked again", sessionId, laye.said());
                toldUnreached = true;
                break;
            case Became.answeredInTheTerminal:
                return 0;
            case Became.declinedOnThePhone:
                forget();
                fputs(`{"hookSpecificOutput":{"hookEventName":"PermissionRequest","decision":{"behavior":"deny","message":"The person declined this on their phone."}}}` ~ "\n", stdout);
                fflush(stdout);
                return 0;
            case Became.answeredOnThePhone:
                __gshared Answer answer;
                if (!answerOf(kind, toolInput, jsonField(said, "answers"), asks, answer)) {
                    failed("asked.untaken", "the answer given on the phone could not be handed to Claude Code", sessionId, laye.said());
                    return 0;
                }
                forget();
                if (kind != Kind.quiz && allows(answer.slice())) allowedOnThePhone(sessionId, key, id.slice());
                fputs(answer.ptr(), stdout);
                fflush(stdout);
                return 0;
        }
    }
}

// "the phone did not tell me, the activity is still there."
//
// 「[Opus 5.6] Claude Code may refuse what a hook allowed: on 2026-12-29 a yes from the phone at 22:01:13 was」
// 「[Opus 5.6] refused at 22:03:16 by its own safety check. So a yes is kept until the tool is seen to run, which is」
// 「[Opus 5.6] PostToolUse or PostToolUseFailure, or until the batch it was in is over without that, which is a refusal.」
private bool allows(const(char)[] answer) {
    import libjsonc : parseJson, jsonField, json_object_put;
    auto v = parseJson(answer);
    if (v is null) return false;
    scope (exit) json_object_put(v);
    return text(jsonField(jsonField(v, "hookSpecificOutput"), "decision"), "behavior") == "allow";
}

private void allowedOnThePhone(const(char)[] sessionId, ulong key, const(char)[] id) {
    import core.stdc.stdio : fopen, fclose, fwrite;
    auto path = besideTheSessionKey(sessionId, ALLOWED_ON_THE_PHONE, key);
    auto f = path is null ? null : fopen(path, "wb");
    if (f is null) {
        failed("asked.allowed", "that this was allowed on the phone was not kept: refused after, the phone will not say so", sessionId, id);
        return;
    }
    fwrite(id.ptr, 1, id.length, f);
    fclose(f);
}

void ranAfterAll(const(char)[] input, const(char)[] sessionId) {
    import parse : extractToolName, extractToolInputRegion;
    char[128] kept = 0;
    taken(besideTheSessionKey(sessionId, ALLOWED_ON_THE_PHONE, askKey(extractToolName(input), extractToolInputRegion(input))), kept[]);
}

// 「[Opus 5.6] What a tool answered, as PostToolBatch has it: its text, or the texts of its content blocks.」
void answeredWith(json_object* response, ref ZBufOf!4096 o) {
    import libjsonc : json_object_get_type, json_type, json_object_array_length, json_object_array_get_idx;
    o.reset();
    if (response is null) return;
    if (json_object_get_type(response) != json_type.array) {
        o.put(clip(str(response), 4000));
        return;
    }
    foreach (i; 0 .. json_object_array_length(response)) {
        auto said = text(json_object_array_get_idx(response, i), "text");
        if (said.length == 0) continue;
        if (o.len > 0) o.put("\n");
        o.put(clip(said, 4000 - (o.len < 4000 ? o.len : 4000)));
    }
}

// 「[Opus 5.6] Every tool of the batch has its answer. One allowed on the phone that ran is not kept any more.」
void refusedAfterAll(const(char)[] input, const(char)[] sessionId) {
    import libjsonc : parseJson, jsonField, json_object_put, json_object_get_type, json_type,
        json_object_array_length, json_object_array_get_idx;
    import naming : sessionKeyFile;
    import nodeconfig : nodeHere;
    if (!anyKept(sessionId, ALLOWED_ON_THE_PHONE)) return;
    auto v = parseJson(input);
    if (v is null) {
        failed("asked.refused", "a batch did not read: what was allowed on the phone may have been refused, and the phone does not say so", sessionId, "");
        return;
    }
    scope (exit) json_object_put(v);
    auto calls = jsonField(v, "tool_calls");
    if (calls is null || json_object_get_type(calls) != json_type.array) return;
    foreach (i; 0 .. json_object_array_length(calls)) {
        auto call = json_object_array_get_idx(calls, i);
        char[128] kept = 0;
        auto id = taken(besideTheSessionKey(sessionId, ALLOWED_ON_THE_PHONE,
            askKey(text(call, "tool_name"), json(jsonField(call, "tool_input")))), kept[]);
        if (id.length == 0) continue;
        __gshared ZBufOf!4096 why;
        answeredWith(jsonField(call, "tool_response"), why);
        __gshared Laye laye;
        laye.signsWith = sessionKeyFile(sessionId);
        laye.url.reset();
        laye.url.put(nodeHere().saidAt);
        laye.url.put("/laye/asked/");
        laye.url.put(id);
        if (!laye.refusedAfter(why.slice()))
            failed("asked.refused", "laye was not told this was refused after the phone allowed it: the phone does not say so", sessionId, laye.said());
    }
}

// 「[Fable 5.2] What the file at path held, and whether it stood; it is taken away.」
private const(char)[] taken(const(char)* path, char[] into) {
    import core.stdc.stdio : fopen, fclose, fread, remove;
    auto f = path is null ? null : fopen(path, "rb");
    if (f is null) return null;
    auto n = fread(into.ptr, 1, into.length, f);
    fclose(f);
    remove(path);
    return into[0 .. n];
}

// 「[Fable 5.2] Whether anything of an ask is kept beside this session's key, so a PostToolUse with none」
// 「[Fable 5.2] reads no further.」
bool anyKept(const(char)[] sessionId, const(char)[] only = null) {
    import core.stdc.string : strlen;
    import core.sys.posix.dirent : opendir, readdir, closedir;
    import naming : sessionKeyFile;
    auto at = sessionKeyFile(sessionId);
    if (at is null) return false;
    __gshared ZBuf beside;
    beside.reset();
    beside.put(at[0 .. strlen(at) - "key".length]);
    auto dir = opendir(beside.ptr());
    if (dir is null) return false;
    scope (exit) closedir(dir);
    for (auto entry = readdir(dir); entry !is null; entry = readdir(dir)) {
        auto name = entry.d_name[0 .. strlen(entry.d_name.ptr)];
        if (only.length > 0) {
            if (name.length > only.length && name[0 .. only.length] == only) return true;
            continue;
        }
        if (name.length > ALLOWED_ON_THE_PHONE.length && name[0 .. ALLOWED_ON_THE_PHONE.length] == ALLOWED_ON_THE_PHONE) return true;
        if (name.length > ON_THE_PHONE.length && name[0 .. ON_THE_PHONE.length] == ON_THE_PHONE) return true;
        if (name.length > NOT_ON_THE_PHONE.length && name[0 .. NOT_ON_THE_PHONE.length] == NOT_ON_THE_PHONE) return true;
    }
    return false;
}

bool saidWhyNotOnThePhone(const(char)[] input, const(char)[] sessionId) {
    import core.stdc.stdio : stdout, fputs;
    import parse : extractToolInputRegion, writeJsonString;
    __gshared char[4096] kept = 0;
    auto why = taken(besideTheSessionKey(sessionId, NOT_ON_THE_PHONE, questionsKey(extractToolInputRegion(input))), kept[]);
    if (why.length == 0) return false;
    fputs(`{"systemMessage":"This question was not on your phone: `, stdout);
    writeJsonString(why);
    fputs("\"}\n", stdout);
    return true;
}

// 「[Fable 5.2] The tool ran, so its ask was answered in the terminal: a hook that still waits is told by its」
// 「[Fable 5.2] file being gone, and laye is told where the ask stood on the phone.」
void answeredInTheTerminal(const(char)[] input, const(char)[] sessionId) {
    import libjsonc : parseJson, jsonField, json_object_put;
    import naming : sessionKeyFile;
    import nodeconfig : nodeHere;
    import parse : extractToolName, extractToolInputRegion, toolResponseRegion;
    import pii : jsonValue;

    auto kind = kindOf(extractToolName(input));
    char[128] kept = 0;
    auto id = taken(besideTheSessionKey(sessionId, ON_THE_PHONE, askKey(extractToolName(input), extractToolInputRegion(input))), kept[]);
    if (id.length == 0) return;

    const(char)[] answers;
    json_object* answered;
    scope (exit) if (answered !is null) json_object_put(answered);
    if (kind == Kind.quiz) {
        auto response = toolResponseRegion(input);
        size_t at = 0;
        while (at < response.length && response[at] != '{') at++;
        answered = at < response.length ? parseJson(jsonValue(response[at .. $])) : null;
        answers = json(answered is null ? null : jsonField(answered, "answers"));
    } else {
        __gshared Asks asks;
        if (asksOf(input, asks)) answers = yesTo(asks.words.slice());
    }

    __gshared Laye laye;
    laye.signsWith = sessionKeyFile(sessionId);
    laye.url.put(nodeHere().saidAt);
    laye.url.put("/laye/asked/");
    laye.url.put(id);
    if (!laye.answeredHere(answers))
        failed("asked.answered", "laye was not told the terminal answered this: the phone still shows it", sessionId, laye.said());
}

// "a quiz, a permission prompt, a plan approval, a form from a connector"
//
// 「[Fable 5.2] Seen on 2.1.358, 2026-12-28: Claude Code shows a connector's form only after its Elicitation hook」
// 「[Fable 5.2] has ended, and takes no answer to an open form from a hook. Its Notification says elicitation_dialog」
// 「[Fable 5.2] while the form is open and elicitation_response once it is answered, and names neither the connector」
// 「[Fable 5.2] nor what it asks. So what the form asks is kept as the Elicitation hook hears it, the phone says after」
// 「[Fable 5.2] the 4 minutes that it waits, and it is answered at its terminal alone.」
enum FORM_ASKS = "form-asks";
enum FORM_ON_THE_PHONE = "form-asked";
enum DISMISS = "dismiss"; // 「[Fable 5.2] as laye's island says it (laye-front island.rs DISMISS)」
enum A_FORM = "A connector asks a form";

private bool beside(const(char)[] sessionId, const(char)[] name, ref ZBuf path) {
    import core.stdc.string : strlen;
    import naming : sessionKeyFile;
    auto at = sessionKeyFile(sessionId);
    if (at is null) return false;
    path.reset();
    path.put(at[0 .. strlen(at) - "key".length]);
    path.put(name);
    return !path.over;
}

// 「[Fable 5.2] What a form asks, as the person reads it: the connector by name, and its own words.」
bool formWords(const(char)[] hookInput, ref ZBufOf!2048 words) {
    import libjsonc : parseJson, json_object_put;
    words.reset();
    auto v = parseJson(hookInput);
    if (v is null) return false;
    scope (exit) json_object_put(v);
    auto server = text(v, "mcp_server_name");
    auto message = text(v, "message");
    if (server.length == 0 && message.length == 0) return false;
    words.put(server.length > 0 ? server : "A connector");
    words.put(" asks");
    if (message.length > 0) {
        words.put(": ");
        words.put(clip(message, WHAT_AT_MOST));
    } else {
        words.put(" a form");
    }
    return !words.over;
}

// 「[Fable 5.2] The form as laye asks a person: its one answer takes it off the phone, and answers nothing.」
bool formAskingOf(const(char)[] words, const(char)[] sessionName, ref Asking o) {
    o.reset();
    o.put(`{"questions":[{"question":"`);
    putText(o, words.length > 0 ? words : A_FORM);
    o.put(`","header":"Form","options":[{"label":"` ~ DISMISS ~ `","description":"It is answered at the terminal of `);
    putText(o, sessionName);
    o.put(`."}],"multiSelect":false}]}`);
    return !o.over;
}

// 「[Fable 5.2] How a form was answered, of Claude Code's own words for it: accept, decline or cancel.」
const(char)[] formAnswer(const(char)[] hookInput, char[] into) {
    import libjsonc : parseJson, json_object_put;
    auto v = parseJson(hookInput);
    if (v is null) return null;
    scope (exit) json_object_put(v);
    auto message = text(v, "message");
    auto from = message.length;
    while (from > 0 && message[from - 1] != ' ') from--;
    auto word = message[from .. $];
    if (word.length == 0 || word.length > into.length) return null;
    foreach (c; word) if (c < 'a' || c > 'z') return null;
    foreach (i, c; word) into[i] = c;
    return into[0 .. word.length];
}

const(char)[] notificationType(const(char)[] hookInput, char[] into) {
    import libjsonc : parseJson, json_object_put;
    auto v = parseJson(hookInput);
    if (v is null) return null;
    scope (exit) json_object_put(v);
    auto type = text(v, "notification_type");
    if (type.length > into.length) return null;
    foreach (i, c; type) into[i] = c;
    return into[0 .. type.length];
}

// 「[Fable 5.2] The Elicitation hook: a form is about to open. What it asks is kept, and it opens.」
void formAsks(const(char)[] input, const(char)[] sessionId) {
    import core.stdc.stdio : fopen, fclose, fwrite;
    formAnswered(null, sessionId);
    __gshared ZBufOf!2048 words;
    __gshared ZBuf file;
    if (!formWords(input, words) || !beside(sessionId, FORM_ASKS, file)) return;
    auto f = fopen(file.ptr(), "wb");
    if (f is null) {
        failed("asked.form", "what the form asks was not kept: the phone will not say what it is", sessionId, words.slice());
        return;
    }
    fwrite(words.data.ptr, 1, words.len, f);
    fclose(f);
}

// 「[Fable 5.2] The form was answered at its terminal: laye is told where it stood on the phone.」
void formAnswered(const(char)[] input, const(char)[] sessionId) {
    import core.stdc.stdio : remove;
    import naming : sessionKeyFile;
    import nodeconfig : nodeHere;
    __gshared ZBuf file;
    char[2048] asksKept = 0;
    char[128] idKept = 0;
    char[32] how = 0;
    if (!beside(sessionId, FORM_ASKS, file)) return;
    auto words = taken(file.ptr(), asksKept[]);
    if (!beside(sessionId, FORM_ON_THE_PHONE, file)) return;
    auto id = taken(file.ptr(), idKept[]);
    if (id.length == 0) return;

    auto answer = input.length > 0 ? formAnswer(input, how[]) : null;
    __gshared ZBufOf!8192 answers;
    answers.reset();
    answers.put(`{"`);
    putText(answers, words.length > 0 ? words : A_FORM);
    answers.put(`":"`);
    putText(answers, answer.length > 0 ? answer : "answered");
    answers.put(`"}`);

    __gshared Laye laye;
    laye.signsWith = sessionKeyFile(sessionId);
    laye.url.reset();
    laye.url.put(nodeHere().saidAt);
    laye.url.put("/laye/asked/");
    laye.url.put(id);
    if (!laye.answeredHere(answers.slice()))
        failed("asked.form.answered", "laye was not told the terminal answered this form: the phone still shows it", sessionId, laye.said());
}

// "if i dont answer in like 4 minutes"
//
// 「[Fable 5.2] The Notification that a form is open. The phone is told once the 4 minutes are over and it is」
// 「[Fable 5.2] still open; then this ends, and the Notification that it was answered takes it off the phone.」
int formOnThePhone(const(char)[] sessionId) {
    import core.stdc.stdio : fopen, fclose, fwrite, fread, remove;
    import core.sys.posix.fcntl : open, O_WRONLY, O_CREAT, O_EXCL;
    import core.sys.posix.signal : sigaction, sigaction_t, sigemptyset, SIGTERM, SIGHUP, SIGINT;
    import core.sys.posix.sys.stat : stat, stat_t;
    import core.sys.posix.unistd : sleep, getppid, access, close, F_OK;
    import core.stdc.time : time;
    import libjsonc : parseJson, json_object_put;
    import lineage : mtimeOf;
    import naming : sessionKeyFile, keptName;
    import nodeconfig : nodeHere;

    __gshared ZBuf file;
    if (!beside(sessionId, FORM_ON_THE_PHONE, file)) return 0;
    // 「[Fable 5.2] One waits a form. A file left empty by one that ended early is taken over.」
    stat_t st;
    if (stat(file.ptr(), &st) == 0) {
        if (st.st_size > 0 || time(null) - mtimeOf(file.ptr()) <= ON_THE_PHONE_AFTER_SECONDS + 60) return 0;
        remove(file.ptr());
    }
    auto fd = open(file.ptr(), O_WRONLY | O_CREAT | O_EXCL, 384);
    if (fd < 0) return 0;
    close(fd);

    sigaction_t act;
    act.sa_handler = &onDismissed;
    sigemptyset(&act.sa_mask);
    sigaction(SIGTERM, &act, null);
    sigaction(SIGHUP, &act, null);
    sigaction(SIGINT, &act, null);
    auto claudeCode = getppid();
    waitedOnThePerson = true;

    auto terminal = Terminal(claudeCode, sessionId);
    foreach (second; 0 .. ON_THE_PHONE_AFTER_SECONDS) {
        if (!dialogDismissed) sleep(1);
        if (access(file.ptr(), F_OK) != 0) return 0;
        if (dialogDismissed || getppid() != claudeCode || terminal.answered()) {
            remove(file.ptr());
            return 0;
        }
    }

    auto here = nodeHere();
    auto signsWith = sessionKeyFile(sessionId);
    string unreachable = here.saidAt.length == 0 ? "ground names no laye here"
        : signsWith is null || access(signsWith, F_OK) != 0 ? "this session has no name at laye yet" : null;
    if (unreachable !is null) {
        remove(file.ptr());
        failed("asked.form", unreachable, sessionId, "");
        return 0;
    }

    char[2048] asksKept = 0;
    const(char)[] words;
    __gshared ZBuf asksFile;
    if (beside(sessionId, FORM_ASKS, asksFile)) {
        if (auto f = fopen(asksFile.ptr(), "rb")) {
            words = asksKept[0 .. fread(asksKept.ptr, 1, asksKept.length, f)];
            fclose(f);
        }
    }

    __gshared Asking asking;
    char[256] called = 0;
    if (!formAskingOf(words, keptName(signsWith, here.saidAt, called[]), asking)) {
        remove(file.ptr());
        failed("asked.form", "ground could not word what the form asks", sessionId, words);
        return 0;
    }

    __gshared Laye laye;
    laye.signsWith = signsWith;
    laye.url.reset();
    laye.url.put(here.saidAt);
    laye.url.put("/laye/asked");
    auto status = laye.ask(asking.slice());
    __gshared ZBuf id;
    id.reset();
    if (status == 200) {
        auto said = parseJson(laye.said());
        id.put(text(said, "id"));
        if (said !is null) json_object_put(said);
    }
    if (id.len == 0) {
        remove(file.ptr());
        failed("asked.form", "laye did not take the form: ", sessionId, laye.said());
        return 0;
    }
    // 「[Fable 5.2] Answered at the terminal while laye was asked: laye is told at once.」
    auto f = access(file.ptr(), F_OK) == 0 ? fopen(file.ptr(), "wb") : null;
    if (f is null) {
        laye.url.put("/");
        laye.url.put(id.slice());
        if (!laye.answeredHere(`{"` ~ A_FORM ~ `":"answered"}`))
            failed("asked.form.answered", "laye was not told the terminal answered this form: the phone still shows it", sessionId, laye.said());
        return 0;
    }
    fwrite(id.data.ptr, 1, id.len, f);
    fclose(f);
    return 0;
}
