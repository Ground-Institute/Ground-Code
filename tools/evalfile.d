/// 「[Opus 5.6] evalfile — the Python an eval names, put into the sand by wind.」
module evalfile;

import pbt.read : Bad;
import projects : readPbt;
import stamp : pbtEntry, pyStamp, whose;

/// 「[Opus 5.6] A pbt with the Python of its evals in it, and each .py as it was read, under its version.」
/// 「[Opus 5.6] Where bad says something, file is the one that is wrong and of is what it holds.」
struct Folded {
    string text;
    string entries;
    string file;
    string of;
    Bad bad;
}

// "it's so hidden in the pbt itself, instead i would want to see that next to the file"
/// 「[Opus 5.6] file is the pbt as it stands in its directory; read gives a file beside it, null for one that is not there.」
Folded withFiles(string file, string text, string origins, string repo, scope string delegate(string name) read) {
    auto here = whose(origins, repo, file);
    auto begins = file[0 .. $ - here.name.length];
    Folded done;
    size_t at;
    foreach (e; readPbt(text).evals) {
        if (e.file.length == 0) continue;
        auto py = read(begins ~ e.file);
        if (py is null)
            return Folded(null, null, file, text, Bad(begins ~ e.file ~ " is not next to it", e.from));
        auto bad = unfit(py);
        if (bad.any) return Folded(null, null, begins ~ e.file, py, bad);
        done.text ~= text[at .. e.open] ~ "`" ~ commandOf(py) ~ "` " ~ text[e.open .. e.from]
            ~ "\n" ~ pyStamp(here.repo, e.file, py);
        done.entries ~= pbtEntry(py);
        at = e.to;
    }
    done.text ~= text[at .. $];
    return done;
}

private string commandOf(string py) {
    return "\n  python3 - <<'PY'\n" ~ py ~ (py[$ - 1] == '\n' ? "" : "\n") ~ "PY\n";
}

/// 「[Opus 5.6] What of a .py would make it another command than the one it reads as.」
private Bad unfit(string py) {
    size_t from;
    bool any;
    foreach (i; 0 .. py.length + 1) {
        if (i < py.length && py[i] == '`') return Bad("a backtick closes the command its eval holds it in", i);
        if (i < py.length && py[i] != ' ' && py[i] != '\t' && py[i] != '\r' && py[i] != '\n') any = true;
        if (i < py.length && py[i] != '\n') continue;
        if (py[from .. i] == "PY") return Bad("a line that is only PY ends the Python there", from);
        from = i + 1;
    }
    return any ? Bad.init : Bad("it holds no Python, and python3 answers yes to nothing", 0);
}
