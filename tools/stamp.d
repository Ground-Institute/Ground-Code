/// 「[Opus 5.5] stamp — what wind stamps beside .version for the commit an engine names.」
module stamp;

/// 「[Opus 5.5] .rev's text: HEAD's whole id and a newline in a repository, nothing in a tree that is none.」
/// 「[Opus 5.5] A .rev a tree was copied with is not its commit, so it is never kept.」
string revStamp(bool repository, const(char)[] head) {
    if (!repository || head is null) return "";
    return head.idup ~ "\n";
}

// "every ritual performance to say which version of its .pbt file it was given"
/// 「[Opus 5.6] The line above each file in the sand: the id git gives its bytes, its repository and its」
/// 「[Opus 5.6] name, so a copy outside its repository names the same version, and git finds its commits.」
string pbtStamp(string repo, string name, const(char)[] text) { return stampOf("#pbt ", repo, name, text); }

// "i need to be able to tell what version a ritual was given ritual performances"
/// 「[Opus 5.6] The same line for the .py an eval names, in the block of that eval.」
string pyStamp(string repo, string name, const(char)[] text) { return stampOf("#py ", repo, name, text); }

private string stampOf(string kind, string repo, string name, const(char)[] text) {
    return kind ~ pbtVersion(text) ~ " " ~ (repo.length > 0 ? repo : "-") ~ " " ~ name ~ "\n";
}

/// 「[Opus 5.6] The repository a file is of, and its name there.」
struct Whose {
    string repo;
    string name;
}

/// 「[Opus 5.6] file as origins names it: a line is what the names of one repository's files begin with」
/// 「[Opus 5.6] here, a space, and owner/repo. A file no line names is of repo, under the name it has.」
Whose whose(string origins, string repo, string file) {
    size_t at = 0;
    while (at < origins.length) {
        auto end = at;
        while (end < origins.length && origins[end] != '\n') end++;
        auto line = origins[at .. end];
        at = end + 1;
        size_t cut = 0;
        while (cut < line.length && line[cut] != ' ') cut++;
        if (line.length == 0) continue;
        assert(cut > 0 && cut + 1 < line.length, ".origins: a line is what the names begin with, a space, and owner/repo, and one is: " ~ line);
        if (file.length > cut && file[0 .. cut] == line[0 .. cut])
            return Whose(line[cut + 1 .. $], file[cut .. $]);
    }
    return Whose(repo, file);
}

/// 「[Opus 5.6] owner/repo of a remote's address; nothing of one that has no owner.」
string slugOf(string url) {
    size_t end = url.length;
    while (end > 0 && url[end - 1] == '/') end--;
    if (end > 4 && url[end - 4 .. end] == ".git") end -= 4;
    size_t from = end, seen;
    while (from > 0) {
        auto c = url[from - 1];
        if (c == ':' || (c == '/' && ++seen == 2)) break;
        from--;
    }
    return seen > 0 ? url[from .. end] : "";
}

// "but what if its not git tracked"
/// 「[Opus 5.6] One file as it was read, under its version: the sand's own copy has a project's files」
/// 「[Opus 5.6] written into it, so it is no longer the bytes the version names.」
string pbtEntry(const(char)[] text) {
    import std.conv : to;
    return pbtVersion(text) ~ " " ~ text.length.to!string ~ "\n" ~ text.idup ~ "\n";
}

private string pbtVersion(const(char)[] text) {
    import std.conv : to;
    import std.digest : toHexString, LetterCase;
    import std.digest.sha : sha1Of;
    return toHexString!(LetterCase.lower)(sha1Of("blob " ~ text.length.to!string ~ "\0" ~ text)).idup;
}
