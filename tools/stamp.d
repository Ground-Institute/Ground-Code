/// 「[Opus 5.5] stamp — what wind stamps beside .version for the commit an engine names.」
module stamp;

/// 「[Opus 5.5] .rev's text: HEAD's whole id and a newline in a repository, nothing in a tree that is none.」
/// 「[Opus 5.5] A .rev a tree was copied with is not its commit, so it is never kept.」
string revStamp(bool repository, const(char)[] head) {
    if (!repository || head is null) return "";
    return head.idup ~ "\n";
}

// "every ritual performance to say which version of its .pbt file it was given"
/// 「[Opus 5.6] The line above each file in the sand: its name and the id git gives its bytes, so a copy」
/// 「[Opus 5.6] outside its repository names the same version, and git finds the commits that hold it.」
string pbtStamp(string name, const(char)[] text) {
    return "#pbt " ~ name ~ " " ~ pbtVersion(text) ~ "\n";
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
