module control_handlers_test;

import control_handlers : containsUnanalyzableShell, countAndChains;

// --- containsUnanalyzableShell ---
// True when the command contains a shell construct Claude Code's Bash
// allowlist matcher cannot statically decompose (control flow, substitution,
// heredocs). Plain command sequences and simple pipes remain false — those
// are decomposable, so they don't trip the "cannot be statically analyzed"
// halt.

// Plain commands — false.
static assert(!containsUnanalyzableShell("git status"));
static assert(!containsUnanalyzableShell("ls -la"));
static assert(!containsUnanalyzableShell("cargo test"));

// Simple pipe — false. Pipes decompose.
static assert(!containsUnanalyzableShell("ls | grep foo"));

// Simple && chain — false here. Chain depth is a separate concern
// (countAndChains). This helper only catches the unanalyzable shapes.
static assert(!containsUnanalyzableShell("git add file && git commit -m 'msg'"));

// $(...) command substitution — true.
static assert(containsUnanalyzableShell("echo $(date)"));
static assert(containsUnanalyzableShell(`s=$(gh run view 123 --json status)`));

// while — true.
static assert(containsUnanalyzableShell("while true; do sleep 1; done"));
static assert(containsUnanalyzableShell("while read line; do echo $line; done"));

// for — true.
static assert(containsUnanalyzableShell("for i in *.md; do echo $i; done"));

// if [ — true.
static assert(containsUnanalyzableShell("if [ -f x ]; then y; fi"));

// case — true.
static assert(containsUnanalyzableShell("case $x in a) echo a;; esac"));

// heredoc — true.
static assert(containsUnanalyzableShell("cat <<EOF\ndata\nEOF"));

// until — true.
static assert(containsUnanalyzableShell("until ping -c1 host; do sleep 1; done"));

// A quoted argument is data, not shell. A commit message is the case that
// found this: ordinary English carries "for ", "while " and "case " constantly,
// and scanning through the quotes rejected the message for its prose.
static assert(!containsUnanalyzableShell(`git commit -m "for the whole command"`));
static assert(!containsUnanalyzableShell(`git commit -m "a while later, in case"`));
static assert(!containsUnanalyzableShell("git commit -m 'until it lands'"));

// Single quotes suppress substitution, so $( inside them is data too.
static assert(!containsUnanalyzableShell(`echo 'costs $(five)'`));

// Double quotes do not. $( still interpolates there, so it still counts.
static assert(containsUnanalyzableShell(`echo "today is $(date)"`));

// An unbalanced quote must not swallow the rest of the command.
static assert(containsUnanalyzableShell(`echo "unclosed && for i in *; do x; done`));

// --- countAndChains ---
// Number of top-level "&&" separators in the command. Used to enforce a
// "deep chain" threshold — pbt controls treat count >= N as too deep.

static assert(countAndChains("git status") == 0);
static assert(countAndChains("a && b") == 1);
static assert(countAndChains("a && b && c") == 2);
static assert(countAndChains("a && b && c && d") == 3);

// Single & (background) does not count.
static assert(countAndChains("a & b") == 0);

// && inside a quoted string still counts for now — v1 doesn't parse
// quoting. A false positive here is a nudge, not a wrong-shape halt,
// so it's tolerable until evidence justifies quote-aware parsing.

// 「[Opus 5.5] --- commandNamesPerson ---」
// "A git or gh command is refused when its own text, or a file it commits,
// carries a mail address, IP address, phone number, postal code or street.
// Every other command runs exactly as written, with nothing rewritten."
// "so development continues frictionless"

import control_handlers : namedIn;

static immutable string[1] ALLOWED = ["tim@example.com"];

enum AT = "@";
enum GMAIL = "someone" ~ AT ~ "gmail.com";
enum POST = "1234" ~ " AB";

bool says(const(char)[] text, const(char)[] want) {
    char[256] buf = 0;
    auto got = namedIn(text, ALLOWED[], buf[]);
    return got !is null && got == want;
}

bool clean(const(char)[] text) {
    char[256] buf = 0;
    return namedIn(text, ALLOWED[], buf[]) is null;
}

unittest {
    // 「[Opus 5.5] What a git or gh command carries is said, so the command is refused by it.」
    assert(says("gh pr create --body 'write to " ~ GMAIL ~ "'", "1 mail address"));
    assert(says("git commit -m 'office at " ~ POST ~ " Amsterdam'", "1 postal code"));
    // 「[Opus 5.5] A fixture is no person.」
    assert(clean("gh pr create --body 'write to tim@example.com'"));
    assert(clean("git commit -m 'plain words'"));
}

unittest {
    // 「[Opus 5.5] The matcher hands a check the segment, not the hook's JSON; the」
    // 「[Opus 5.5] command's whole text is the hook's (g_input). A body split over lines」
    // 「[Opus 5.5] is one command and many segments.」
    import control_handlers : commandNamesPerson, g_input;
    g_input = `{"tool_name":"Bash","tool_input":{"command":"gh pr create --body 'line one\nwrite to ` ~ GMAIL ~ `'"}}`;
    auto v = commandNamesPerson("/tmp", "gh pr create --body 'line one");
    assert(v.fired, "the mail address on the body's second line refuses the command");
    g_input = `{"tool_name":"Bash","tool_input":{"command":"gh pr list"}}`;
    assert(!commandNamesPerson("/tmp", "gh pr list").fired);
    g_input = null;
}

// 「[Opus 5.6] --- pushNamesPerson ---」
// 「[Opus 5.6] A branch the remote has not seen, on a main that went on without it: what main took out since is」
// 「[Opus 5.6] no line the branch adds. On 2026-12-30 a push was refused over four such lines, in files neither」
// 「[Opus 5.6] the branch nor the one it stands on had touched.」
unittest {
    import control_handlers : pushNamesPerson;
    import libgit2_test : scratch, sh;
    auto root = scratch("push-behind");
    auto r = root.text();
    void git(A...)(A args) { sh("git -C '", r, "' -c user.name=ground -c user.email='", ALLOWED[0], "' ", args); }

    sh("git init -q -b main '", r, "'");
    sh("printf 'write to " ~ GMAIL ~ "\\n' > '", r, "/people.txt'");
    git("add people.txt");
    git("commit -q -m c1");
    git("checkout -q -b behind");
    sh("printf 'an apple\\n' > '", r, "/fruit.txt'");
    git("add fruit.txt");
    git("commit -q -m c2");
    git("checkout -q main");
    sh("printf 'write to nobody\\n' > '", r, "/people.txt'");
    git("add people.txt");
    git("commit -q -m c3");
    git("update-ref refs/remotes/origin/main main");
    git("checkout -q behind");
    assert(!pushNamesPerson(r, "git push -u origin behind").fired, "what main took out is not added by the branch");

    // 「[Opus 5.6] An address the branch does add is refused, in a commit before its last too.」
    sh("printf 'and to " ~ GMAIL ~ "\\n' >> '", r, "/fruit.txt'");
    git("add fruit.txt");
    git("commit -q -m c4");
    sh("printf 'a pear\\n' > '", r, "/more.txt'");
    git("add more.txt");
    git("commit -q -m c5");
    auto v = pushNamesPerson(r, "git push -u origin behind");
    assert(v.fired && v.observed == "push refused: an added line carries 1 mail address; write the fixture instead.", v.observed);

    // 「[Opus 5.6] A history that shares nothing with main began nowhere on it, and is read whole against it.」
    git("checkout -q --orphan alone");
    git("commit -q -m c6");
    assert(pushNamesPerson(r, "git push -u origin alone").fired, "a branch with no beginning on main is still read");
    sh("rm -rf '", r, "'");
}
