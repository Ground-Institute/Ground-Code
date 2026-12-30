module stop_test;

// The briefing is the agent's keep-going signal. A ritual performs in the
// checkout the work happened in, so a person's own session matched the row by
// directory and was handed the rite line once per turn while the rite slept.

import stop : briefThisSession;

static assert(briefThisSession("agent-1", "agent-1"));
static assert(!briefThisSession("mine", "agent-1"));

// Before an agent binds nobody carries it, so there is nobody to brief.
static assert(!briefThisSession("mine", ""));
static assert(!briefThisSession("", ""));

// "this is costly"
// Counted 2026-09-18 on q-deploy-1789717456: 186 Stops in 17 minutes answered
// with "rite 12 of 12: VERSIONS. It is met when this exits 0: " and nothing
// after the colon, 605 assistant turns, 83M tokens read. VERSIONS is run:
// only, and the block was waiting on a dispatch. The agent is kept going only
// when the rite it stands on asks something of it and nothing gates the rite;
// otherwise its Stop goes through, and the driver's note wakes it when a rite
// opens.
import stop : agentAsked;
static assert(agentAsked(true, false), "an eval to meet, nothing in the way");
static assert(!agentAsked(false, false), "run: only, or dispatch: — ground runs it");
static assert(!agentAsked(true, true), "the block waits on a dispatch, so does the rite");
static assert(!agentAsked(false, true));

// "it can just be removed, and instead its a sentry measure how it should be"
// 「[Fable 5.2] No control asks for a timing notice: the key is not in the grammar, and a pbt that says it is refused.」
import proto : parsePbt;
static assert(!__traits(compiles, () {
    enum asked = parsePbt(`
scope {
  event: "Stop"

  control {
    name: "ground-timing"
    timing: "true"
  }
}
`);
}));
static assert(__traits(compiles, () {
    enum silent = parsePbt(`
scope {
  event: "Stop"

  control {
    name: "ground-timing"
  }
}
`);
}));

// 「[Opus 5.5, Sonnet 5.5, Fable 5.2] PBT chooses the route; the default continues to block Stop.」
unittest {
    import proto : parsePbt, buildScopes;
    import stop : nextUserPrompt;
    import hooks : Control;
    enum parsed = parsePbt(`scope { event: "Stop" control {
        name: "background" stop: "teranos"
        handler_params { delivery: "next_user_prompt" }
        msg: "Account context"
    } }`);
    auto scopes = buildScopes(parsed, "Stop");
    assert(nextUserPrompt(scopes.items[0].controls[0]));
    Control ordinary;
    assert(!nextUserPrompt(ordinary));
}
