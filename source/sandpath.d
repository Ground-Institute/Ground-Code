module sandpath;

// 「[Opus 5.6] Where a sand is kept, apart from how a comet lands (comet.d): the row looks up the node a sand names, and lands none.」

// 「[Opus 5.6] The file a comet is, as make sand names it.」
version (OSX) enum SAND_FILE = "libground_sand.dylib";
else enum SAND_FILE = "libground_sand.so";

// 「[Fable 5.2] Named here, beside the sand's own places: ground code reads it too, and compiles」
// 「[Fable 5.2] none of what loads a whole sand (sand/load.d, which says why a turn names one).」
enum SAND_VAR = "GROUND_SAND";

const(char)[] namedSand() {
    import core.stdc.stdlib : getenv;
    auto v = getenv(SAND_VAR);
    if (v is null) return null;
    size_t n = 0;
    while (v[n] != 0) n++;
    return v[0 .. n];
}

/// 「[Opus 5.6] Where this machine's own sand is installed by make install: ~/.local/share/ground/sand/SAND_FILE.」
const(char)[] localSandPathInto(const(char)[] home, char[] buf) {
    enum rest = "/.local/share/ground/sand/" ~ SAND_FILE;
    if (home.length == 0 || home.length + rest.length >= buf.length) return buf[0 .. 0];
    size_t n = 0;
    foreach (c; home) buf[n++] = c;
    foreach (c; rest) buf[n++] = c;
    buf[n] = 0;
    return buf[0 .. n];
}

/// 「[Opus 5.6] Where a repository's comet lands: ~/.local/share/ground/comets/<owner>/<repo>/SAND_FILE.」
/// 「[Opus 5.6] Empty for no origin: a repository with no name has no comet.」
const(char)[] cometPathInto(const(char)[] home, const(char)[] origin, char[] buf) {
    enum middle = "/.local/share/ground/comets/";
    enum tail = "/" ~ SAND_FILE;
    if (origin.length == 0 || home.length == 0) return buf[0 .. 0];
    auto need = home.length + middle.length + origin.length + tail.length;
    if (need >= buf.length) return buf[0 .. 0];
    size_t n = 0;
    foreach (s; [home, middle, origin, tail]) {
        foreach (c; s) buf[n++] = c;
    }
    buf[n] = 0;
    return buf[0 .. n];
}
