module unread;

import zbuf : ZBuf;

// "all these really are just noise, and the whole category essentially,"
// "even the Makefile"
// "so it's not always misfiring,"
// 「[Opus 5.5] Whether a file is a build manifest or a lock file, by its last path component:」
// 「[Opus 5.5] the unread-file check does not fire on one.」
bool isNoise(const(char)[] name) {
    size_t slash = name.length;
    while (slash > 0 && name[slash - 1] != '/') slash--;
    auto base = name[slash .. $];

    static immutable string[] manifests = [
        "flake.nix", "Makefile", "GNUmakefile", "makefile",
        "dub.json", "dub.sdl", "dub.selections.json",
        "package.json", "Cargo.toml", "go.mod", "go.sum",
        "pyproject.toml", "Gemfile", "build.zig", "build.zig.zon",
        "CMakeLists.txt", "Package.swift", "mix.exs",
    ];
    foreach (m; manifests)
        if (base == m) return true;

    static immutable string[] lockTails = [".lock", "-lock.json", "-lock.yaml", ".lockb"];
    foreach (t; lockTails)
        if (base.length > t.length && base[$ - t.length .. $] == t) return true;
    return false;
}

// "stop this from firing at Fable"
// "and stop it from firing while gates off is enabled"
bool claimsAsked(const(char)[] model, bool gatesOff) {
    import control_handlers : modelExempt;
    return !gatesOff && !modelExempt(model, "fable");
}

ZBuf buildUnreadClaimMessage(const(char)[][] filenames) {
    ZBuf buf;
    if (filenames.length == 0) return buf;

    buf.put("You referenced ");
    foreach (i, f; filenames) {
        if (i > 0) buf.put(", ");
        buf.putChar('`');
        buf.put(f);
        buf.putChar('`');
    }
    buf.put(" but never Read ");
    buf.put(filenames.length == 1 ? "it" : "them");
    // State the rule this control actually enforces. It matches a filename in
    // the assistant's text and checks for a Read attestation — it cannot see
    // whether a claim about contents was made, so saying "before making claims
    // about file contents" describes a narrower rule than the one being
    // applied. A reader who measures themselves against the stated rule finds
    // themselves innocent of it, calls the control a false positive, and
    // argues instead of complying. An ERROR must state what was measured.
    buf.put(" this session. Naming a file is claiming it — Read ");
    buf.put(filenames.length == 1 ? "it" : "them");
    buf.put(" in full before you mention ");
    buf.put(filenames.length == 1 ? "it" : "them");
    buf.put(", including in passing or in pasted output.");
    return buf;
}
