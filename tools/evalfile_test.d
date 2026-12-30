module evalfile_test;

import evalfile : Folded, withFiles;
import pbt.read : lineOf;
import projects : readPbt;
import stamp : pbtEntry;

// "it's so hidden in the pbt itself, instead i would want to see that next to the file"
// "so it tracks as python in git and can enjoy linting rules and so on."

private enum PY = "import sys\nsys.exit(\"no page {\")\n";
private enum named = "eval oneline {\n  file: \"oneline.py\"\n  description: \"One line?\"\n}\n";
private enum inline = "eval oneline `\n  python3 - <<'PY'\n" ~ PY ~ "PY\n` {";

private Folded fold(string text, string[string] files, string pbt = "ideate.pbt", string origins = "", string repo = "alice/orchard") {
    return withFiles(pbt, text, origins, repo, (string name) => name in files ? files[name] : null);
}

// 「[Opus 5.6] The command is, byte for byte, the one that stood in the pbt when the Python was written in it.」
unittest {
    auto got = fold(named, ["oneline.py": PY]);
    assert(!got.bad.any, got.bad.what);
    assert(got.text[0 .. inline.length] == inline, got.text);
    auto said = readPbt(got.text);
    assert(!said.bad.any, said.bad.what);
    assert(said.evals.length == 1 && said.evals[0].file.length == 0, "the file is in, so nothing is left to put in");
}

// 「[Opus 5.6] The .py has a version of its own, the id git gives its bytes, and its text is kept under it.」
unittest {
    auto got = fold(named, ["oneline.py": "hello\n"]);
    enum stamp = "\n#py ce013625030ba8dba906f756967f9e9ca394464a alice/orchard oneline.py\n";
    bool found;
    foreach (i; 0 .. got.text.length - stamp.length) if (got.text[i .. i + stamp.length] == stamp) found = true;
    assert(found, got.text);
    assert(got.entries == pbtEntry("hello\n"));
}

// 「[Opus 5.6] A pbt that names no file is as it was written.」
unittest {
    enum text = "eval lit `true` {\n  description: \"d\"\n}\nproject {\n  path: \"/a\"\n}\n";
    auto got = fold(text, null);
    assert(!got.bad.any && got.text == text && got.entries.length == 0);
}

// 「[Opus 5.6] Two evals in one pbt, each with its own file.」
unittest {
    auto got = fold(named ~ "eval found {\n  description: \"Found?\"\n  file: \"found.py\"\n}\n",
        ["oneline.py": PY, "found.py": "print(1)\n"]);
    assert(!got.bad.any, got.bad.what);
    assert(got.entries == pbtEntry(PY) ~ pbtEntry("print(1)\n"), "in the order they are named");
    assert(got.text[0 .. inline.length] == inline);
    enum second = "eval found `\n  python3 - <<'PY'\nprint(1)\nPY\n` {";
    bool found;
    foreach (i; 0 .. got.text.length - second.length) if (got.text[i .. i + second.length] == second) found = true;
    assert(found, got.text);
}

// 「[Opus 5.6] Python whose last line has no end is given one, or the PY that closes it would be part of that line.」
unittest {
    auto got = fold(named, ["oneline.py": PY[0 .. $ - 1]]);
    assert(got.text[0 .. inline.length] == inline, got.text);
    assert(got.entries == pbtEntry(PY[0 .. $ - 1]), "the version is of the bytes as they are");
}

// "so a separate file would have to be built into the sand"
// 「[Opus 5.6] A node copies several repositories' files into one directory, each under a name that begins with」
// 「[Opus 5.6] whose it is (.origins). The .py is looked for under the beginning its pbt has, and said under its own name.」
unittest {
    enum origins = "machine- alice/laptop\nnode- bob/node\n";
    auto files = ["machine-oneline.py": PY, "node-oneline.py": "hello\n"];
    auto got = fold(named, files, "machine-ideate.pbt", origins, "");
    assert(got.entries == pbtEntry(PY));
    got = fold(named, files, "node-ideate.pbt", origins, "");
    assert(got.entries == pbtEntry("hello\n"));
    enum stamp = "#py ce013625030ba8dba906f756967f9e9ca394464a bob/node oneline.py\n";
    bool found;
    foreach (i; 0 .. got.text.length - stamp.length) if (got.text[i .. i + stamp.length] == stamp) found = true;
    assert(found, got.text);
}

// "so a separate file would have to be built into the sand"
// 「[Opus 5.6] What is wrong, in which file, and on which line of it.」
unittest {
    static struct Case { string py, file, what; size_t line; }
    foreach (c; [
        Case(null, "ideate.pbt", "oneline.py is not next to it", 2),
        Case("a = 1\nb = \"`\"\n", "oneline.py", "a backtick closes the command its eval holds it in", 2),
        Case("a = 1\nPY\nb = 2\n", "oneline.py", "a line that is only PY ends the Python there", 2),
        Case("a = 1\nPY", "oneline.py", "a line that is only PY ends the Python there", 2),
        Case("\n  \n", "oneline.py", "it holds no Python, and python3 answers yes to nothing", 1),
        Case("", "oneline.py", "it holds no Python, and python3 answers yes to nothing", 1),
    ]) {
        string[string] files;
        if (c.py !is null) files["oneline.py"] = c.py;
        auto got = fold(named, files);
        assert(got.bad.what == c.what, got.bad.what);
        assert(got.file == c.file, got.file);
        assert(lineOf(got.of, got.bad.at) == c.line, c.what);
    }
    auto got = fold(named, null, "machine-ideate.pbt", "machine- alice/laptop\n", "");
    assert(got.bad.what == "machine-oneline.py is not next to it", got.bad.what);
}
