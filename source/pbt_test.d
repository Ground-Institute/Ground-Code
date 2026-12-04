module pbt_test;

// "project is more common for use availability than just ground"

import pbt.read : Bad, lineOf, skip;
import pbt.common : Block, Kind, next, Reader;
import pbt.said : said = next;
import sacred_error : Origin, SacredError;
import proto : parsePbt, validateOrgs, validateOrigins;
import count : countPbt;

private Block[8] all(string text, out size_t n, out Bad bad) {
    Block[8] got;
    auto r = Reader(text);
    Block b;
    while (next(r, b, bad)) got[n++] = b;
    return got;
}

enum src = `
# a comment holding a quote " and a brace } and a tick ` ~ "`" ~ `
include "/somewhere"
qntx {
  url: "https://node.example" # a trailing } one
}
project one {
  path: "/src/one"
  origin: "Ground-Institute/one"
  org: Institute
  files: ["a}b", "c"]
  # it's the one with a " in its comment
  env { KEY: "}" }
  ritual walk { walk { pr: "{" } }
  attestation { subject: "s" attributes: { "a": [{"b": "}"}], "c": {} } }
  control.w { name: "n" arg: #kept msg: "m" }
}
org Institute {
  github: "https://github.com/Ground-Institute"
  actions_minutes: 2000
  administrator: teranos
  sentry { dsn: "https://tim@example.com/1" }
}
laye {
  url: "https://laye.example"
  org: Institute
}
scope {
  path: ["/a", "/b"]
  control { name: "x" msg: "{" }
  scope {
    project { origin: "Ground-Institute/two" }
  }
}
project { path: "/src/three" }
`;

// 「[Opus 5.5] What another program reads is what ground reads of the same text.」
unittest {
    size_t n;
    Bad bad;
    auto got = all(src, n, bad);
    assert(!bad.any, bad.what);
    assert(n == 5);

    assert(got[0].kind == Kind.project);
    assert(got[0].project.name == "one");
    assert(got[0].project.path == "/src/one");
    assert(got[0].project.origin == "Ground-Institute/one");
    assert(got[0].project.org == "Institute");

    assert(got[1].kind == Kind.org);
    assert(got[1].org.name == "Institute");
    assert(got[1].org.github == "https://github.com/Ground-Institute");
    assert(got[1].org.actionsMinutes == 2000);
    assert(got[1].org.administrator == "teranos");

    assert(got[2].kind == Kind.laye);
    assert(got[2].laye.url == "https://laye.example");
    assert(got[2].laye.org == "Institute");

    assert(got[3].project.origin == "Ground-Institute/two" && got[3].project.path == "");
    assert(got[4].project.path == "/src/three" && got[4].project.name == "");
}

// 「[Opus 5.5] A block this reader does not know is passed over, whatever is in it.」
unittest {
    size_t n;
    Bad bad;
    auto got = all("later thing {\n  deep { x: 1 }\n}\nproject {\n  origin: \"a/b\"\n  serve { follows: \"x\" }\n}\n", n, bad);
    assert(!bad.any, bad.what);
    assert(n == 1 && got[0].project.origin == "a/b");
}

// 「[Opus 5.5] What is wrong is said, and where. None of it stops the program.」
unittest {
    static struct Case { string text, what; size_t line; }
    static immutable cases = [
        Case("project {\n  path: \"/a\"\n", "a block is not closed", 3),
        Case("project {\n  path: \"/a\n", "a quoted value is not closed", 2),
        Case("project {\n  path: `/a\n", "a backtick value is not closed", 2),
        Case("project {\n  path \"/a\"\n}\n", "a field has no colon", 2),
        Case("project {\n  path:\n}\n", "a field has no value", 3),
        Case("project {\n  path: [\"/a\"]\n}\n", "a project says one path, one origin and one org", 2),
        Case("project {\n  files: [\"/a\"\n}\n", "a list is not closed", 2),
        Case("}\n", "a block is closed that was not opened", 1),
        Case("org {\n}\n", "an org has no name", 1),
        Case("org A {\n  githob: \"x\"\n}\n", "an org has no such field", 2),
        Case("laye {\n  invite: true\n}\n", "a laye has no such field", 2),
        Case("project {\n  scope { project { path: \"/b\" } }\n}\n", "a project stands in a project", 2),
        Case("path: \"/a\"\n", "a field stands in no block", 1),
        Case("project", "a block is not opened", 1),
    ];
    foreach (c; cases) {
        size_t n;
        Bad bad;
        all(c.text, n, bad);
        assert(bad.any, c.text);
        assert(bad.what == c.what, c.text);
        assert(lineOf(c.text, bad.at) == c.line, c.text);
    }
}

// 「[Opus 5.5] A reader that stopped does not go on to the next block.」
unittest {
    auto r = Reader("org {\n}\nproject {\n}\n");
    Block b;
    Bad bad;
    assert(!next(r, b, bad) && bad.any);
    assert(!next(r, b, bad) && bad.any);
}

// 「[Opus 5.5] Cut anywhere, the text is read to a block, its end, or why not.」
unittest {
    foreach (cut; 0 .. src.length) {
        size_t n;
        Bad bad;
        all(src[0 .. cut], n, bad);
        assert(n <= 5);
    }
}

// 「[Opus 5.5] The Error names the file, the line and what is wrong, and keeps the line whole.」
unittest {
    static size_t clock(char[] into) @nogc nothrow {
        enum at = "2026-12-03T22:00:00Z";
        into[0 .. at.length] = at;
        return at.length;
    }
    __gshared Origin here = Origin("test", &clock);
    auto r = Reader("project {\n  path \"/a\"\n}\n");
    Block b;
    SacredError why;
    scope (exit) why.release();
    assert(!said(r, b, "/etc/x.pbt", here, why));
    assert(why.made);
    assert(why.title == "/etc/x.pbt:2 was not read", why.title);
    assert(why.why == "a field has no colon", why.why);
    assert(why.raw == "  path \"/a\"", why.raw);

    auto fine = Reader("project {\n}\n");
    assert(said(fine, b, "/etc/x.pbt", here, why) && !why.made);
    assert(!said(fine, b, "/etc/x.pbt", here, why) && !why.made, "the end is not an error");
}

// 「[Opus 5.5] No quote or brace in a comment opens or closes anything.」
// 「[Opus 5.5] book: pbt-comments」
enum commented = `
project {
  path: "/p"
  env {
    # it's a "quote, and a } brace
    KEY: "v"
  }
  ritual walk {
    # one " and { here
    walk
  }
}
project {
  path: "/q"
}
`;
static assert(countPbt(commented).totalProjects == 2);
static assert(parsePbt(commented).projectCount == 2);

// 「[Opus 5.5] A sequence holds comments. A list that is a value holds none.」
private bool skipped(string s) {
    size_t pos;
    Bad bad;
    return skip(s, pos, bad) && s[pos .. $] == " rest";
}
static assert(skipped("flag: \"-m\"\n sequence [\n # a } and a \" here\n digits(1..2)\n ]\n} rest"));
static assert(skipped("sequence [\n repeat(0..3)[ literal(\"_\")\n # one }\n ]\n # two \"\n ]\n} rest"));
static assert(skipped("sequence [ oneof([#, b]) ] } rest"));
static assert(skipped("sequence [ oneof( [#] ) # a }\n ] } rest"));
static assert(skipped("a: [#b, \"}\"]\n} rest"));
static assert(skipped("attributes: { \"a\": [[1], {\"b\": \"}\"}] }\n} rest"));

// 「[Opus 5.5] Where a value begins, a # is the value's.」
static assert({
    string s = "a: #b\n} rest";
    size_t pos;
    Bad bad;
    return skip(s, pos, bad) && s[pos .. $] == " rest";
}());

// "mycelia defining itself in pbt"
// 「[Opus 5.5] A project says what it follows in serve. follows is all serve says yet:」
// 「[Opus 5.5] its other names are not settled, so any other field or block in it is refused.」
unittest {
    size_t n;
    Bad bad;
    auto got = all("project {\n  origin: \"Ground-Institute/mycelia\"\n  serve {\n    follows: \"ml-stack\"\n  }\n}\n", n, bad);
    assert(!bad.any, bad.what);
    assert(n == 1 && got[0].project.serve.present && got[0].project.serve.follows == "ml-stack");

    got = all("project {\n  origin: \"a/b\"\n}\n", n, bad);
    assert(!got[0].project.serve.present && got[0].project.serve.follows == "");

    static struct Case { string text, what; size_t line; }
    static immutable cases = [
        Case("project {\n  serve {\n  }\n}\n", "a serve names what it follows", 2),
        Case("project {\n  serve {\n    follows: \"a\"\n    program: \"x\"\n  }\n}\n", "a serve has no such field", 4),
        Case("project {\n  serve {\n    follows: \"a\"\n    program {\n    }\n  }\n}\n", "a serve has no such block", 4),
        Case("project {\n  serve {\n    follows: [\"a\"]\n  }\n}\n", "a serve follows one thing", 3),
        Case("project {\n  serve {\n    follows: \"a\"\n  }\n  serve {\n    follows: \"b\"\n  }\n}\n", "a project serves once", 5),
        Case("project {\n  path: \"/p\"\n  serve {\n    follows: \"a\"\n  }\n}\n", "a project that serves names its origin", 1),
    ];
    foreach (c; cases) {
        all(c.text, n, bad);
        assert(bad.any, c.text);
        assert(bad.what == c.what, c.text);
        assert(lineOf(c.text, bad.at) == c.line, c.text);
    }
}

// 「[Opus 5.5] A project is one thing by its origin, however many blocks say it. What they say」
// 「[Opus 5.5] is gathered, and two that say different things of one field are refused.」
unittest {
    import pbt.common : Project, gather, find;

    Project[4] kept;
    size_t n;
    Bad bad;
    auto r = Reader("project {\n  origin: \"a/b\"\n  path: \"/p\"\n}\nproject walk {\n  origin: \"a/b\"\n  org: O\n  serve {\n    follows: \"s\"\n  }\n}\nproject {\n  path: \"/q\"\n}\nproject {\n  path: \"/q\"\n}\n");
    assert(gather(r, kept[], n, bad), bad.what);
    assert(n == 3, "one by its origin, and two that name none");
    auto ab = find(kept[0 .. n], "a/b");
    assert(ab !is null && ab.path == "/p" && ab.org == "O" && ab.serve.follows == "s");
    assert(find(kept[0 .. n], "c/d") is null);

    static struct Case { string text, what; size_t line; }
    static immutable cases = [
        Case("project {\n  origin: \"a/b\"\n  path: \"/p\"\n}\nproject {\n  origin: \"a/b\"\n  path: \"/q\"\n}\n", "two blocks of one origin say different paths", 5),
        Case("project {\n  origin: \"a/b\"\n  org: A\n}\nproject {\n  origin: \"a/b\"\n  org: B\n}\n", "two blocks of one origin say different orgs", 5),
        Case("project {\n  origin: \"a/b\"\n  serve {\n    follows: \"x\"\n  }\n}\nproject {\n  origin: \"a/b\"\n  serve {\n    follows: \"y\"\n  }\n}\n", "two blocks of one origin say different follows", 7),
        Case("project {\n}\nproject {\n}\nproject {\n}\nproject {\n}\nproject {\n}\n", "more projects than there is room for", 9),
    ];
    foreach (c; cases) {
        auto rr = Reader(c.text);
        n = 0;
        assert(!gather(rr, kept[], n, bad), c.text);
        assert(bad.what == c.what, c.text);
        assert(lineOf(c.text, bad.at) == c.line, c.text);
    }
}

// 「[Opus 5.5] ground reads serve too, and refuses what the reader refuses: a pbt that says it is」
// 「[Opus 5.5] one that both read the same way.」
// 「[Opus 5.5] book: pbt-serve」
enum serving = `
project {
  origin: "Ground-Institute/mycelia"
  path: "/src/mycelia"

  serve {
    follows: "ml-stack"
  }
}
`;
static assert(countPbt(serving).totalProjects == 1);
static assert(parsePbt(serving).projects[0].origin == "Ground-Institute/mycelia");
static assert(!__traits(compiles, { enum bad = parsePbt("project {\n  origin: \"a/b\"\n  serve {\n    program: \"x\"\n  }\n}\n"); }));
static assert(!__traits(compiles, { enum bad = parsePbt("project {\n  path: \"/p\"\n  serve {\n    follows: \"x\"\n  }\n}\n"); }));

// 「[Opus 5.5] ground holds one origin to one path and one org as the reader does.」
static assert(validateOrgs(parsePbt("project {\n  origin: \"a/b\"\n  path: \"/p\"\n}\nproject {\n  origin: \"a/b\"\n}\nproject x {\n  origin: \"a/b\"\n  path: \"/p\"\n}\n")).text() == "");
static assert(validateOrgs(parsePbt("project {\n  origin: \"a/b\"\n  path: \"/p\"\n}\nproject {\n  origin: \"a/b\"\n  path: \"/q\"\n}\n")).text()
    == "project a/b: two blocks of one origin say different paths");
static assert(validateOrgs(parsePbt("org A {\n}\norg B {\n}\nproject {\n  origin: \"a/b\"\n  org: A\n}\nproject {\n  origin: \"a/b\"\n  org: B\n}\n")).text()
    == "project a/b: two blocks of one origin say different orgs");

// 「[Opus 5.5] What gather refuses is an Error that names the file and the line.」
unittest {
    import pbt.common : Project;
    import pbt.said : gather;

    static size_t clock(char[] into) @nogc nothrow {
        enum at = "2026-12-04T09:00:00Z";
        into[0 .. at.length] = at;
        return at.length;
    }
    __gshared Origin here = Origin("test", &clock);
    Project[4] kept;
    size_t n;
    SacredError why;
    scope (exit) why.release();
    auto r = Reader("project {\n  origin: \"a/b\"\n  path: \"/p\"\n}\nproject {\n  origin: \"a/b\"\n  path: \"/q\"\n}\n");
    assert(!gather(r, kept[], n, "/m/one.pbt", here, why));
    assert(why.title == "/m/one.pbt:5 was not read", why.title);
    assert(why.why == "two blocks of one origin say different paths", why.why);

    auto fine = Reader("project {\n  origin: \"a/b\"\n}\n");
    n = 0;
    assert(gather(fine, kept[], n, "/m/two.pbt", here, why) && !why.made && n == 1);
}

// 「[Opus 5.5] ground refuses what the shared reader refuses, read over the whole of its pbt:」
// 「[Opus 5.5] ground keeps nothing of serve, so two branches for one origin are found here.」
static assert(validateOrigins("project {\n  origin: \"a/b\"\n  serve {\n    follows: \"main\"\n  }\n}\nproject {\n  origin: \"a/b\"\n  serve {\n    follows: \"develop\"\n  }\n}\n").text()
    == "pbt line 7: two blocks of one origin say different follows");
static assert(validateOrigins(serving).text() == "");
static assert(validateOrigins("project {\n  origin: \"a/b\"\n}\nproject x {\n  origin: \"a/b\"\n  serve {\n    follows: \"s\"\n  }\n}\n").text() == "");
