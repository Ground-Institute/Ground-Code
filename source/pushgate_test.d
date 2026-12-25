module pushgate_test;

// A push names its repository with -C; the gate reads that repository, not the
// directory the session stands in. The address is built from parts, so the
// source of this file carries none.

import libgit2_test : sh, scratch;
import matcher : checkAllCommands, MatchSet;

enum PAST_PRIVATE = "172.32." ~ "0.1";

// "Ground ships no controls: they are each user's own"
// 「[Opus 5.5] The gate is pushed-names-nobody: where an install's controls hold it, it reads the」
// 「[Opus 5.5] repository -C names; where they do not, nothing is asserted.」
bool holdsGate() {
    import sand.builtin : allScopes;
    foreach (ref sc; allScopes)
        foreach (ref c; sc.controls)
            if (c.name == "pushed-names-nobody") return true;
    return false;
}

bool refused(MatchSet set) {
    foreach (m; set.matches[0 .. set.count])
        if (m.control.name == "pushed-names-nobody") return true;
    return false;
}

static if (holdsGate())
unittest {
    auto repo = scratch("pushgate");
    auto r = repo.text();
    sh("git -C ", r, " init -q && printf '", PAST_PRIVATE, "\\n' > ", r, "/a.d && git -C ", r,
       " add a.d && git -C ", r, " -c user.name=t -c user.email=tim@example.com commit -q -m a");
    auto elsewhere = scratch("pushgate-cwd");

    auto push = scratch("cmd");
    push.n = 0;
    push.put("git -C ");
    push.put(r);
    push.put(" push");
    assert(refused(checkAllCommands(push.text(), elsewhere.text())), push.text());

    push.put(" origin --delete gone");
    assert(!refused(checkAllCommands(push.text(), elsewhere.text())), push.text());
}
