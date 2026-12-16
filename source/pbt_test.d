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
    auto got = all("later thing {\n  deep { x: 1 }\n}\nproject {\n  origin: \"a/b\"\n  serve { }\n}\n", n, bad);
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

// "like, mycelia woul define itself in pbt right?"
// "i accept serve"
// 「[Fable 5.2] A project says in serve that this machine serves it, and serve says nothing」
// 「[Fable 5.2] else: any field or block in it is refused, a branch to follow among them.」
unittest {
    size_t n;
    Bad bad;
    auto got = all("project {\n  origin: \"Ground-Institute/mycelia\"\n  serve {\n  }\n}\n", n, bad);
    assert(!bad.any, bad.what);
    assert(n == 1 && got[0].project.serve.present);

    got = all("project {\n  origin: \"a/b\"\n}\n", n, bad);
    assert(!got[0].project.serve.present);

    static struct Case { string text, what; size_t line; }
    static immutable cases = [
        Case("project {\n  origin: \"a/b\"\n  serve {\n    follows: \"ml-stack\"\n  }\n}\n", "a serve has no such field", 4),
        Case("project {\n  origin: \"a/b\"\n  serve {\n    program: \"x\"\n  }\n}\n", "a serve has no such field", 4),
        Case("project {\n  origin: \"a/b\"\n  serve {\n    program {\n    }\n  }\n}\n", "a serve has no such block", 4),
        Case("project {\n  serve {\n  }\n  serve {\n  }\n}\n", "a project serves once", 4),
        Case("project {\n  path: \"/p\"\n  serve {\n  }\n}\n", "a project that serves names its origin", 1),
    ];
    foreach (c; cases) {
        all(c.text, n, bad);
        assert(bad.any, c.text);
        assert(bad.what == c.what, c.text);
        assert(lineOf(c.text, bad.at) == c.line, c.text);
    }
}

// "and for Mycelia to be able to target a secondary branch for following besides main"
// "so the stacks wont actually die in a sense"
// 「[Opus 5.5] book: pbt-service」
enum servicing = `
project {
  origin: "o/thing"

  service devkq {
    path: "/var/lib/devkq-tree"
    follows: ["dev-qpsk-stack"]
  }

  service K {
    path: "/var/lib/qntx-tree"
    follows: ["k-stack"]
    requires {
      service_ran_hash devkq {
        health {
          get: "/health"
          status: 200
          for: "30s"
        }
      }
    }
  }
}
`;
static assert(countPbt(servicing).totalProjects == 1);
static assert(parsePbt(servicing).projects[0].origin == "o/thing");

// "developed according to spec, faithful to how projec { .. } is defined."
// 「[Opus 5.5] book: pbt-as-written」
enum asWritten = `
project {
  origin: "o/thing"

  service "devkq" {
    path: "/var/lib/devkq-tree"
    follows ["dev-qpsk-stack"]
  }

  service "K" {
    path: "/var/lib/qntx-tree"
    follows ["k-stack"]
    requires {
      service_ran_hash "devkq" {
        health {
          get: "/health"
          status: 200
          for: "30s"
        }
      }
    }
  }
}
`;
static assert(countPbt(asWritten).totalProjects == 1);
static assert(parsePbt(asWritten).projects[0].origin == "o/thing");

// 「[Opus 5.5] A list with no colon is read as one with a colon by every reader, in any block.」
enum colonless = "project \"named\" {\n  origin: \"o/thing\"\n  files [\"a\", \"b\"]\n  service \"x y\" {\n    follows [\"main\"]\n  }\n}\n";
static assert(countPbt(colonless).totalProjects == 1);
static assert(parsePbt(colonless).projects[0].origin == "o/thing");

unittest {
    size_t n;
    Bad bad;
    auto got = all(colonless, n, bad);
    assert(!bad.any, bad.what);
    assert(n == 1 && got[0].project.name == "named");
    auto s = got[0].project.services.list;
    assert(s.length == 1 && s[0].name == "x y" && s[0].followed == 1 && s[0].follows[0] == "main");
}

unittest {
    size_t n;
    Bad bad;
    auto got = all(asWritten, n, bad);
    assert(!bad.any, bad.what);
    assert(n == 1);
    auto s = got[0].project.services.list;
    assert(s.length == 2);
    assert(s[0].name == "devkq" && s[0].path == "/var/lib/devkq-tree");
    assert(s[0].followed == 1 && s[0].follows[0] == "dev-qpsk-stack" && !s[0].requires.present);
    assert(s[1].name == "K" && s[1].path == "/var/lib/qntx-tree");
    assert(s[1].followed == 1 && s[1].follows[0] == "k-stack");
    assert(s[1].requires.present && s[1].requires.ranBy == "devkq");
    auto h = s[1].requires.health;
    assert(h.present && h.get == "/health" && h.status == 200 && h.seconds == 30);
}

// 「[Opus 5.5] Every service is read with where it stands, the branches it follows in the order」
// 「[Opus 5.5] written, and what it requires; what a service cannot say is refused where it is said.」
unittest {
    size_t n;
    Bad bad;
    auto got = all(servicing, n, bad);
    assert(!bad.any, bad.what);
    assert(n == 1);
    auto s = got[0].project.services.list;
    assert(s.length == 2);
    assert(s[0].name == "devkq" && s[0].path == "/var/lib/devkq-tree");
    assert(s[0].followed == 1 && s[0].follows[0] == "dev-qpsk-stack" && !s[0].requires.present);
    assert(s[1].name == "K" && s[1].path == "/var/lib/qntx-tree");
    assert(s[1].followed == 1 && s[1].follows[0] == "k-stack");
    assert(s[1].requires.present && s[1].requires.ranBy == "devkq");
    auto h = s[1].requires.health;
    assert(h.present && h.get == "/health" && h.status == 200 && h.seconds == 30);

    got = all("project {\n  origin: \"Q/QNTX\"\n  service Q {\n    follows: [\"Q\", \"main\", qq-stack]\n  }\n}\n", n, bad);
    assert(!bad.any, bad.what);
    s = got[0].project.services.list;
    assert(s[0].followed == 3 && s[0].follows[0] == "Q" && s[0].follows[1] == "main" && s[0].follows[2] == "qq-stack");
    assert(s[0].path.length == 0);
    assert(s[0].healthyFor == 0);

    // 「[Opus 5.5] How long what stands answers healthy before another commit is put: Q's and K's.」
    got = all("project {\n  origin: \"Q/QNTX\"\n  service Q {\n    healthy_for: \"5m\"\n  }\n  service K {\n    healthy_for: \"9m\"\n  }\n}\n", n, bad);
    assert(!bad.any, bad.what);
    s = got[0].project.services.list;
    assert(s[0].healthyFor == 300 && s[1].healthyFor == 540);

    // "It defaults to 5% when not set."
    // 「[Opus 5.5] Not said is not 0%: what reads it knows which, and the default is its own.」
    assert(s[0].maxSteal == -1);
    got = all("project {\n  origin: \"Ground-Institute/mycelia\"\n  service mycelia {\n    max_steal: \"12%\"\n  }\n  service a {\n    max_steal: 0%\n  }\n  service b {\n    max_steal: \"100%\"\n  }\n}\n", n, bad);
    assert(!bad.any, bad.what);
    s = got[0].project.services.list;
    assert(s[0].maxSteal == 12 && s[1].maxSteal == 0 && s[2].maxSteal == 100);

    static struct Case { string text, what; size_t line; }
    static immutable cases = [
        Case("project {\n  origin: \"a/b\"\n  service {\n  }\n}\n", "a service has no name", 3),
        Case("project {\n  origin: \"a/b\"\n  service \"\" {\n  }\n}\n", "a service has no name", 3),
        Case("project {\n  origin: \"a/b\"\n  service \"x {\n  }\n}\n", "a quoted value is not closed", 3),
        Case("project {\n  origin: \"a/b\"\n  service x {\n  }\n  service x {\n  }\n}\n", "a project says a service once", 5),
        Case("project {\n  origin: \"a/b\"\n  service x {\n    follows: \"main\"\n  }\n}\n", "a service follows a list of branches", 4),
        Case("project {\n  origin: \"a/b\"\n  service x {\n    follows: []\n  }\n}\n", "a service follows a list of branches", 4),
        Case("project {\n  origin: \"a/b\"\n  service x {\n    program: \"p\"\n  }\n}\n", "a service has no such field", 4),
        Case("project {\n  origin: \"a/b\"\n  service x {\n    serve {\n    }\n  }\n}\n", "a service has no such block", 4),
        Case("project {\n  origin: \"a/b\"\n  service x {\n    requires {\n    }\n    requires {\n    }\n  }\n}\n", "a service requires once", 6),
        Case("project {\n  origin: \"a/b\"\n  service x {\n    requires {\n      service_ran_hash {\n      }\n    }\n  }\n}\n", "service_ran_hash names a service", 5),
        Case("project {\n  origin: \"a/b\"\n  service x {\n    requires {\n      branch {\n      }\n    }\n  }\n}\n", "requires has no such block", 5),
        Case("project {\n  origin: \"a/b\"\n  service x {\n    requires {\n      service_ran_hash x {\n      }\n    }\n  }\n}\n", "a service requires another", 3),
        Case("project {\n  origin: \"a/b\"\n  service x {\n    requires {\n      service_ran_hash y {\n      }\n    }\n  }\n}\n", "a service requires one its project does not name", 3),
        Case("project {\n  origin: \"a/b\"\n  service y {\n  }\n  service x {\n    requires {\n      service_ran_hash y {\n        health {\n          for: \"thirty\"\n        }\n      }\n    }\n  }\n}\n", "a duration is a number of s, m or h", 9),
        Case("project {\n  origin: \"a/b\"\n  service y {\n  }\n  service x {\n    requires {\n      service_ran_hash y {\n        health {\n          post: \"/\"\n        }\n      }\n    }\n  }\n}\n", "a health has no such field", 9),
        Case("project {\n  path: \"/p\"\n  service x {\n  }\n}\n", "a project that serves names its origin", 1),
        Case("project {\n  origin: \"a/b\"\n  service x {\n    healthy_for: \"five\"\n  }\n}\n", "a duration is a number of s, m or h", 4),
        Case("project {\n  origin: \"a/b\"\n  service x {\n    healthy_for: [\"5m\"]\n  }\n}\n", "a service is healthy for one duration", 4),
        Case("project {\n  origin: \"a/b\"\n  service x {\n    max_steal: \"5\"\n  }\n}\n", "a percentage is a whole number from 0% to 100%", 4),
        Case("project {\n  origin: \"a/b\"\n  service x {\n    max_steal: \"%\"\n  }\n}\n", "a percentage is a whole number from 0% to 100%", 4),
        Case("project {\n  origin: \"a/b\"\n  service x {\n    max_steal: \"101%\"\n  }\n}\n", "a percentage is a whole number from 0% to 100%", 4),
        Case("project {\n  origin: \"a/b\"\n  service x {\n    max_steal: \"-5%\"\n  }\n}\n", "a percentage is a whole number from 0% to 100%", 4),
        Case("project {\n  origin: \"a/b\"\n  service x {\n    max_steal: \"4294967301%\"\n  }\n}\n", "a percentage is a whole number from 0% to 100%", 4),
        Case("project {\n  origin: \"a/b\"\n  service x {\n    max_steal: \"2.5%\"\n  }\n}\n", "a percentage is a whole number from 0% to 100%", 4),
        Case("project {\n  origin: \"a/b\"\n  service x {\n    max_steal: [\"5%\"]\n  }\n}\n", "a service has one max_steal", 4),
    ];
    foreach (c; cases) {
        all(c.text, n, bad);
        assert(bad.any, c.text);
        assert(bad.what == c.what, c.what);
        assert(lineOf(c.text, bad.at) == c.line, c.text);
    }
}

// 「[Opus 5.5] The services of one origin said in two blocks are one project's: a name said in」
// 「[Opus 5.5] both is refused, as two paths of one origin are.」
unittest {
    import pbt.common : Project, gather, find;

    Project[4] kept;
    size_t n;
    Bad bad;
    auto r = Reader("project {\n  origin: \"a/b\"\n  service x {\n  }\n}\nproject {\n  origin: \"a/b\"\n  service y {\n  }\n}\n");
    assert(gather(r, kept[], n, bad), bad.what);
    auto ab = find(kept[0 .. n], "a/b");
    assert(ab !is null && ab.services.count == 2 && ab.services.all[1].name == "y");

    auto twice = Reader("project {\n  origin: \"a/b\"\n  service x {\n  }\n}\nproject {\n  origin: \"a/b\"\n  service x {\n  }\n}\n");
    n = 0;
    assert(!gather(twice, kept[], n, bad));
    assert(bad.what == "a project says a service once" && lineOf(twice.text, bad.at) == 8, bad.what);
}

// 「[Opus 5.5] ground reads service as the shared reader does.」
static assert(!__traits(compiles, { enum bad = parsePbt("project {\n  origin: \"a/b\"\n  service x {\n    follows: \"main\"\n  }\n}\n"); }));
static assert(!__traits(compiles, { enum bad = parsePbt("project {\n  origin: \"a/b\"\n  service x {\n    requires {\n      service_ran_hash y {\n      }\n    }\n  }\n}\n"); }));

// 「[Opus 5.5] A project is one thing by its origin, however many blocks say it. What they say」
// 「[Opus 5.5] is gathered, and two that say different things of one field are refused.」
unittest {
    import pbt.common : Project, gather, find;

    Project[4] kept;
    size_t n;
    Bad bad;
    auto r = Reader("project {\n  origin: \"a/b\"\n  path: \"/p\"\n}\nproject walk {\n  origin: \"a/b\"\n  org: O\n  serve {\n  }\n}\nproject {\n  path: \"/q\"\n}\nproject {\n  path: \"/q\"\n}\n");
    assert(gather(r, kept[], n, bad), bad.what);
    assert(n == 3, "one by its origin, and two that name none");
    auto ab = find(kept[0 .. n], "a/b");
    assert(ab !is null && ab.path == "/p" && ab.org == "O" && ab.serve.present);
    assert(find(kept[0 .. n], "c/d") is null);

    static struct Case { string text, what; size_t line; }
    static immutable cases = [
        Case("project {\n  origin: \"a/b\"\n  path: \"/p\"\n}\nproject {\n  origin: \"a/b\"\n  path: \"/q\"\n}\n", "two blocks of one origin say different paths", 5),
        Case("project {\n  origin: \"a/b\"\n  org: A\n}\nproject {\n  origin: \"a/b\"\n  org: B\n}\n", "two blocks of one origin say different orgs", 5),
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
  }
}
`;
static assert(countPbt(serving).totalProjects == 1);
static assert(parsePbt(serving).projects[0].origin == "Ground-Institute/mycelia");
static assert(!__traits(compiles, { enum bad = parsePbt("project {\n  origin: \"a/b\"\n  serve {\n    program: \"x\"\n  }\n}\n"); }));
static assert(!__traits(compiles, { enum bad = parsePbt("project {\n  origin: \"a/b\"\n  serve {\n    follows: \"x\"\n  }\n}\n"); }));
static assert(!__traits(compiles, { enum bad = parsePbt("project {\n  path: \"/p\"\n  serve {\n  }\n}\n"); }));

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

// 「[Fable 5.2] ground refuses what the shared reader refuses, read over the whole of its pbt.」
static assert(validateOrigins(serving).text() == "");
static assert(validateOrigins("project {\n  origin: \"a/b\"\n}\nproject x {\n  origin: \"a/b\"\n  serve {\n  }\n}\n").text() == "");
