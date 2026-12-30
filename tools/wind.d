/// wind — pre-build tool that produces sand for ground's CTFE.
///
/// 1. Concatenates controls/*.pbt and controls/local/*.pbt into .ctfe/sand.
/// 2. Parses project { path: "..." } blocks from sand.
/// 3. Walks project directories, rewrites project blocks with files: [...].

import std.file : dirEntries, read, SpanMode, mkdirRecurse, exists, write, isDir;
import std.algorithm : sort;
import std.array : array;
import std.path : baseName, absolutePath, buildNormalizedPath;
import std.stdio : stderr;
import std.format : format;
import std.string : splitLines, strip;

import evalfile : withFiles;
import filelist : renderFileList;
import openapi : renderRoutes;
import projects : Project, readPbt;
import libgit2 : Repo;
import pbt.read : Bad;
import pbt.said : errorOf;
import sacred_error : Origin;
import stamp : revStamp, pbtStamp, pbtEntry, slugOf, whose;

// 「[Opus 5.5] What `git describe --tags --always` printed into .version, read by libgit2, and HEAD's whole id」
// 「[Opus 5.5] into .rev: the engine names that commit when it asks for its comet (source/comet.d), where a」
// 「[Opus 5.5] describe string can be a tag that only looks like a commit. Nothing to describe leaves each empty.」
void stampVersion() {
    Repo g;
    char[256] buf;
    // A tree that is no repository keeps the .version its builder wrote: a comet's, by the node.
    if (!g.open(".")) {
        if (!exists(".version")) write(".version", "");
        write(".rev", revStamp(false, null));
        return;
    }
    string stamp = "";
    auto d = g.describeHead(buf[]);
    if (d !is null) stamp = d.idup ~ "\n";
    auto rev = revStamp(true, g.headId());
    g.close();
    write(".version", stamp);
    write(".rev", rev);
}

// A directory as the filesystem names it, through every symlink: one reached
// through a link and again by its own path is one directory, read once.
string realDir(string dir) {
    import core.sys.posix.stdlib : realpath, free;
    import std.string : toStringz, fromStringz;
    auto resolved = realpath(dir.toStringz, null);
    if (resolved is null) return buildNormalizedPath(absolutePath(dir));
    scope (exit) free(resolved);
    return fromStringz(resolved).idup;
}

// What `cd <path> && git ls-files` printed: the files beneath `path`,
// relative to it, in the index's byte order. Null when no repository opens.
string[] trackedUnder(string path, out string why) {
    Repo g;
    if (!g.open(path)) { why = g.why().idup; return null; }
    scope (exit) g.close();
    auto root = g.root().idup;
    auto buf = new char[](1 << 24);
    auto names = g.tracked(buf);
    if (names is null) { why = g.why().idup; return null; }
    // "is for those paths to also be homed no ?"
    // 「[Fable 5.2] The place as the filesystem spells it. A place named as GitHub names its owner,」
    // 「[Fable 5.2] ~/geology/Ground-Institute/laye, is on a disk that folds case the directory」
    // 「[Fable 5.2] ground-institute/laye: libgit2 says the root in the disk's spelling, and under」
    // 「[Fable 5.2] the other no tracked file was beneath the place, so none was listed.」
    auto here = realDir(path);
    import std.path : asRelativePath;
    import std.conv : to;
    auto prefix = here == root ? "" : asRelativePath(here, root).to!string ~ "/";
    string[] paths;
    foreach (line; splitLines(names)) {
        if (line.length <= prefix.length || line[0 .. prefix.length] != prefix) continue;
        paths ~= line[prefix.length .. $].idup;
    }
    return paths;
}

void main() {
    stampVersion();
    mkdirRecurse(".ctfe");

    // --- Phase 1: concatenate pbt → sand ---
    string sand;

    // Every controls dir already folded into sand, by its real path. Ground
    // is itself a declared project, so without this phase 1b re-reads the two
    // dirs phase 1 just consumed and every control lands in sand twice.
    bool[string] seenDirs;

    foreach (dir; ["controls", "controls/local"]) {
        if (!exists(dir)) continue;
        seenDirs[realDir(dir)] = true;
        sand ~= readPbtDir(dir, repoOf(dir, dir == "controls/local"));
    }

    // --- Phase 1b: pull each declared project's own controls into sand ---
    //
    // A project { path: "..." } block declares a repo ground knows about, and
    // that repo owns its controls: the pbt describing how to react to work in
    // it lives with the code it governs rather than in ground's tree. Same
    // layout as ground's own — <project>/controls/*.pbt and
    // <project>/controls/local/*.pbt.
    //
    // ONE LEVEL ONLY. Controls pulled from a project are not rescanned for
    // further project blocks, so a declared repo cannot drag a third repo's
    // controls in behind you.
    // A project whose controls name the node at the top level is a machine's repository: its
    // controls go only into its own machine's sand, which takes them as its controls/local.
    import machine : namesNode, isGround;
    foreach (ref proj; projectsIn(sand)) {
        // "and i want to get rid of the symlink"
        // 「[Fable 5.2] ground's own repository, declared as a project, holds the controls wind read」
        // 「[Fable 5.2] first. In a tree built apart from its checkout the two are not one directory,」
        // 「[Fable 5.2] so it is told by its origin, or every control of ground's lands in sand twice.」
        if (isGround(originOf(sand, proj.path))) {
            stderr.writefln("wind: skip %s/controls (ground's own, read already)", proj.path);
            continue;
        }
        // This machine's own repository was read already, as controls/local.
        auto own = buildNormalizedPath(absolutePath(proj.path ~ "/controls"));
        if (exists(own) && isDir(own) && !(realDir(own) in seenDirs) && namesNode(readPbtDir(own, "", false))) {
            stderr.writefln("wind: skip %s (a machine's controls, which go only into its own machine's sand)", own);
            continue;
        }
        foreach (sub; ["/controls", "/controls/local"]) {
            auto dir = buildNormalizedPath(absolutePath(proj.path ~ sub));
            if (!exists(dir) || !isDir(dir)) continue;
            if (realDir(dir) in seenDirs) continue;
            seenDirs[realDir(dir)] = true;
            // 「[Opus 5.6] As the project says it, which is as GitHub names it; else as its remote does.」
            auto named = originOf(sand, proj.path);
            auto repo = named.length > 0 ? named : repoOf(dir, false);
            auto pulled = readPbtDir(dir, repo);
            if (pulled.length == 0) continue;
            sand ~= pulled;
            stderr.writefln("wind: + %s", dir);
        }
    }

    // --- Phase 1c: fold in directories an `include` names ---
    // A directory that is not a repo still holds pbt worth compiling. Naming it
    // as a project to get it read is what broke the git-tracked rule.
    foreach (dir; readSand(sand).includes) {
        auto norm = buildNormalizedPath(absolutePath(dir));
        if (!exists(norm) || !isDir(norm)) {
            stderr.writefln("wind: include not found %s", norm);
            continue;
        }
        if (realDir(norm) in seenDirs) continue;
        seenDirs[realDir(norm)] = true;
        auto pulled = readPbtDir(norm, repoOf(norm, false));
        if (pulled.length == 0) continue;
        sand ~= pulled;
        stderr.writefln("wind: include %s", norm);
    }

    // --- Phase 2: extract project paths, walk dirs, append files ---
    auto projects = projectsIn(sand);
    size_t totalFiles;

    foreach (ref proj; projects) {
        // A project naming its OpenAPI spec gets one route block per path,
        // rendered here so ground compiles text and never parses JSON.
        {
            auto said = first(projectsIn(sand), (ref const Project p) => p.path == proj.path && p.openapi.length > 0);
            if (said !is null) {
                auto specPath = buildNormalizedPath(proj.path, said.openapi);
                if (!exists(specPath)) {
                    stderr.writefln("wind: openapi not found %s", specPath);
                } else {
                    auto routes = renderRoutes(cast(string) read(specPath));
                    sand = sand[0 .. said.close] ~ routes ~ sand[said.close .. $];
                    stderr.writefln("wind: openapi %s", specPath);
                }
            }
        }

        if (proj.env) continue; // env-only projects don't need file lists
        if (!exists(proj.path) || !isDir(proj.path)) {
            stderr.writefln("wind: skip %s (not found)", proj.path);
            continue;
        }

        // The tracked files defer to .gitignore for what counts as a project
        // file. Source of truth lives in each project's gitignore, not in a
        // hardcoded exclusion list here.
        string why;
        auto paths = trackedUnder(proj.path, why);
        if (paths is null) {
            stderr.writefln("wind: skip %s (%s)", proj.path, why);
            continue;
        }
        auto fileList = renderFileList(paths);
        auto count = paths.length;

        if (count > 0) {
            // Rewrite the project block: inject files before closing }
            auto said = first(projectsIn(sand), (ref const Project p) => p.path == proj.path);
            sand = sand[0 .. said.close] ~
                "  files: [\n" ~ fileList ~ "\n  ]\n" ~
                sand[said.close .. $];
        }
        totalFiles += count;
    }

    write(".ctfe/sand", sand);
    write(".ctfe/sand.pbts", pbtTexts);
    // 「[Opus 5.5] make install keeps the count beside the sand it installs, and refuses one of none in its place (tools/keep.d).」
    write(".ctfe/sand.projects", format("%d\n", projects.length));
    stderr.writefln("wind: .ctfe/sand (%d bytes, %d files from %d projects)",
        sand.length, totalFiles, projects.length);

    string floorPbts;
    auto fl = floorText(floorPbts);
    write(".ctfe/floor", fl);
    write(".ctfe/floor.pbts", floorPbts);
    stderr.writefln("wind: .ctfe/floor (%d bytes)", fl.length);
}

// "but the floor is always the same, everyonne get;s the same nice things by default. but you get way more with the real sand"
// What every engine is built from: ground's tracked controls/*.pbt, and nothing beside them.
string floorText(ref string pbts) {
    import floor : floorNames;
    string[] present;
    if (exists("controls")) {
        foreach (e; dirEntries("controls", "*.pbt", SpanMode.shallow)) present ~= baseName(e.name);
    }
    string[] tracked;
    bool repo = false;
    Repo g;
    if (g.open(".")) {
        repo = true;
        auto buf = new char[](1 << 24);
        auto names = g.tracked(buf);
        g.close();
        if (names is null) throw new Exception("wind: git ls-files of ground's own tree did not answer");
        foreach (line; splitLines(names)) tracked ~= line.idup;
    }
    string out_;
    foreach (name; floorNames(present, tracked, repo)) {
        auto text = cast(string) read("controls/" ~ name);
        stopWhereWrong("controls/" ~ name, text);
        auto own = repoOf("controls", false);
        out_ ~= pbtStamp(own, name, text) ~ withPython("controls", name, text, "", own, pbts);
        pbts ~= pbtEntry(text);
        if (out_.length > 0 && out_[$ - 1] != '\n') out_ ~= '\n';
    }
    return out_;
}

Project[] projectsIn(string sand) { return readSand(sand).projects; }

// 「[Opus 5.6] Every file in the sand was read on its own first, so what is wrong here wind wrote back.」
auto readSand(string sand) {
    auto said = readPbt(sand);
    if (said.bad.any) stop(".ctfe/sand", sand, said.bad);
    return said;
}

/// 「[Opus 5.6] Two blocks can name one place: the first that says what is asked for is the one meant.」
Project* first(Project[] projects, scope bool delegate(ref const Project) asked) {
    foreach (ref p; projects) if (asked(p)) return &p;
    return null;
}

/// 「[Opus 5.6] What a project at path says its origin is; nothing where none says it.」
string originOf(string sand, string path) {
    auto said = first(projectsIn(sand), (ref const Project p) => p.path == path && p.origin.length > 0);
    return said is null ? "" : said.origin;
}

void stopWhereWrong(string file, string text) {
    auto said = readPbt(text);
    if (said.bad.any) stop(file, text, said.bad);
}

/// 「[Opus 5.6] A pbt that cannot be read is in no sand, and no sand is made without it: the build ends」
/// 「[Opus 5.6] here with its file, its line and what is wrong.」
void stop(string file, string text, Bad bad) {
    import core.stdc.stdlib : exit;
    static size_t clock(char[] into) @nogc nothrow {
        import core.stdc.time : gmtime, strftime, time;
        auto now = time(null);
        return strftime(into.ptr, into.length, "%Y-%m-%dT%H:%M:%SZ", gmtime(&now));
    }
    __gshared Origin wind = Origin("wind", &clock);
    auto why = errorOf(text, bad, file, wind);
    stderr.writefln("wind: %s: %s", why.title, why.why);
    if (why.raw.length > 0) stderr.writeln(why.raw);
    stderr.flush();
    exit(1);
}

/// 「[Opus 5.6] The repository a controls directory is of, as owner/repo. Copies stand in none: whoever」
/// 「[Opus 5.6] copied them says it in .origin beside them, and where nobody did, none is said.」
string repoOf(string dir, bool copies) {
    if (exists(dir ~ "/.origin")) return (cast(string) read(dir ~ "/.origin")).strip();
    if (copies) return "";
    Repo g;
    if (!g.open(dir)) return "";
    scope (exit) g.close();
    auto url = g.remoteUrl("origin");
    return url is null ? "" : slugOf(url.idup);
}

string pbtTexts;  // every file read, as it was read, under its version

// "so a separate file would have to be built into the sand"
string withPython(string dir, string name, string text, string origins, string repo, ref string texts) {
    auto done = withFiles(name, text, origins, repo, (string file) {
        auto path = dir ~ "/" ~ file;
        if (!exists(path) || isDir(path)) return null;
        auto py = cast(string) read(path);
        return py.length > 0 ? py : "";
    });
    if (done.bad.any) stop(dir ~ "/" ~ done.file, done.of, done.bad);
    texts ~= done.entries;
    return done.text;
}

/// Concatenate every *.pbt directly in `dir`, filename-sorted so sand is
/// byte-stable across runs. Shallow on purpose — a controls dir is a flat set
/// of pbt files, and recursing would make what compiles in depend on how
/// someone happened to nest their folders.
/// 「[Opus 5.6] Only what is folded has to be right: controls that are looked at and skipped do not.」
string readPbtDir(string dir, string repo, bool folded = true) {
    string out_;
    // 「[Opus 5.6] Copies of several repositories stand in one directory where a node builds a sand」
    // 「[Opus 5.6] (teranos/QNTX server/comet/build.go), and it says whose each is.」
    auto origins = exists(dir ~ "/.origins") ? cast(string) read(dir ~ "/.origins") : "";
    auto entries = dirEntries(dir, "*.pbt", SpanMode.shallow)
        .array
        .sort!((a, b) => a.name < b.name);
    foreach (entry; entries) {
        auto text = cast(string) read(entry.name);
        if (folded) stopWhereWrong(entry.name, text);
        auto of = whose(origins, repo, baseName(entry.name));
        out_ ~= pbtStamp(of.repo, of.name, text)
            ~ (folded ? withPython(dir, baseName(entry.name), text, origins, repo, pbtTexts) : text);
        pbtTexts ~= pbtEntry(text);
        if (out_.length > 0 && out_[$ - 1] != '\n')
            out_ ~= '\n';
    }
    return out_;
}

/// Check if a file is binary by looking for null bytes in the first 512 bytes.
bool isBinary(string path) {
    try {
        auto buf = cast(ubyte[]) read(path, 512);
        foreach (b; buf)
            if (b == 0) return true;
        return false;
    } catch (Exception) {
        return true;
    }
}
