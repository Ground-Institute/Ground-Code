module gates_test;

// "so there is no discussion"
// "i need to be able to say gates off"
// "and just have a model cruise"
// The latest `gates off` or `gates on` the person typed in a session decides;
// gates are on until one is said. Prompts are newest first.

import gates : gatesOffIn, isGatesOff, isGatesOn;

static assert(isGatesOff("gates off"));
static assert(isGatesOff("  Gates Off \n"));
static assert(!isGatesOff("gates off please, and then fix it"), "only the words alone");
static assert(isGatesOn("gates on"));

static assert(!gatesOffIn([]), "nothing said is gates on");
static assert(gatesOffIn(["gates off"]));
static assert(gatesOffIn(["fix the doc", "gates off"]), "it holds past later prompts");
static assert(!gatesOffIn(["gates on", "gates off"]), "the latest one said decides");
static assert(gatesOffIn(["gates off", "gates on"]));

// "can we make it somethng like a slahs command so its not spending a turn?"
// book: gates-isGatesOff
// The slash form is the same words, and either is answered by ground alone.
static assert(isGatesOff("/gates off"));
static assert(isGatesOn("/gates on"));
static assert(gatesOffIn(["/gates off"]));
static assert(!isGatesOff("/gates"), "the bare command says neither");

// "i typed gates off"
// "a reminder control fires"
// "it needs to not happen"
// "by the machinery that is already ther"
unittest {
    import controls : holdSand;
    import db : openDb, attestEventAt, attestationExists, sqlite3_close;
    import hooks : Control, Scope, cmd, defer, msg, posttool, stop, userprompt;
    import posttooluse : handlePostToolUse;
    import posttoolusefailure : handlePostToolUseFailure;
    import pretooluse : handlePreToolUse;
    import sand.builtin : builtinSand;
    import sand.view : Sand;
    import stop : handleStop;
    import userprompt : handleUserPromptSubmit;

    __gshared Control[1] prompted, replied, used, later, failed, mcp;
    prompted[0].name = "r-prompt"; prompted[0].userprompt = userprompt("willow"); prompted[0].msg = msg("m");
    replied[0].name = "r-stop"; replied[0].trigger = stop("willow"); replied[0].msg = msg("m");
    used[0].name = "r-used"; used[0].cmd = cmd("true"); used[0].msg = msg("m");
    later[0].name = "r-later"; later[0].cmd = cmd("true"); later[0].defer = defer(60, "m");
    failed[0].name = "r-failed"; failed[0].trigger = posttool("willow"); failed[0].msg = msg("m");
    mcp[0].name = "r-mcp"; mcp[0].msg = msg("m");
    static Scope[1] of(Control[] c) { Scope[1] s; s[0].controls = cast(typeof(s[0].controls)) c; return s; }
    __gshared Scope[1] sPrompt, sStop, sUsed, sLater, sFailed, sMcp;
    sPrompt = of(prompted[]); sStop = of(replied[]); sUsed = of(used[]);
    sLater = of(later[]); sFailed = of(failed[]); sMcp = of(mcp[]);
    sMcp[0].mcpTool = "willow";

    __gshared Sand reminding;
    reminding = builtinSand;
    reminding.userPrompt = sPrompt[];
    reminding.stop = sStop[];
    reminding.postToolUse = sUsed[];
    reminding.postToolUseDeferred = sLater[];
    reminding.postToolUseFailure = sFailed[];
    reminding.preToolUse = sMcp[];
    reminding.projectFiles = ["home/willow.nix"];
    holdSand(&reminding);
    scope (exit) holdSand(null);

    static immutable string[2][7] reminders = [
        ["GroundedUserPromptSubmit", "r-prompt"], ["GroundedStop", "r-stop"],
        ["GroundedStop", "unread-file-claim:home/willow.nix"],
        ["GroundedPostToolUse", "r-used"], ["GroundedPostToolUseDeferred", "r-later"],
        ["GroundedPostToolUseFailure", "r-failed"], ["GroundedPreToolUse", "r-mcp"],
    ];

    static void turn(string session) {
        handleUserPromptSubmit(`{"prompt":"the willow"}`, "/nonexistent", session);
        handlePreToolUse(`{"tool_name":"mcp__x__willow","tool_input":{}}`, "/nonexistent", session);
        handlePostToolUse(`{"tool_name":"Bash","tool_input":{"command":"true"},"tool_response":{"stdout":""}}`, "/nonexistent", session);
        handlePostToolUseFailure(`{"tool_name":"Bash","error":"the willow"}`, "/nonexistent", session);
        // 「[Opus 5.6] The first reminder a Stop says ends it, so the reply is stopped on twice.」
        foreach (i; 0 .. 2)
            handleStop(`{"last_assistant_message":"the willow is in home/willow.nix"}`, "/nonexistent", session);
    }

    auto db = openDb();
    assert(db !is null);
    attestEventAt(db, "UserPromptSubmit", "/nonexistent", "gates-off-turn", `{"prompt":"/gates off"}`, "2026-12-28T19:00:24Z", 1);
    sqlite3_close(db);
    // 「[Opus 5.6] The gates-off turn is read before the other runs: in one second and one process, a second」
    // 「[Opus 5.6] session's fire of the same control was not in the store.」
    turn("gates-off-turn");
    db = openDb();
    assert(db !is null);
    foreach (ref r; reminders)
        assert(!attestationExists(db, r[0], r[1], "gates-off-turn"), r[1] ~ " fired with gates off");
    sqlite3_close(db);

    turn("gates-on-turn");
    db = openDb();
    assert(db !is null);
    foreach (ref r; reminders)
        assert(attestationExists(db, r[0], r[1], "gates-on-turn"), r[1] ~ " fires with gates on");
    sqlite3_close(db);
}
