/// 「[Opus 5.5] pbt.common for a program that runs: what is wrong is an Error (teranos/sacred-error).」
module pbt.said;

import pbt.common : Block, Project, Reader, read = next;
import pbt.read : Bad, lineOf;
import sacred_error : Origin, SacredError, Severity, What;

@nogc nothrow:

/// 「[Opus 5.5] The next block of the pbt kept in file. False at its end with no Error made, and false」
/// 「[Opus 5.5] with why where it is wrong. wrong says which, as an Error that had no memory is not made.」
bool next(ref Reader r, ref Block b, const(char)[] file, ref Origin here, ref SacredError why) {
    Bad bad;
    why.release();
    why = SacredError.init;
    if (read(r, b, bad)) return true;
    if (bad.any) why = errorOf(r.text, bad, file, here);
    return false;
}

/// 「[Opus 5.5] pbt.common's gather for the pbt kept in file: false with why where it is wrong.」
bool gather(ref Reader r, Project[] into, ref size_t n, const(char)[] file, ref Origin here, ref SacredError why) {
    import pbt.common : gatherAll = gather;
    Bad bad;
    why.release();
    why = SacredError.init;
    if (gatherAll(r, into, n, bad)) return true;
    why = errorOf(r.text, bad, file, here);
    return false;
}

/// 「[Opus 5.5] Whether the reader stopped at what is wrong, and not at the end.」
bool wrong(ref const Reader r) { return r.stopped.any; }

/// 「[Opus 5.6] The Error of what is wrong with the pbt kept in file: the file, the line, and the line whole.」
SacredError errorOf(const(char)[] text, Bad bad, const(char)[] file, ref Origin here) {
    import core.stdc.stdlib : free, malloc;

    size_t from = bad.at < text.length ? bad.at : text.length;
    auto to = from;
    while (from > 0 && text[from - 1] != '\n') from--;
    while (to < text.length && text[to] != '\n') to++;

    enum tail = " was not read";
    char[20] digits = void;
    size_t d = digits.length;
    for (auto n = lineOf(text, bad.at); n > 0; n /= 10) digits[--d] = cast(char) ('0' + n % 10);

    const length = file.length + 1 + (digits.length - d) + tail.length;
    auto p = cast(char*) malloc(length);
    scope (exit) free(p);

    What what;
    what.severity = Severity.error;
    what.context.surface = "pbt";
    what.why = bad.what;
    what.raw = text[from .. to];
    what.title = file;
    if (p !is null) {
        size_t n;
        void put(const(char)[] s) { foreach (c; s) p[n++] = c; }
        put(file);
        put(":");
        put(digits[d .. $]);
        put(tail);
        what.title = p[0 .. n];
    }
    return here.make(what);
}
