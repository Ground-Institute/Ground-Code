module asked;

// "the next time i will be randomly facing a multiple choice question in a terminal screen in tmux on my laptop, while i am somewhere else"
// "it arrives to me on my phone / via laye / as a live activity / and i answer from my phone"
//
// 「[Opus 5.6] Claude Code shows the dialog while a PermissionRequest hook runs, and takes whichever answers」
// 「[Opus 5.6] first (2.1.358). It ends the hook with SIGTERM when the dialog is dismissed, and leaves it running」
// 「[Opus 5.6] when the dialog is answered: PostToolUse is what says that.」

import zbuf : ZBuf, ZBufOf;
import libjsonc : json_object;

enum ASK_AGAIN_AFTER_SECONDS = 3;
enum ANSWERED_IN_THE_TERMINAL = "its terminal"; // 「[Opus 5.6] as laye-said's asked_here names it」

enum ON_THE_PHONE = "asked-";
enum NOT_ON_THE_PHONE = "unasked-";

enum Became { waiting, answeredOnThePhone, declinedOnThePhone, answeredInTheTerminal, unread }

Became whatBecameOf(json_object* saidByLaye) {
    auto state = text(saidByLaye, "state");
    if (state == "waiting") return Became.waiting;
    if (state != "answered" && state != "denied") return Became.unread;
    if (text(saidByLaye, "by") == ANSWERED_IN_THE_TERMINAL) return Became.answeredInTheTerminal;
    return state == "answered" ? Became.answeredOnThePhone : Became.declinedOnThePhone;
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

private const(char)[] text(json_object* of, const(char)* name) {
    import libjsonc : jsonField, json_object_get_type, json_type, json_object_get_string, json_object_get_string_len;
    auto v = of is null ? null : jsonField(of, name);
    if (v is null || json_object_get_type(v) != json_type.string_) return null;
    return json_object_get_string(v)[0 .. json_object_get_string_len(v)];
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

    private int kept(H)(H r) {
        replied = r.len;
        if (r.status == 0) {
            replied = r.why().length < reply.length ? r.why().length : reply.length;
            reply[0 .. replied] = r.why()[0 .. replied];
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
private int notOnThePhone(string why, const(char)[] sessionId, ulong key, const(char)[] more = "") {
    import core.stdc.stdio : fopen, fclose, fwrite;
    failed("asked.ask", why, sessionId, more);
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

int askOnThePhone(const(char)[] input, const(char)[] sessionId) {
    import core.stdc.stdio : stdout, fputs, fflush, fopen, fclose, fwrite, remove;
    import core.sys.posix.signal : sigaction, sigaction_t, sigemptyset, SIGTERM;
    import core.sys.posix.unistd : sleep, getppid, access, F_OK;
    import libjsonc : parseJson, jsonField, json_object_put;
    import naming : sessionKeyFile;
    import nodeconfig : nodeHere;
    import parse : extractToolInputRegion;

    auto toolInput = extractToolInputRegion(input);
    auto key = questionsKey(toolInput);
    if (key == 0) return notOnThePhone("Claude Code handed ground no questions", sessionId, key);
    auto here = nodeHere();
    if (here.saidAt.length == 0) return notOnThePhone("ground names no laye here", sessionId, key);
    auto signsWith = sessionKeyFile(sessionId);
    if (signsWith is null || access(signsWith, F_OK) != 0) return notOnThePhone("this session has no name at laye yet", sessionId, key);

    sigaction_t act;
    act.sa_handler = &onDismissed;
    sigemptyset(&act.sa_mask);
    sigaction(SIGTERM, &act, null);
    auto claudeCode = getppid();

    __gshared Laye laye;
    laye.signsWith = signsWith;
    laye.url.put(here.saidAt);
    laye.url.put("/laye/asked");
    auto status = laye.ask(toolInput);
    __gshared ZBuf id;
    if (status == 200) {
        auto said = parseJson(laye.said());
        id.put(text(said, "id"));
        if (said !is null) json_object_put(said);
    }
    if (id.len == 0) return notOnThePhone("laye did not take it: ", sessionId, key, laye.said());
    laye.url.put("/");
    laye.url.put(id.slice());

    auto file = besideTheSessionKey(sessionId, ON_THE_PHONE, key);
    auto f = fopen(file, "wb");
    if (f is null) failed("asked.kept", "the question's id at laye was not kept: answered in the terminal, the phone still shows it", sessionId, id.slice());
    else { fwrite(id.data.ptr, 1, id.len, f); fclose(f); }

    bool toldUnreached;
    while (true) {
        if (!dialogDismissed) sleep(ASK_AGAIN_AFTER_SECONDS);
        if (dialogDismissed || getppid() != claudeCode) {
            remove(file);
            if (!laye.answeredHere(null))
                failed("asked.dismissed", "laye was not told this question was dismissed: the phone still shows it", sessionId, laye.said());
            return 0;
        }
        status = laye.whatBecame();
        if (status == 404) {
            failed("asked.gone", "laye no longer knows this question: it can only be answered in the terminal", sessionId, laye.said());
            return 0;
        }
        auto said = status == 200 ? parseJson(laye.said()) : null;
        scope (exit) if (said !is null) json_object_put(said);
        final switch (said is null ? Became.unread : whatBecameOf(said)) {
            case Became.waiting:
                toldUnreached = false;
                break;
            case Became.unread:
                if (!toldUnreached) failed("asked.unread", "laye did not say what became of this question; it is asked again", sessionId, laye.said());
                toldUnreached = true;
                break;
            case Became.answeredInTheTerminal:
                return 0;
            case Became.declinedOnThePhone:
                remove(file);
                fputs(`{"hookSpecificOutput":{"hookEventName":"PermissionRequest","decision":{"behavior":"deny","message":"The person declined this question on their phone."}}}` ~ "\n", stdout);
                fflush(stdout);
                return 0;
            case Became.answeredOnThePhone:
                __gshared Answer answer;
                if (!answerForClaudeCode(toolInput, json(jsonField(said, "answers")), answer)) {
                    failed("asked.untaken", "the answer given on the phone could not be handed to Claude Code", sessionId, laye.said());
                    return 0;
                }
                remove(file);
                fputs(answer.ptr(), stdout);
                fflush(stdout);
                return 0;
        }
    }
}

private const(char)[] taken(const(char)* path, char[] into) {
    import core.stdc.stdio : fopen, fclose, fread, remove;
    auto f = path is null ? null : fopen(path, "rb");
    if (f is null) return null;
    auto n = fread(into.ptr, 1, into.length, f);
    fclose(f);
    remove(path);
    return into[0 .. n];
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

void answeredInTheTerminal(const(char)[] input, const(char)[] sessionId) {
    import libjsonc : parseJson, jsonField, json_object_put;
    import naming : sessionKeyFile;
    import nodeconfig : nodeHere;
    import parse : extractToolInputRegion, toolResponseRegion;
    import pii : jsonValue;

    char[128] kept = 0;
    auto id = taken(besideTheSessionKey(sessionId, ON_THE_PHONE, questionsKey(extractToolInputRegion(input))), kept[]);
    if (id.length == 0) return;

    auto response = toolResponseRegion(input);
    size_t at = 0;
    while (at < response.length && response[at] != '{') at++;
    auto answered = at < response.length ? parseJson(jsonValue(response[at .. $])) : null;
    scope (exit) if (answered !is null) json_object_put(answered);

    __gshared Laye laye;
    laye.signsWith = sessionKeyFile(sessionId);
    laye.url.put(nodeHere().saidAt);
    laye.url.put("/laye/asked/");
    laye.url.put(id);
    if (!laye.answeredHere(json(answered is null ? null : jsonField(answered, "answers"))))
        failed("asked.answered", "laye was not told the terminal answered this question: the phone still shows it", sessionId, laye.said());
}
