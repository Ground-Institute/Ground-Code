/// 「[Opus 5.5] The Sacred Error, in D: the same value `src/lib.rs`, `error.go`,」
/// 「[Opus 5.5] `src/error.ts` and the Swift package read and write. See `ERROR.md`.」
module sacred_error;

// "sacred-error should be the main owner of what we see as an error, the way an end user would experience it."
// "each step in the thread should only say their thing, nothing more"
// "make it so the system cannot lie"
// "please give sacred-error its D part so Weft can work on owning the changes required to Ground Code and other D software"
//
// 「[Fable 5.2] An Error's fields are private to this module. A layer names its Origin」
// 「[Fable 5.2] once and can make its own where something broke, receive one from the」
// 「[Fable 5.2] layer it asked, and pass one on with its line. It builds under -betterC,」
// 「[Fable 5.2] as ground does: no collector, no Phobos, nothing thrown.」

import core.atomic : atomicOp;
import core.stdc.stdio : snprintf;
import core.stdc.stdlib : free, malloc, strtod;
import core.stdc.string : memcpy;
import core.sys.posix.locale : LC_ALL_MASK, freelocale, locale_t, newlocale, uselocale;

@nogc nothrow:

/// 「[Opus 5.5] A closed set of four. A label outside it is not the shape.」
enum Severity : ubyte
{
    info,
    warn,
    error,
    panic,
}

/// 「[Opus 5.5] The severity as it crosses.」
const(char)[] label(Severity s)
{
    switch (s)
    {
    case Severity.info:
        return "info";
    case Severity.warn:
        return "warn";
    case Severity.panic:
        return "panic";
    default:
        return "error";
    }
}

/// 「[Opus 5.5] Where on a surface the failure was triggered, in pixels.」
struct Anchor
{
    double x = 0;
    double y = 0;
}

/// 「[Opus 5.5] Where the failure happened.」
struct Context
{
    const(char)[] surface;
    const(char)[] region;
    /// 「[Opus 5.5] Whether `anchor` is set.」
    bool placed;
    Anchor anchor;
}

// "Stringly-typed envelopes. A failure crossing a layer boundary must be the `Error` type, not a free-form string."
/// 「[Fable 5.2] What a program reads of an Error: a reason, and the domain whose」
/// 「[Fable 5.2] vocabulary the reason is a word of.」
struct Code
{
    const(char)[] domain;
    const(char)[] reason;
}

/// 「[Fable 5.2] What the layer where it broke knows, and only that.」
struct What
{
    Severity severity;
    Context context;
    /// 「[Opus 5.5] What did not happen, as the person meets it.」
    const(char)[] title;
    /// 「[Opus 5.5] What was said of it: the cause's own words.」
    const(char)[] why;
    /// 「[Opus 5.5] What a program reads of it. An empty Code is no code.」
    Code code;
    /// 「[Opus 5.5] The JSON pointer to what failed.」
    const(char)[] path;
    /// 「[Opus 5.5] The payload that failed, whole.」
    const(char)[] raw;
    const(char)[] ffiCall;
    /// 「[Opus 5.5] Where in the code, when it is not the line that calls `make`.」
    const(char)[] location;
    const(char)[] jsStack;
    const(char)[] rawStderr;
    bool requiresReload;
}

/// 「[Fable 5.2] One failure, whole, named SacredError as D's own `Error` is taken. It owns its text: what it returns is valid until」
/// 「[Fable 5.2] `release`, and a copy of the struct shares that text, so release once.」
struct SacredError
{
@nogc nothrow:
    private Parts p;
    private void* arena;

    const(char)[] id() const => p.id;
    Severity severity() const => p.severity;
    Context context() const => p.context;
    const(char)[] title() const => p.title;
    const(char)[] why() const => p.why;
    /// 「[Opus 5.5] The Error's code. An empty Code is no code.」
    Code code() const => p.code;
    const(char)[] path() const => p.path;
    const(const(char)[])[] trace() const => p.trace;
    const(char)[] raw() const => p.raw;
    const(char)[] at() const => p.at;
    const(char)[] source() const => p.source;
    const(char)[] ffiCall() const => p.ffiCall;
    const(char)[] location() const => p.location;
    const(char)[] jsStack() const => p.jsStack;
    const(char)[] rawStderr() const => p.rawStderr;
    bool requiresReload() const => p.requiresReload;

    /// 「[Fable 5.2] Whether an Origin made this or it was received: `SacredError.init` is not one.」
    bool made() const => unmade(p) is null;

    /// 「[Opus 5.5] Gives back the text this Error owns.」
    void release()
    {
        if (arena !is null)
            free(arena);
        this = SacredError.init;
    }

    /// 「[Fable 5.2] The Error as it crosses, written into `into`. Returns the length it」
    /// 「[Fable 5.2] needs: longer than `into` means nothing usable was written. An Error」
    /// 「[Fable 5.2] nothing made does not cross, and the length is 0.」
    size_t write(char[] into) const
    {
        if (!made)
            return 0;
        auto w = Writer(into);
        w.error(p);
        return w.broken ? 0 : w.n;
    }

    /// 「[Opus 5.5] The Error as it crosses, in text the caller frees with `core.stdc.stdlib.free`.」
    char[] json() const
    {
        immutable need = write(null);
        if (need == 0)
            return null;
        auto text = cast(char*) malloc(need);
        if (text is null)
            return null;
        write(text[0 .. need]);
        return text[0 .. need];
    }
}

/// 「[Fable 5.2] One layer that makes Errors: a binary, a hook, a daemon. It is named」
/// 「[Fable 5.2] once, with the clock it has, and every Error it makes carries that name」
/// 「[Fable 5.2] as its source. With no clock the time is empty: an invented one would」
/// 「[Fable 5.2] be a lie.」
struct Origin
{
@nogc nothrow:
    const(char)[] name;
    /// 「[Opus 5.5] Writes the time into `into` and returns its length.」
    size_t function(char[] into) @nogc nothrow clock;
    private shared ulong count;

    /// 「[Fable 5.2] The Error of something that broke here. The id, the time, the source」
    /// 「[Fable 5.2] and the line that called are this module's to say. A What that leaves」
    /// 「[Fable 5.2] out where or its title is itself what broke, and the Error says so at」
    /// 「[Fable 5.2] panic severity with what was given kept in its raw.」
    SacredError make(What what, string file = __FILE__, size_t line = __LINE__)
    {
        char[64] atBuf = void;
        immutable atLen = clock is null ? 0 : clock(atBuf[]);
        const(char)[] at = atBuf[0 .. atLen > atBuf.length ? atBuf.length : atLen];
        immutable n = atomicOp!"+="(count, 1);

        // 「[Fable 5.2] Sized for the whole of it: a long name does not push the count off the end.」
        char[24] nBuf = void;
        int nLen = snprintf(nBuf.ptr, nBuf.length, "%llu", n);
        if (nLen < 0 || nLen >= nBuf.length)
            nLen = 0;
        immutable idLen = name.length + (at.length ? at.length + 1 : 0) + 1 + nLen;
        auto idBuf = cast(char*) malloc(idLen + 1);
        if (idBuf is null)
            return SacredError.init;
        scope (exit)
            free(idBuf);
        size_t k;
        memcpy(idBuf, name.ptr, name.length);
        k = name.length;
        if (at.length)
        {
            idBuf[k++] = '-';
            memcpy(idBuf + k, at.ptr, at.length);
            k += at.length;
        }
        idBuf[k++] = '-';
        memcpy(idBuf + k, nBuf.ptr, nLen);

        char[512] whereBuf = void;
        const(char)[] location = what.location;
        if (location.length == 0)
        {
            int len = snprintf(whereBuf.ptr, whereBuf.length, "%.*s:%llu", cast(int) file.length, file.ptr,
                    cast(ulong) line);
            if (len < 0)
                len = 0;
            if (len >= whereBuf.length)
                len = cast(int) whereBuf.length - 1;
            location = whereBuf[0 .. len];
        }

        Parts parts;
        parts.id = idBuf[0 .. idLen];
        parts.severity = what.severity;
        parts.context = what.context;
        parts.title = what.title;
        parts.why = what.why;
        parts.code = what.code;
        parts.path = what.path;
        parts.raw = what.raw;
        parts.at = at;
        parts.source = name;
        parts.ffiCall = what.ffiCall;
        parts.location = location;
        parts.jsStack = what.jsStack;
        parts.rawStderr = what.rawStderr;
        parts.requiresReload = what.requiresReload;

        char* given = null;
        scope (exit)
            if (given !is null)
                free(given);
        if (auto missing = unmade(parts))
        {
            auto count = Writer(null);
            count.what(what);
            given = cast(char*) malloc(count.n + 1);
            if (given !is null)
            {
                auto w = Writer(given[0 .. count.n]);
                w.what(what);
                parts.raw = given[0 .. count.n];
            }
            parts.code = Code.init;
            if (!finite(parts.context.anchor.x) || !finite(parts.context.anchor.y))
                parts.context.placed = false;
            parts.why = missing;
            parts.title = "an Error was made that is not one";
            parts.severity = Severity.panic;
            if (parts.context.surface.length == 0)
                parts.context.surface = name;
        }
        return own(parts, null);
    }

    /// 「[Fable 5.2] What the layer this one asked answered with, when it failed. The」
    /// 「[Fable 5.2] other layer's Error comes back as it made it. An answer that is not」
    /// 「[Fable 5.2] an Error is this layer's own finding: it says that `asked` did not」
    /// 「[Fable 5.2] answer with one and why not, and keeps the answer whole as its raw.」
    /// 「[Fable 5.2] It never makes the other layer's Error for it.」
    SacredError receive(const(char)[] asked, const(char)[] answered, string file = __FILE__, size_t line = __LINE__)
    {
        const(char)[] why;
        bool here;
        auto received = read(answered, why, here);
        if (received.made)
            return received;

        // 「[Fable 5.2] What failed on this side is not said of the layer that was asked.」
        const(char)[] tail = here ? "'s answer was not read here" : " did not answer with an Error";
        auto title = cast(char*) malloc(asked.length + tail.length + 1);
        char* kept = null;
        scope (exit)
        {
            if (title !is null)
                free(title);
            if (kept !is null)
                free(kept);
        }
        What what;
        what.severity = Severity.error;
        what.context.surface = asked;
        what.why = why;
        if (title !is null)
        {
            memcpy(title, asked.ptr, asked.length);
            memcpy(title + asked.length, tail.ptr, tail.length);
            what.title = title[0 .. asked.length + tail.length];
        }
        what.raw = answered;
        if (!validUtf8(answered))
        {
            immutable need = notText.length + (answered.length + 2) / 3 * 4;
            kept = cast(char*) malloc(need + 1);
            // 「[Fable 5.2] With no memory to keep it as base64, nothing is made: the bytes are not written as text.」
            if (kept is null)
                return SacredError.init;
            memcpy(kept, notText.ptr, notText.length);
            base64(answered, kept[notText.length .. need]);
            what.raw = kept[0 .. need];
        }
        return make(what, file, line);
    }
}

/// 「[Fable 5.2] Marks a raw that was not UTF-8: its bytes follow as base64, every one.」
enum notText = "not UTF-8, as base64: ";

// "each step in the thread should only say their thing, nothing more"
/// 「[Fable 5.2] The Error as it came, with `hop` added to its trace. Nothing else of it」
/// 「[Fable 5.2] changes. The result owns its own text; `e` is as it was.」
SacredError pass(ref const SacredError e, const(char)[] hop)
{
    if (!e.made)
        return SacredError.init;
    return own(e.p, hop, true);
}

/// 「[Fable 5.2] The Error as it came, placed at the cursor, when it carries no cursor」
/// 「[Fable 5.2] yet: what only the surface that took the click knows.」
SacredError anchored(ref const SacredError e, Anchor at)
{
    if (!e.made)
        return SacredError.init;
    Parts parts = cast(Parts) e.p;
    // 「[Fable 5.2] A place that is not finite is not a place, and none is put in its stead.」
    if (!parts.context.placed && finite(at.x) && finite(at.y))
    {
        parts.context.placed = true;
        parts.context.anchor = at;
    }
    return own(parts, null);
}

private:

/// 「[Opus 5.5] Every field of an Error, as slices of someone's text.」
struct Parts
{
    const(char)[] id;
    Severity severity;
    Context context;
    const(char)[] title;
    const(char)[] why;
    Code code;
    const(char)[] path;
    const(char)[][] trace;
    const(char)[] raw;
    const(char)[] at;
    const(char)[] source;
    const(char)[] ffiCall;
    const(char)[] location;
    const(char)[] jsStack;
    const(char)[] rawStderr;
    bool requiresReload;
}

/// 「[Opus 5.5] Why these parts are no Error, or null when they are one.」
const(char)[] unmade(ref const Parts p)
{
    if (p.id.length == 0)
        return "it has no id";
    if (p.context.surface.length == 0)
        return "it does not say where it happened";
    if (p.title.length == 0)
        return "it has no title";
    if ((p.code.domain.length != 0) != (p.code.reason.length != 0))
        return p.code.domain.length == 0 ? "its code names no domain" : "its code has no reason";
    if (p.context.placed && !(finite(p.context.anchor.x) && finite(p.context.anchor.y)))
        return "its anchor is not a finite place";
    return null;
}

bool finite(double d) => d == d && d - d == 0;

/// 「[Fable 5.2] The C locale for this thread, for as long as a number is read or written.」
struct InC
{
    locale_t c;
    locale_t was;

@nogc nothrow:

    static InC enter()
    {
        InC held;
        held.c = newlocale(LC_ALL_MASK, "C", null);
        if (held.c !is null)
            held.was = uselocale(held.c);
        return held;
    }

    void leave()
    {
        if (c is null)
            return;
        uselocale(was);
        freelocale(c);
    }
}

/// 「[Opus 5.5] An Error owning a copy of every part, with `hop` after its trace when given.」
SacredError own(ref const Parts from, const(char)[] hop, bool append = false)
{
    immutable lines = from.trace.length + (append ? 1 : 0);
    size_t bytes = from.id.length + from.context.surface.length + from.context.region.length + from.title.length
        + from.why.length + from.code.domain.length + from.code.reason.length + from.path.length
        + from.raw.length + from.at.length + from.source.length + from.ffiCall.length
        + from.location.length + from.jsStack.length + from.rawStderr.length + hop.length;
    foreach (line; from.trace)
        bytes += line.length;
    immutable table = lines * (const(char)[]).sizeof;
    auto base = cast(char*) malloc(table + bytes + 1);
    if (base is null)
        return SacredError.init;
    size_t used = table;

    const(char)[] keep(const(char)[] s)
    {
        if (s.length == 0)
            return null;
        memcpy(base + used, s.ptr, s.length);
        auto kept = base[used .. used + s.length];
        used += s.length;
        return kept;
    }

    SacredError e;
    e.arena = base;
    e.p.id = keep(from.id);
    e.p.severity = from.severity;
    e.p.context.surface = keep(from.context.surface);
    e.p.context.region = keep(from.context.region);
    e.p.context.placed = from.context.placed;
    e.p.context.anchor = from.context.anchor;
    e.p.title = keep(from.title);
    e.p.why = keep(from.why);
    e.p.code.domain = keep(from.code.domain);
    e.p.code.reason = keep(from.code.reason);
    // 「[Fable 5.2] An empty path is a path: the JSON pointer to the whole document.」
    e.p.path = from.path is null ? null : from.path.length ? keep(from.path) : base[used .. used];
    e.p.raw = keep(from.raw);
    e.p.at = keep(from.at);
    e.p.source = keep(from.source);
    e.p.ffiCall = keep(from.ffiCall);
    e.p.location = keep(from.location);
    e.p.jsStack = keep(from.jsStack);
    e.p.rawStderr = keep(from.rawStderr);
    e.p.requiresReload = from.requiresReload;
    if (lines)
    {
        auto trace = (cast(const(char)[]*) base)[0 .. lines];
        foreach (i, line; from.trace)
            trace[i] = keep(line);
        if (append)
            trace[lines - 1] = keep(hop);
        e.p.trace = trace;
    }
    return e;
}

/// 「[Opus 5.5] Writes JSON into `into`, counting past its end.」
struct Writer
{
    char[] into;
    size_t n;
    /// 「[Opus 5.5] A number did not come out as JSON's number: what was written is not to be used.」
    bool broken;

@nogc nothrow:

    void put(char c)
    {
        if (n < into.length)
            into[n] = c;
        n++;
    }

    void text(const(char)[] s)
    {
        foreach (c; s)
            put(c);
    }

    void str(const(char)[] s)
    {
        static immutable hex = "0123456789abcdef";
        put('"');
        foreach (c; s)
        {
            if (c == '"' || c == '\\')
            {
                put('\\');
                put(c);
            }
            else if (c == '\n')
                text("\\n");
            else if (c == '\r')
                text("\\r");
            else if (c == '\t')
                text("\\t");
            else if (c < 0x20)
            {
                text("\\u00");
                put(hex[c >> 4]);
                put(hex[c & 15]);
            }
            else
                put(c);
        }
        put('"');
    }

    void field(const(char)[] name, const(char)[] value, bool always = false)
    {
        if (value.length == 0 && !always)
            return;
        put(',');
        str(name);
        put(':');
        str(value);
    }

    void number(double d)
    {
        // 「[Fable 5.2] In the C locale, whatever the host's: its decimal point is JSON's.」
        char[40] buf = void;
        auto c = InC.enter();
        int len = snprintf(buf.ptr, buf.length, "%.17g", d);
        c.leave();
        if (len <= 0 || len >= buf.length)
        {
            broken = true;
            return;
        }
        foreach (ch; buf[0 .. len])
            if (!((ch >= '0' && ch <= '9') || ch == '-' || ch == '+' || ch == '.' || ch == 'e' || ch == 'E'))
                broken = true;
        text(buf[0 .. len]);
    }

    void error(ref const Parts p)
    {
        text(`{"id":`);
        str(p.id);
        field("severity", label(p.severity), true);
        text(`,"context":{"surface":`);
        str(p.context.surface);
        field("region", p.context.region);
        if (p.context.placed)
        {
            text(`,"anchor":{"x":`);
            number(p.context.anchor.x);
            text(`,"y":`);
            number(p.context.anchor.y);
            put('}');
        }
        put('}');
        field("title", p.title, true);
        field("why", p.why, true);
        if (p.code.reason.length)
        {
            text(`,"code":{"domain":`);
            str(p.code.domain);
            text(`,"reason":`);
            str(p.code.reason);
            put('}');
        }
        field("path", p.path, p.path !is null);
        if (p.trace.length)
        {
            text(`,"trace":[`);
            foreach (i, line; p.trace)
            {
                if (i)
                    put(',');
                str(line);
            }
            put(']');
        }
        field("raw", p.raw);
        field("at", p.at, true);
        field("source", p.source);
        field("ffi_call", p.ffiCall);
        field("location", p.location);
        field("js_stack", p.jsStack);
        field("raw_stderr", p.rawStderr);
        if (p.requiresReload)
            text(`,"requires_reload":true`);
        put('}');
    }

    /// 「[Opus 5.5] What was given to a make that was not an Error, so it is kept.」
    void what(ref const What given)
    {
        text(`{"severity":`);
        str(label(given.severity));
        field("surface", given.context.surface, true);
        field("region", given.context.region);
        field("title", given.title, true);
        field("why", given.why, true);
        field("code.domain", given.code.domain);
        field("code.reason", given.code.reason);
        field("path", given.path, given.path !is null);
        field("raw", given.raw);
        field("ffi_call", given.ffiCall);
        field("location", given.location);
        field("js_stack", given.jsStack);
        field("raw_stderr", given.rawStderr);
        if (given.context.placed)
        {
            text(`,"anchor":{"x":`);
            number(given.context.anchor.x);
            text(`,"y":`);
            number(given.context.anchor.y);
            put('}');
        }
        if (given.requiresReload)
            text(`,"requires_reload":true`);
        put('}');
    }
}

bool same(const(char)[] a, const(char)[] b)
{
    if (a.length != b.length)
        return false;
    foreach (i, c; a)
        if (c != b[i])
            return false;
    return true;
}

/// 「[Opus 5.5] Reads the shape strictly. An Error that is not `made` came with `why` saying why not.」
SacredError read(const(char)[] text, out const(char)[] why, out bool here)
{
    // 「[Fable 5.2] Bytes that are not UTF-8 are no JSON, whatever they sit inside.」
    if (!validUtf8(text))
    {
        why = "it is not UTF-8";
        return SacredError.init;
    }
    // 「[Opus 5.5] Unescaped text is never longer than its JSON, and a trace line takes at least `"",`.」
    immutable lines = text.length / 3 + 1;
    immutable table = lines * (const(char)[]).sizeof;
    auto scratch = cast(char*) malloc(table + text.length + 1);
    if (scratch is null)
    {
        why = "no memory to read it";
        here = true;
        return SacredError.init;
    }
    scope (exit)
        free(scratch);

    auto r = Reader(text, 0, null, scratch + table, 0, (cast(const(char)[]*) scratch)[0 .. lines]);
    Parts parts;
    if (!r.error(parts))
    {
        why = r.why is null ? "it is not the shape" : r.why;
        here = r.local;
        return SacredError.init;
    }
    if (auto missing = unmade(parts))
    {
        why = missing;
        return SacredError.init;
    }
    auto held = own(parts, null);
    if (!held.made)
    {
        why = "no memory to hold it";
        here = true;
    }
    return held;
}

struct Reader
{
    const(char)[] t;
    size_t i;
    const(char)[] why;
    char* buf;
    size_t used;
    const(char)[][] lines;
    /// 「[Opus 5.5] What failed was this side's, not what was read.」
    bool local;

@nogc nothrow:

    bool fail(const(char)[] said)
    {
        if (why is null)
            why = said;
        return false;
    }

    void ws()
    {
        while (i < t.length && (t[i] == ' ' || t[i] == '\n' || t[i] == '\r' || t[i] == '\t'))
            i++;
    }

    bool eat(char c)
    {
        ws();
        if (i < t.length && t[i] == c)
        {
            i++;
            return true;
        }
        return false;
    }

    bool word(const(char)[] w)
    {
        ws();
        if (t.length - i >= w.length && same(t[i .. i + w.length], w))
        {
            i += w.length;
            return true;
        }
        return false;
    }

    bool hex4(out uint value)
    {
        if (t.length - i < 4)
            return false;
        foreach (k; 0 .. 4)
        {
            immutable c = t[i + k];
            uint d;
            if (c >= '0' && c <= '9')
                d = c - '0';
            else if (c >= 'a' && c <= 'f')
                d = c - 'a' + 10;
            else if (c >= 'A' && c <= 'F')
                d = c - 'A' + 10;
            else
                return false;
            value = value * 16 + d;
        }
        i += 4;
        return true;
    }

    void utf8(uint cp)
    {
        if (cp < 0x80)
            buf[used++] = cast(char) cp;
        else if (cp < 0x800)
        {
            buf[used++] = cast(char)(0xC0 | (cp >> 6));
            buf[used++] = cast(char)(0x80 | (cp & 0x3F));
        }
        else if (cp < 0x10000)
        {
            buf[used++] = cast(char)(0xE0 | (cp >> 12));
            buf[used++] = cast(char)(0x80 | ((cp >> 6) & 0x3F));
            buf[used++] = cast(char)(0x80 | (cp & 0x3F));
        }
        else
        {
            buf[used++] = cast(char)(0xF0 | (cp >> 18));
            buf[used++] = cast(char)(0x80 | ((cp >> 12) & 0x3F));
            buf[used++] = cast(char)(0x80 | ((cp >> 6) & 0x3F));
            buf[used++] = cast(char)(0x80 | (cp & 0x3F));
        }
    }

    /// 「[Opus 5.5] A JSON string, unescaped into the scratch.」
    bool str(out const(char)[] s)
    {
        ws();
        if (i >= t.length || t[i] != '"')
            return false;
        i++;
        immutable start = used;
        while (i < t.length)
        {
            immutable c = t[i++];
            if (c == '"')
            {
                s = buf[start .. used];
                return true;
            }
            if (c != '\\')
            {
                if (c < 0x20)
                    return fail("a string holds a raw control character");
                buf[used++] = c;
                continue;
            }
            if (i >= t.length)
                break;
            immutable e = t[i++];
            switch (e)
            {
            case '"', '\\', '/':
                buf[used++] = e;
                break;
            case 'b':
                buf[used++] = '\b';
                break;
            case 'f':
                buf[used++] = '\f';
                break;
            case 'n':
                buf[used++] = '\n';
                break;
            case 'r':
                buf[used++] = '\r';
                break;
            case 't':
                buf[used++] = '\t';
                break;
            case 'u':
                uint cp;
                if (!hex4(cp))
                    return fail("a string has a broken \\u escape");
                if (cp >= 0xD800 && cp < 0xDC00)
                {
                    uint low;
                    if (t.length - i < 6 || t[i] != '\\' || t[i + 1] != 'u')
                        return fail("a string has half a surrogate pair");
                    i += 2;
                    if (!hex4(low) || low < 0xDC00 || low > 0xDFFF)
                        return fail("a string has half a surrogate pair");
                    cp = 0x10000 + ((cp - 0xD800) << 10) + (low - 0xDC00);
                }
                else if (cp >= 0xDC00 && cp < 0xE000)
                    return fail("a string has half a surrogate pair");
                utf8(cp);
                break;
            default:
                return fail("a string has an escape JSON does not have");
            }
        }
        return fail("a string does not end");
    }

    /// 「[Opus 5.5] A string, or null for an optional field that is absent.」
    bool optional(const(char)[] name, out const(char)[] s)
    {
        if (word("null"))
            return true;
        if (!str(s))
            return fail(name);
        return true;
    }

    /// 「[Opus 5.5] A number by JSON's grammar, however long, and finite.」
    bool number(out double d)
    {
        ws();
        immutable start = i;
        size_t j = i;
        bool digits()
        {
            immutable from = j;
            while (j < t.length && t[j] >= '0' && t[j] <= '9')
                j++;
            return j > from;
        }

        if (j < t.length && t[j] == '-')
            j++;
        if (j < t.length && t[j] == '0')
            j++;
        else if (!digits())
            return false;
        if (j < t.length && t[j] == '.')
        {
            j++;
            if (!digits())
                return false;
        }
        if (j < t.length && (t[j] == 'e' || t[j] == 'E'))
        {
            j++;
            if (j < t.length && (t[j] == '+' || t[j] == '-'))
                j++;
            if (!digits())
                return false;
        }
        immutable len = j - start;
        char[64] small = void;
        char* z = len < small.length ? small.ptr : cast(char*) malloc(len + 1);
        if (z is null)
        {
            local = true;
            return fail("no memory to read a number");
        }
        memcpy(z, t.ptr + start, len);
        z[len] = 0;
        // 「[Fable 5.2] In the C locale, whatever the host's, and the whole of it.」
        char* end;
        auto c = InC.enter();
        d = strtod(z, &end);
        c.leave();
        immutable whole = end is z + len;
        if (z !is small.ptr)
            free(z);
        if (!whole)
        {
            local = true;
            return fail("a number was not read whole here");
        }
        i = j;
        return true;
    }

    /// 「[Opus 5.5] Any JSON value, read past.」
    bool skip(int depth = 0)
    {
        if (depth > 64)
            return fail("it nests deeper than 64");
        ws();
        if (i >= t.length)
            return fail("it ends early");
        immutable c = t[i];
        if (c == '"')
        {
            immutable keep = used;
            const(char)[] s;
            immutable ok = str(s);
            used = keep;
            return ok;
        }
        if (c == '{' || c == '[')
        {
            immutable close = c == '{' ? '}' : ']';
            i++;
            if (eat(close))
                return true;
            while (true)
            {
                if (c == '{')
                {
                    immutable keep = used;
                    const(char)[] key;
                    if (!str(key) || !eat(':'))
                        return fail("an object is broken");
                    used = keep;
                }
                if (!skip(depth + 1))
                    return false;
                if (eat(','))
                    continue;
                if (eat(close))
                    return true;
                return fail("a list or object does not end");
            }
        }
        if (word("true") || word("false") || word("null"))
            return true;
        double d;
        return number(d) ? true : fail("it holds what is not JSON");
    }

    /// 「[Opus 5.5] Walks one object, handing each member's name to `member`.」
    bool object(scope bool delegate(const(char)[] name) @nogc nothrow member)
    {
        if (!eat('{'))
            return false;
        if (eat('}'))
            return true;
        while (true)
        {
            const(char)[] name;
            if (!str(name) || !eat(':'))
                return fail("an object is broken");
            if (!member(name))
                return false;
            if (eat(','))
                continue;
            if (eat('}'))
                return true;
            return fail("an object does not end");
        }
    }

    bool error(ref Parts p)
    {
        uint seen;
        bool once(uint bit)
        {
            if (seen & bit)
                return fail("a member is there twice");
            seen |= bit;
            return true;
        }

        bool one(const(char)[] name)
        {
            static immutable known = [
                "id", "severity", "context", "title", "why", "at", "code", "path", "raw", "source", "ffi_call",
                "location", "js_stack", "raw_stderr", "requires_reload", "trace"
            ];
            foreach (k, word; known)
                if (same(name, word) && !once(1u << k))
                    return false;
            if (same(name, "id"))
            {
                seen |= 1;
                return str(p.id) ? true : fail("id is not a string");
            }
            if (same(name, "severity"))
            {
                seen |= 2;
                const(char)[] s;
                if (!str(s))
                    return fail("severity is not a string");
                if (same(s, "info"))
                    p.severity = Severity.info;
                else if (same(s, "warn"))
                    p.severity = Severity.warn;
                else if (same(s, "error"))
                    p.severity = Severity.error;
                else if (same(s, "panic"))
                    p.severity = Severity.panic;
                else
                    return fail("severity is not one of info, warn, error, panic");
                return true;
            }
            if (same(name, "context"))
            {
                seen |= 4;
                return context(p.context) ? true : fail("context is not where it happened");
            }
            if (same(name, "title"))
            {
                seen |= 8;
                return str(p.title) ? true : fail("title is not a string");
            }
            if (same(name, "why"))
            {
                seen |= 16;
                return str(p.why) ? true : fail("why is not a string");
            }
            if (same(name, "at"))
            {
                seen |= 32;
                return str(p.at) ? true : fail("at is not a string");
            }
            if (same(name, "code"))
                return code(p.code);
            if (same(name, "path"))
                return optional("path is not a string", p.path);
            if (same(name, "raw"))
                return optional("raw is not a string", p.raw);
            if (same(name, "source"))
                return optional("source is not a string", p.source);
            if (same(name, "ffi_call"))
                return optional("ffi_call is not a string", p.ffiCall);
            if (same(name, "location"))
                return optional("location is not a string", p.location);
            if (same(name, "js_stack"))
                return optional("js_stack is not a string", p.jsStack);
            if (same(name, "raw_stderr"))
                return optional("raw_stderr is not a string", p.rawStderr);
            if (same(name, "requires_reload"))
            {
                if (word("true"))
                    p.requiresReload = true;
                else if (!word("false"))
                    return fail("requires_reload is not true or false");
                return true;
            }
            if (same(name, "trace"))
                return trace(p.trace);
            return skip();
        }

        ws();
        if (i >= t.length || t[i] != '{')
            return fail("not a JSON object");
        if (!object(&one))
            return fail("not a JSON object");
        ws();
        if (i != t.length)
            return fail("there is text after the object");
        static immutable required = ["id", "severity", "context", "title", "why", "at"];
        static immutable missing = [
            "id is missing", "severity is missing", "context is missing", "title is missing", "why is missing",
            "at is missing"
        ];
        foreach (k; 0 .. required.length)
            if (!(seen & (1 << k)))
                return fail(missing[k]);
        return true;
    }

    bool context(ref Context c)
    {
        uint seen;
        bool one(const(char)[] name)
        {
            static immutable known = ["surface", "region", "anchor"];
            foreach (k, word; known)
                if (same(name, word))
                {
                    if (seen & (1u << k))
                        return fail("a member of context is there twice");
                    seen |= 1u << k;
                }
            if (same(name, "surface"))
                return str(c.surface) ? true : fail("context.surface is not a string");
            if (same(name, "region"))
                return optional("context.region is not a string", c.region);
            if (same(name, "anchor"))
            {
                if (word("null"))
                    return true;
                bool x, y;
                bool xy(const(char)[] axis)
                {
                    if (same(axis, "x"))
                        return !x && (x = number(c.anchor.x) && finite(c.anchor.x)) != false;
                    if (same(axis, "y"))
                        return !y && (y = number(c.anchor.y) && finite(c.anchor.y)) != false;
                    return skip();
                }

                if (!object(&xy) || !x || !y)
                    return fail("anchor needs numeric x and y");
                c.placed = true;
                return true;
            }
            return skip();
        }

        return object(&one);
    }

    bool code(ref Code c)
    {
        if (word("null"))
            return true;
        bool domain, reason;
        bool one(const(char)[] name)
        {
            if (same(name, "domain"))
            {
                if (domain)
                    return fail("a member of code is there twice");
                domain = true;
                return str(c.domain) ? true : fail("code.domain is not a string");
            }
            if (same(name, "reason"))
            {
                if (reason)
                    return fail("a member of code is there twice");
                reason = true;
                return str(c.reason) ? true : fail("code.reason is not a string");
            }
            return skip();
        }

        if (!object(&one))
            return fail("code is not a domain and a reason");
        if (c.domain.length == 0)
            return fail("its code names no domain");
        if (c.reason.length == 0)
            return fail("its code has no reason");
        return true;
    }

    bool trace(ref const(char)[][] into)
    {
        if (word("null"))
            return true;
        if (!eat('['))
            return fail("trace is not a list");
        size_t n;
        if (!eat(']'))
        {
            while (true)
            {
                if (n >= lines.length || !str(lines[n]))
                    return fail("trace holds what is not a string");
                n++;
                if (eat(','))
                    continue;
                if (eat(']'))
                    break;
                return fail("trace does not end");
            }
        }
        into = lines[0 .. n];
        return true;
    }
}

bool validUtf8(const(char)[] s)
{
    size_t i;
    while (i < s.length)
    {
        immutable ubyte c = s[i];
        size_t more;
        uint cp;
        if (c < 0x80)
        {
            i++;
            continue;
        }
        else if (c >= 0xC2 && c <= 0xDF)
        {
            more = 1;
            cp = c & 0x1F;
        }
        else if (c >= 0xE0 && c <= 0xEF)
        {
            more = 2;
            cp = c & 0x0F;
        }
        else if (c >= 0xF0 && c <= 0xF4)
        {
            more = 3;
            cp = c & 0x07;
        }
        else
            return false;
        if (s.length - i <= more)
            return false;
        foreach (k; 1 .. more + 1)
        {
            immutable ubyte next = s[i + k];
            if ((next & 0xC0) != 0x80)
                return false;
            cp = (cp << 6) | (next & 0x3F);
        }
        if ((more == 2 && cp < 0x800) || (more == 3 && cp < 0x10000) || cp > 0x10FFFF
                || (cp >= 0xD800 && cp < 0xE000))
            return false;
        i += more + 1;
    }
    return true;
}

void base64(const(char)[] bytes, char[] into)
{
    static immutable alphabet = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/";
    size_t o;
    for (size_t i = 0; i < bytes.length; i += 3)
    {
        immutable left = bytes.length - i;
        immutable uint n = (cast(ubyte) bytes[i] << 16) | (left > 1 ? cast(ubyte) bytes[i + 1] << 8 : 0) | (left > 2
                ? cast(ubyte) bytes[i + 2] : 0);
        into[o++] = alphabet[(n >> 18) & 63];
        into[o++] = alphabet[(n >> 12) & 63];
        into[o++] = left > 1 ? alphabet[(n >> 6) & 63] : '=';
        into[o++] = left > 2 ? alphabet[n & 63] : '=';
    }
}
