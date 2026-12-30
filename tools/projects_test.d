module projects_test;

import pbt.read : lineOf;
import projects : Project, readPbt;

// "right, i thought this part wasnt nicely done yet."

private enum orchard = "project {\n  path: \"/orchard\"\n  origin: \"alice/orchard\"\n}\n";

// 「[Opus 5.6] What wind reads of a project, and where a line written back into it goes: before its }.」
unittest {
    enum text = "project orchard {\n  origin: \"alice/orchard\"\n  path: \"/orchard\"\n  openapi: \"api.json\"\n"
        ~ "  control { name: \"n\" msg: \"}\" }\n}\ninclude \"/pears\"\n";
    auto got = readPbt(text);
    assert(!got.bad.any, got.bad.what);
    assert(got.projects.length == 1);
    auto p = got.projects[0];
    assert(p.path == "/orchard" && p.origin == "alice/orchard" && p.openapi == "api.json" && !p.env);
    assert(text[p.close .. $] == "}\ninclude \"/pears\"\n");
    assert(got.includes == ["/pears"]);
}

// 「[Opus 5.6] A brace in an eval's command opens nothing: the projects after it are read.」
unittest {
    auto got = readPbt("eval lit `print('{')` {\n  description: \"d\"\n}\n" ~ orchard);
    assert(!got.bad.any, got.bad.what);
    assert(got.projects.length == 1 && got.projects[0].path == "/orchard");
}

// 「[Opus 5.6] A project has an env when it holds the block, and not when a word in it holds the letters.」
unittest {
    assert(readPbt("project {\n  path: \"/a\"\n  env {\n    PORT: \"1\"\n  }\n}\n").projects[0].env);
    assert(!readPbt("project {\n  path: \"/a\"\n  # its environment\n}\n").projects[0].env);
    assert(!readPbt("project {\n  path: \"/a\"\n  org: envoy\n}\n").projects[0].env);
}

// 「[Opus 5.6] An include stands at the top. A line of a command that begins with the word is the command's.」
unittest {
    auto got = readPbt("eval lit `\n  include = \"/not/this\"\n` {\n  description: \"d\"\n}\ninclude \"/pears\"\n");
    assert(!got.bad.any, got.bad.what);
    assert(got.includes == ["/pears"]);
}

// 「[Opus 5.6] A project that says no path has none wind can walk, and one in a scope is not wind's.」
unittest {
    assert(readPbt("project {\n  origin: \"a/b\"\n}\nscope {\n  path: \"/x\"\n}\n").projects.length == 0);
}

// 「[Opus 5.6] What is wrong is said, and where, and nothing after it is guessed at.」
unittest {
    static struct Case { string text, what; size_t line; }
    foreach (c; [
        Case(orchard ~ "project {\n  path: \"/b\n}\n", "a quoted value is not closed", 6),
        Case(orchard ~ "project {\n  path: \"/b\"\n", "a block is not closed", 7),
        Case(orchard ~ "}\n", "a block is closed that was not opened", 5),
        Case("path: \"/a\"\n", "a field stands in no block", 1),
    ]) {
        auto got = readPbt(c.text);
        assert(got.bad.what == c.what, c.text);
        assert(lineOf(c.text, got.bad.at) == c.line, c.text);
    }
}

// "instead i would want to see that next to the file if you get what i mean, so it tracks as python in git"
unittest {
    enum text = "eval oneline {\n  description: \"d\"\n  file: \"oneline.py\"  # its Python\n}\n" ~ orchard;
    auto got = readPbt(text);
    assert(!got.bad.any, got.bad.what);
    assert(got.projects.length == 1);
    assert(got.evals.length == 1);
    auto e = got.evals[0];
    assert(e.name == "oneline" && e.file == "oneline.py");
    assert(text[e.open .. e.open + 2] == "{\n");
    assert(text[e.from .. e.to] == "file: \"oneline.py\"");
}

// 「[Opus 5.6] An eval's command is written in it or in its file, and the file is a .py in the same directory.」
unittest {
    static struct Case { string text, what; size_t line; }
    foreach (c; [
        Case("eval a `true` {\n  file: \"a.py\"\n}\n", "an eval has a command or a file, and this one has both", 2),
        Case("eval a {\n  description: \"d\"\n}\n", "an eval has a command or a file, and this one has neither", 1),
        Case("eval a {\n  file: \"a.py\"\n  file: \"b.py\"\n}\n", "an eval has one file, and this one names a second", 3),
        Case("eval a {\n  file: \"py/a.py\"\n}\n", "an eval's file is a .py next to its pbt, by its name", 2),
        Case("eval a {\n  file: \"a.sh\"\n}\n", "an eval's file is a .py next to its pbt, by its name", 2),
        Case("eval a {\n  file: \".py\"\n}\n", "an eval's file is a .py next to its pbt, by its name", 2),
        Case("eval a {\n  file: \"a b.py\"\n}\n", "an eval's file is a .py next to its pbt, by its name", 2),
        Case("eval a {\n  file: [\"a.py\"]\n}\n", "an eval's file is a .py next to its pbt, by its name", 2),
    ]) {
        auto got = readPbt(c.text);
        assert(got.bad.what == c.what, c.text ~ got.bad.what);
        assert(lineOf(c.text, got.bad.at) == c.line, c.text);
    }
}
