module sentry;

// What a performance says to sentry, and the one way it is said. Names,
// verdicts and codes: what a rite printed, what the agent said and where the
// tree is on disk have no parameter here, so they have no way in.
//
// A log and not a cron check-in. Asked of the ground project on 2026-09-17: a
// monitor upsert without a schedule is refused (422, missing field `schedule`),
// a check-in to a monitor that does not exist is accepted and creates none, and
// a monitor with a schedule reads every interval nobody performed in as missed.
// A ritual is performed when somebody performs it.

import rite : Verdict;

import sacred_report : Dsn, readDsn;

// 「[Fable 5.2] Sized for one log and the widest set of attributes ground sends. A name long」
// 「[Fable 5.2] enough to overrun it is cut, and `over` says so, so a cut envelope is never」
// 「[Fable 5.2] posted as whole.」
struct Envelope {
    char[4096] buf = 0;
    size_t len;
    bool over;
    const(char)[] text() const return { return over ? null : buf[0 .. len]; }
}

private void put(ref Envelope e, const(char)[] s) {
    foreach (c; s) { if (e.len < e.buf.length) e.buf[e.len++] = c; else e.over = true; }
}

private void putEscaped(ref Envelope e, const(char)[] s) {
    foreach (c; s) {
        if (c == '"') e.put(`\"`);
        else if (c == '\\') e.put(`\\`);
        else if (c == '\n') e.put(`\n`);
        else if (c == '\r') e.put(`\r`);
        else if (c == '\t') e.put(`\t`);
        else if (c < 0x20) continue;
        else { char[1] one = [c]; e.put(one[]); }
    }
}

private void putLong(ref Envelope e, long v) {
    if (v < 0) { e.put("-"); v = -v; }
    char[20] d = 0;
    size_t n;
    if (v == 0) d[n++] = '0';
    while (v > 0 && n < d.length) { d[n++] = cast(char)('0' + v % 10); v /= 10; }
    foreach (i; 0 .. n) e.put(d[n - 1 - i .. n - i]);
}

Envelope envelopeUrl(const Dsn d) {
    Envelope e;
    e.len = d.url(e.buf[]);
    return e;
}

// 「[Opus 5.5] The line that opens an envelope, as sacred-error writes it.」
private bool openEnvelope(ref Envelope e, const(char)[] dsn) {
    immutable n = readDsn(dsn).header(e.buf[e.len .. $]);
    if (n == 0) return false;
    e.len += n;
    return true;
}

struct TraceId {
    char[32] buf = 0;
    const(char)[] text() const return { return buf[0 .. 32]; }
}

// Two FNV-1a walks over the performance id, from different offsets, written
// as hex. Not random: the same performance has to find the same trace from
// every process that reports on it.
TraceId traceId(const(char)[] performanceId) {
    static ulong walk(const(char)[] s, ulong h) {
        foreach (c; s) { h ^= cast(ulong) c; h *= 0x100000001b3UL; }
        return h;
    }
    ulong[2] halves = [walk(performanceId, 0xcbf29ce484222325UL),
                       walk(performanceId, 0x84222325cbf29ce4UL)];

    static immutable string HEX = "0123456789abcdef";
    TraceId t;
    foreach (hi, h; halves)
        foreach (i; 0 .. 16)
            t.buf[hi * 16 + i] = HEX[cast(size_t) ((h >> ((15 - i) * 4)) & 0xF)];
    return t;
}

// "errors should go to sentry as errors"
// One item as an envelope of its own, for a process that cannot leave it in
// 「[Fable 5.2] the store for the sky: a store that would not open is the case.」
Envelope logEnvelope(const(char)[] dsn, const Item it) {
    Envelope e;
    if (it.text().length == 0) return e;
    if (!openEnvelope(e, dsn)) return e;
    e.put(`{"type":"log","item_count":1,"content_type":"application/vnd.sentry.items.log+json"}` ~ "\n");
    e.put(`{"items":[`);
    e.put(it.text());
    e.put(`]}` ~ "\n");
    return e;
}

// "errors should go to sentry as errors"
// "sacred-error should be the main owner of what we see as an error, the way an end user would experience it."
// 「[Opus 5.5] An Error as Sentry takes one: an event whose message is its title, with the Error whole」
// 「[Opus 5.5] in contexts as sacred_error, as sacred-error's own report sends it (src/report.ts shown).」
// 「[Opus 5.5] A log is not an error: the node keeps events alone, and a log of level error is skipped.」
struct EventOf(size_t N) {
    char[N] buf = 0;
    size_t len;
    bool over;
    const(char)[] text() const return { return over ? null : buf[0 .. len]; }

    private void put(const(char)[] s) {
        foreach (c; s) { if (len < buf.length) buf[len++] = c; else over = true; }
    }

    private void putEscaped(const(char)[] s) {
        foreach (c; s) {
            if (c == '"') put(`\"`);
            else if (c == '\\') put(`\\`);
            else if (c == '\n') put(`\n`);
            else if (c == '\r') put(`\r`);
            else if (c == '\t') put(`\t`);
            else if (c < 0x20) continue;
            else { char[1] one = [c]; put(one[]); }
        }
    }

    private void putLong(long v) {
        if (v < 0) { put("-"); v = -v; }
        char[20] d = 0;
        size_t n;
        if (v == 0) d[n++] = '0';
        while (v > 0 && n < d.length) { d[n++] = cast(char)('0' + v % 10); v /= 10; }
        foreach (i; 0 .. n) put(d[n - 1 - i .. n - i]);
    }

    private void tag(const(char)[] k, const(char)[] v) {
        put(`,"`);
        putEscaped(k);
        put(`":"`);
        putEscaped(v);
        put(`"`);
    }

    // 「[Opus 5.5] A tag the funnel the event passes through knows and its maker did not (outbox.d」
    // 「[Opus 5.5] leave): put on before the tags close, as ItemOf.stamp puts an attribute on.」
    void stamp(const(char)[] k, const(char)[] v) {
        if (v.length == 0 || over) return;
        if (len < 2 || buf[len - 2 .. len] != "}}") return;
        len -= 2;
        tag(k, v);
        put("}}");
    }
}

alias Event = EventOf!4096;

// 「[Opus 5.5] Sentry's level for a severity sacred-error says: warn is warning, panic is fatal.」
const(char)[] eventLevel(const(char)[] severity) {
    if (severity == "warn") return "warning";
    if (severity == "panic") return "fatal";
    if (severity == "info") return "info";
    return "error";
}

// 「[Opus 5.5] One event for one Error: `whole` is the Error as sacred-error writes it, and」
// 「[Opus 5.5] the event's id is the Error's id walked to 32 hex, so an Error sent twice is」
// 「[Opus 5.5] one event wherever it lands. The session's trace ties it to that session's logs.」
EventOf!N eventOf(size_t N)(long unixSeconds, const(char)[] traceFor, const(char)[] errorId,
                            const(char)[] severity, const(char)[] title, const(char)[] surface,
                            const(char)[] whole) {
    EventOf!N ev;
    auto trace = traceId(traceFor);
    ev.put(`{"event_id":"`);
    ev.put(traceId(errorId).text());
    ev.put(`","timestamp":`);
    ev.putLong(unixSeconds);
    ev.put(`,"platform":"other","logger":"ground","level":"`);
    ev.put(eventLevel(severity));
    auto host = hostName();
    // 「[Opus 5.6] The machine, where Sentry and the node read one: the node puts it on what it sends on.」
    if (host.length > 0) {
        ev.put(`","server_name":"`);
        ev.putEscaped(host);
    }
    ev.put(`","message":{"formatted":"`);
    ev.putEscaped(title);
    ev.put(`"},"contexts":{"trace":{"trace_id":"`);
    ev.put(trace.text());
    ev.put(`","span_id":"`);
    ev.put(trace.text()[0 .. 16]);
    ev.put(`"},"sacred_error":`);
    ev.put(whole);
    ev.put(`},"tags":{"error_id":"`);
    ev.putEscaped(errorId);
    ev.put(`"`);
    ev.tag("surface", surface);
    if (host.length > 0) ev.tag("host", host);
    ev.put("}}");
    return ev;
}

// 「[Opus 5.5] One event as an envelope of its own: Sentry takes one event to an envelope.」
// 「[Opus 5.5] Into dest, as envelopeInto writes a batch; 0 when it did not fit or the dsn is none.」
size_t eventInto(const(char)[] dsn, const(char)[] event, char[] dest) {
    char[1024] header = 0;
    return eventItem(header[0 .. readDsn(dsn).header(header[])], event, dest);
}

// 「[Opus 5.6] The event behind an envelope's header; 0 when there is no header, or it does not fit.」
size_t eventItem(const(char)[] header, const(char)[] event, char[] dest) {
    if (event.length == 0 || header.length == 0 || header.length > dest.length) return 0;
    size_t o = header.length;
    dest[0 .. o] = header[];
    void put(const(char)[] s) { foreach (c; s) if (o < dest.length) dest[o++] = c; }
    put(`{"type":"event","length":`);
    char[20] d = 0;
    size_t n;
    size_t v = event.length;
    do { d[n++] = cast(char)('0' + v % 10); v /= 10; } while (v > 0);
    foreach (i; 0 .. n) put(d[n - 1 - i .. n - i]);
    put("}\n");
    put(event);
    put("\n");
    return o < dest.length ? o : 0;
}

// 「[Opus 5.5] The same, as an Envelope report and reportDetached post: room for ground's own」
// 「[Opus 5.5] (errors.d, ErrorEvent) and its dsn.」
struct EventEnvelope {
    char[20_480] buf = 0;
    size_t len;
    const(char)[] text() const return { return buf[0 .. len]; }
}

EventEnvelope eventEnvelope(const(char)[] dsn, const(char)[] event) {
    EventEnvelope e;
    e.len = eventInto(dsn, event, e.buf[]);
    return e;
}

extern (C) {
    private int fork();
    private int setsid();
    private void _exit(int status);
    private int gethostname(char* name, size_t len);
}

// The machine an item came from, asked once. At compile time there is no
// machine, so it is empty there. A name the system would not give is said as
// that, so an item never goes without one.
const(char)[] hostName() {
    if (__ctfe) return "";
    __gshared char[256] buf = 0;
    __gshared size_t len;
    if (len > 0) return buf[0 .. len];
    if (gethostname(buf.ptr, buf.length) == 0) {
        while (len < buf.length && buf[len] != 0) len++;
    }
    if (len == 0) {
        enum refused = "gethostname gave no name";
        buf[0 .. refused.length] = refused;
        len = refused.length;
    }
    return buf[0 .. len];
}

// Posted from a child that has let go of the hook's pipes. A hook is read by
// Claude Code until its stdout closes, and a post is a network round trip: said
// inline, the notice about a slow hook would be the slowest thing in it.
void reportDetached(E)(const(char)[] dsn, auto ref const E e, const(char)[] owedSession,
                    const(char)[] what) {
    if (dsn.length == 0) return;

    import forkguard : forkClean;
    auto pid = forkClean(what, owedSession);
    if (pid != 0) {
        if (pid < 0) {
            import exec : emitError;
            emitError("sentry.fork", "could not fork to post, so nothing was sent",
                      0, -1, cast(string) owedSession, cast(string) what, "", "", "");
        }
        return;
    }

    setsid();
    {
        import core.stdc.stdio : freopen, stdin, stdout, stderr;
        freopen("/dev/null\0".ptr, "r\0".ptr, stdin);
        freopen("/dev/null\0".ptr, "w\0".ptr, stdout);
        freopen("/dev/null\0".ptr, "w\0".ptr, stderr);
    }
    report(dsn, e, owedSession, what);
    _exit(0);
}

// One log item on its own, without the envelope around it. A hook writes one
// of these to the outbox and exits; the watcher wraps a batch in one envelope.
// 「[Opus 5.5] N is how much it holds: Item is ground's own, and an Error received whole」
// 「[Opus 5.5] (errored.d) takes a larger one, which the batch carries as any other.」
struct ItemOf(size_t N) {
    char[N] buf = 0;
    size_t len;
    bool over;
    bool open;   // between the attributes' `{` and their `}`
    bool first;  // no attribute written yet
    const(char)[] text() const return { return over ? null : buf[0 .. len]; }

    private void put(const(char)[] s) {
        foreach (c; s) { if (len < buf.length) buf[len++] = c; else over = true; }
    }

    private void putEscaped(const(char)[] s) {
        foreach (c; s) {
            if (c == '"') put(`\"`);
            else if (c == '\\') put(`\\`);
            else if (c == '\n') put(`\n`);
            else if (c == '\r') put(`\r`);
            else if (c == '\t') put(`\t`);
            else if (c < 0x20) continue;
            else { char[1] one = [c]; put(one[]); }
        }
    }

    private void putLong(long v) {
        if (v < 0) { put("-"); v = -v; }
        char[20] d = 0;
        size_t n;
        if (v == 0) d[n++] = '0';
        while (v > 0 && n < d.length) { d[n++] = cast(char)('0' + v % 10); v /= 10; }
        foreach (i; 0 .. n) put(d[n - 1 - i .. n - i]);
    }

    private void key(const(char)[] k) {
        if (!first) put(",");
        first = false;
        put(`"`);
        putEscaped(k);
        put(`":{"value":`);
    }

    // A string attribute.
    void str(const(char)[] k, const(char)[] v) {
        key(k);
        put(`"`);
        putEscaped(v);
        put(`","type":"string"}`);
    }

    void num(const(char)[] k, long v) {
        key(k);
        putLong(v);
        put(`,"type":"integer"}`);
    }

    // 「[Opus 5.6] A number with a fraction, as it is spelled: the store holds no float.」
    void real_(const(char)[] k, const(char)[] spelled) {
        key(k);
        put(spelled);
        put(`,"type":"double"}`);
    }

    void flag(const(char)[] k, bool v) {
        key(k);
        put(v ? "true" : "false");
        put(`,"type":"boolean"}`);
    }

    // The attributes' close. Nothing may be added after, except by stamp.
    void close() {
        if (!open) return;
        put("}}");
        open = false;
    }

    // "i want to know on a time series if Fable, or Opus or Sonnet was active"
    // One attribute the builder could not know, put on by the funnel the item
    // passes through on its way to the store: the item is reopened for it and
    // closed again. Nothing to say leaves the item as it was.
    void stamp(const(char)[] k, const(char)[] v) {
        if (v.length == 0 || over) return;
        if (open) { str(k, v); return; }
        if (len < 2 || buf[len - 2 .. len] != "}}") return;
        len -= 2;
        open = true;
        // first stays what it was: an item with attributes takes a comma.
        str(k, v);
        close();
    }
}

alias Item = ItemOf!4096;

Item openItem(long unixSeconds, const(char)[] traceFor, const(char)[] level,
              const(char)[] body_) {
    return openItemOf!4096(unixSeconds, traceFor, level, body_);
}

ItemOf!N openItemOf(size_t N)(long unixSeconds, const(char)[] traceFor, const(char)[] level,
              const(char)[] body_) {
    ItemOf!N it;
    it.put(`{"timestamp":`);
    it.putLong(unixSeconds);
    it.put(`,"trace_id":"`);
    it.put(traceId(traceFor).text());
    it.put(`","level":"`);
    it.put(level);
    it.put(`","body":"`);
    it.putEscaped(body_);
    it.put(`","attributes":{`);
    it.open = true;
    it.first = true;
    auto host = hostName();
    if (host.length > 0) it.str("host", host);
    return it;
}

// A batch of items already spelled out, wrapped in one envelope. Logs and
// metrics are two item types and go in two envelopes.
enum BATCH_CAP = 262_144;

struct Batch(size_t N = BATCH_CAP) {
    char[N] buf = 0;
    size_t len;
    size_t count;
    bool over;

    // Room for one more item of this size, with the envelope's own bytes.
    bool fits(size_t itemLen) const { return len + itemLen + 512 < buf.length; }

    void add(const(char)[] item) {
        if (!fits(item.length)) { over = true; return; }
        if (count > 0) buf[len++] = ',';
        foreach (c; item) buf[len++] = c;
        count++;
    }
}

// The whole envelope for a batch: header, item header with the count, and
// the items as one list. Empty when the batch holds nothing.
size_t envelopeInto(B)(const ref B b, const(char)[] dsn, const(char)[] contentType,
                       const(char)[] itemType, char[] dest) {
    if (b.count == 0) return 0;
    size_t o = readDsn(dsn).header(dest);
    if (o == 0) return 0;
    void put(const(char)[] s) { foreach (c; s) if (o < dest.length) dest[o++] = c; }
    void num(size_t v) {
        char[20] d = 0;
        size_t n;
        if (v == 0) d[n++] = '0';
        while (v > 0) { d[n++] = cast(char)('0' + v % 10); v /= 10; }
        foreach (i; 0 .. n) put(d[n - 1 - i .. n - i]);
    }
    put("{\"type\":\"");
    put(itemType);
    put(`","item_count":`);
    num(b.count);
    put(`,"content_type":"`);
    put(contentType);
    put("\"}\n{\"items\":[");
    put(b.buf[0 .. b.len]);
    put("]}\n");
    return o < dest.length ? o : 0;
}

enum LOG_TYPE = "log";
enum LOG_CONTENT = "application/vnd.sentry.items.log+json";
enum METRIC_TYPE = "trace_metric";
enum METRIC_CONTENT = "application/vnd.sentry.items.trace-metric+json";

// One distribution metric, spelled out. `attrs` come in key, value pairs.
Item metricItem(long unixSeconds, const(char)[] traceFor, const(char)[] name,
                long value, const(char)[] unit) {
    Item it;
    it.put(`{"timestamp":`);
    it.putLong(unixSeconds);
    it.put(`,"trace_id":"`);
    it.put(traceId(traceFor).text());
    it.put(`","type":"distribution","name":"`);
    it.putEscaped(name);
    it.put(`","value":`);
    it.putLong(value);
    it.put(`,"unit":"`);
    it.put(unit);
    it.put(`","attributes":{`);
    it.open = true;
    it.first = true;
    auto host = hostName();
    if (host.length > 0) it.str("host", host);
    return it;
}

enum SPAN_TYPE = "span";
enum SPAN_CONTENT = "application/vnd.sentry.items.span.v2+json";

// 「[Opus 5.6] A span that is its whole trace: `traceFor` names it, and it ended at `unixSeconds`」
// 「[Opus 5.6] having taken `tookUs`. Its attributes stay open for the caller, as an item's do.」
// 「[Opus 5.6] What sentry refuses a span without is here (develop.sentry.dev/sdk/telemetry/spans).」
Item spanItem(long unixSeconds, long tookUs, const(char)[] traceFor, const(char)[] op,
              const(char)[] name, const(char)[] version_) {
    Item it;
    auto trace = traceId(traceFor);
    auto id = trace.text()[0 .. 16];
    void seconds(long us) {
        it.putLong(us / 1_000_000);
        it.put(".");
        for (long place = 100_000; place > 0; place /= 10) it.putLong(us / place % 10);
    }
    it.put(`{"trace_id":"`);
    it.put(trace.text());
    it.put(`","span_id":"`);
    it.put(id);
    it.put(`","name":"`);
    it.putEscaped(name);
    it.put(`","status":"ok","is_segment":true,"start_timestamp":`);
    seconds(unixSeconds * 1_000_000 - tookUs);
    it.put(`,"end_timestamp":`);
    seconds(unixSeconds * 1_000_000);
    it.put(`,"attributes":{`);
    it.open = true;
    it.first = true;
    it.str("sentry.segment.name", name);
    it.str("sentry.segment.id", id);
    it.str("sentry.segment.name.source", "custom");
    it.str("sentry.trace_lifecycle", "stream");
    it.str("sentry.sdk.name", "ground");
    it.str("sentry.sdk.version", version_);
    it.str("sentry.origin", "manual");
    it.str("sentry.platform", "other");
    it.str("sentry.op", op);
    auto host = hostName();
    if (host.length > 0) it.str("host", host);
    return it;
}

// 「[Opus 5.6] The envelope for that span. Sentry takes spans only under a header that names their」
// 「[Opus 5.6] trace, and drops them when one is of another, so a span has an envelope of its own.」
Envelope spanEnvelope(const(char)[] dsn, const(char)[] traceFor, const(char)[] rate, const ref Item it) {
    Envelope e;
    enum scheme = "https://";
    if (it.text().length == 0 || !openEnvelope(e, dsn)) return e;
    size_t at = scheme.length;
    while (at < dsn.length && dsn[at] != '@' && dsn[at] != ':') at++;
    e.len -= "}\n".length;
    e.put(`,"trace":{"trace_id":"`);
    e.put(traceId(traceFor).text());
    e.put(`","public_key":"`);
    e.put(dsn[scheme.length .. at]);
    e.put(`","sample_rate":"`);
    e.put(rate);
    e.put(`","sampled":"true"}}` ~ "\n");
    e.put(`{"type":"` ~ SPAN_TYPE ~ `","item_count":1,"content_type":"` ~ SPAN_CONTENT ~ `"}` ~ "\n");
    e.put(`{"items":[`);
    e.put(it.text());
    e.put(`]}` ~ "\n");
    return e;
}

// One envelope, posted. The status sentry answered with, or 0 when curl gave
// none. The dsn rides inside the envelope, so no header carries the key.
int postEnvelope(const(char)[] dsn, const Envelope e) {
    return postText(dsn, e.text()).status;
}

// An envelope already spelled out, posted, with everything libcurl said.
import http : Http;
Http postText(const(char)[] dsn, const(char)[] envelope) {
    import http : httpPost;
    auto url = envelopeUrl(readDsn(dsn));
    if (url.text().length == 0 || envelope.length == 0) return Http.init;
    return httpPost(url.text(), envelope, null, 20, "application/x-sentry-envelope");
}

// "We don't want to send to Sentry directly if Q is down."
// "No matter what like node you address."
// 「[Opus 5.6] Where one error is posted: the node this ground already names (nodeconfig.d), and sentry alone for」
// 「[Opus 5.6] a ground that names none. A node that did not take it is asked again, and sentry never in its place:」
// 「[Opus 5.6] from kapteyn 500 errors reached sentry that way on 2027-01-01, past the day's cap the node holds.」
Http eventTo(alias toNode, alias toSentry)(const(char)[] node, const(char)[] dsn) {
    return node.length > 0 ? toNode(node) : toSentry(dsn);
}

// 「[Opus 5.6] Where a node takes errors, after its own address: QNTX's ix/sentry, as the sender ground.」
enum NODE_TAKES = "/ix/sentry/api/1/envelope/?sentry_key=ground";

// 「[Opus 5.6] One error posted now, to the node by its address or to sentry by its dsn.」
Http postEvent(const(char)[] node, const(char)[] dsn, const(char)[] event, char[] envelope) {
    Http toNode(const(char)[] at) {
        import http : httpPost;
        import zbuf : ZBuf;
        ZBuf url;
        url.put(at);
        url.put(NODE_TAKES);
        auto n = eventItem("{}\n", event, envelope);
        return n == 0 ? Http.init : httpPost(url.slice(), envelope[0 .. n], null, 20, "application/x-sentry-envelope");
    }
    Http toSentry(const(char)[] to) {
        auto n = eventInto(to, event, envelope);
        return postText(to, envelope[0 .. n]);
    }
    return eventTo!(toNode, toSentry)(node, dsn);
}

// 「[Opus 5.6] The same from a child that has let go of the hook's pipes, as reportDetached posts. This is the one」
// 「[Opus 5.6] error no store holds, since the store would not open: one the node did not take is left as a」
// 「[Opus 5.6] breadcrumb, whole.」
void reportEventDetached(const(char)[] node, const(char)[] dsn, const(char)[] event,
                         const(char)[] owedSession, const(char)[] what) {
    if (node.length == 0) { reportDetached(dsn, eventEnvelope(dsn, event), owedSession, what); return; }

    import forkguard : forkClean;
    auto pid = forkClean(what, owedSession);
    if (pid != 0) {
        if (pid < 0) {
            import exec : emitError;
            emitError("sentry.fork", "could not fork to post, so nothing was sent",
                      0, -1, cast(string) owedSession, cast(string) what, "", "", "");
        }
        return;
    }

    setsid();
    {
        import core.stdc.stdio : freopen, stdin, stdout, stderr;
        freopen("/dev/null\0".ptr, "r\0".ptr, stdin);
        freopen("/dev/null\0".ptr, "w\0".ptr, stdout);
        freopen("/dev/null\0".ptr, "w\0".ptr, stderr);
    }
    __gshared char[280_000] envelope = void;
    if (postEvent(node, "", event, envelope[]).status != 200) {
        import errors : sayAside;
        sayAside("sentry.node", "the store would not open, and the node did not take this error", -1,
                 owedSession, what, event);
    }
    _exit(0);
}

// Posts, and says so when it did not land. No dsn anywhere is nowhere to
// report, which is a pbt that asked for nothing and not a failure.
void report(E)(const(char)[] dsn, auto ref const E e, const(char)[] owedSession,
            const(char)[] ritual) {
    import exec : emitError;
    if (dsn.length == 0) return;

    if (e.text().length == 0) {
        emitError("sentry.envelope",
                  "the dsn is not https://<key>@<host>/<project>, or a name overran the envelope, so nothing was posted",
                  0, -1, cast(string) owedSession, cast(string) ritual, "", "", "");
        return;
    }

    auto code = postText(dsn, e.text()).status;
    if (code == 200) return;

    __gshared char[64] said = 0;
    size_t n;
    void say(const(char)[] s) { foreach (c; s) if (n < said.length) said[n++] = c; }
    if (code == 0) say("sentry gave no answer to the post");
    else {
        say("sentry answered the post with HTTP ");
        char[3] d = [cast(char)('0' + code / 100 % 10), cast(char)('0' + code / 10 % 10),
                     cast(char)('0' + code % 10)];
        say(d[]);
    }
    emitError("sentry.post", cast(string) said[0 .. n], 0, -1,
              cast(string) owedSession, cast(string) ritual, "", "", "");
}

private void putAttr(ref Envelope e, const(char)[] key, const(char)[] value, bool last = false) {
    e.put(`"`);
    e.put(key);
    e.put(`":{"value":"`);
    e.putEscaped(value);
    e.put(`","type":"string"}`);
    if (!last) e.put(",");
}

// Envelope header, item header, and one log up to where its attributes open.
private bool openLog(ref Envelope e, const(char)[] dsn, long unixSeconds,
                     const(char)[] performance, const(char)[] level) {
    if (!openEnvelope(e, dsn)) return false;
    e.put(`{"type":"log","item_count":1,"content_type":"application/vnd.sentry.items.log+json"}` ~ "\n");
    e.put(`{"items":[{"timestamp":`);
    e.putLong(unixSeconds);
    e.put(`,"trace_id":"`);
    e.put(traceId(performance).text());
    e.put(`","level":"`);
    e.put(level);
    e.put(`","body":"`);
    return true;
}

private immutable string[3] VERDICT_WORD = ["advance", "hold", "halt"];

// Everything said about one rite's verdict. Names, codes, counts and times:
// a field for what the rite printed does not exist, so it cannot be filled.
struct RiteReport {
    const(char)[] performance;
    const(char)[] ritual;
    const(char)[] rite;
    Verdict verdict;
    int code;
    // What the author declared the code is read against.
    int pass;
    int[8] catches;
    size_t catchCount;
    long tookMs;             // this asking: the rite's commands, start to verdict
    long openMs;             // since the walk arrived at this rite
    size_t evals;            // times this rite has been asked
    size_t gotos;            // jumps taken this performance, against maxGoto
    size_t maxGoto;
    const(char)[] jumpedTo;  // the goto this verdict took, empty when none
    bool gotoSpent;          // halted because max_goto was reached
    bool evalsSpent;         // halted because the eval bound was reached
    // "any of jev's answers need to end up in sentry for future analysis" —
    // Jev's reply as Jev sent it, empty for a rite Jev was not asked.
    const(char)[] jev;
}

// A number Sentry can chart: four decimals, built without a C call so the
// envelope test can run at compile time.
private void putDouble(ref Envelope e, const(char)[] key, double v) {
    e.put(`"`);
    e.put(key);
    e.put(`":{"value":`);
    if (v < 0) { e.put("-"); v = -v; }
    long scaled = cast(long) (v * 10_000 + 0.5);
    e.putLong(scaled / 10_000);
    e.put(".");
    auto f = scaled % 10_000;
    char[4] d;
    foreach_reverse (i; 0 .. 4) { d[i] = cast(char)('0' + f % 10); f /= 10; }
    e.put(d[]);
    e.put(`,"type":"double"},`);
}

private void putNum(ref Envelope e, const(char)[] key, long v) {
    e.put(`"`);
    e.put(key);
    e.put(`":{"value":`);
    e.putLong(v);
    e.put(`,"type":"integer"},`);
}

private void putFlag(ref Envelope e, const(char)[] key, bool v, bool last = false) {
    e.put(`"`);
    e.put(key);
    e.put(`":{"value":`);
    e.put(v ? "true" : "false");
    e.put(`,"type":"boolean"}`);
    if (!last) e.put(",");
}

// One rite, one verdict, sent when it lands.
Envelope riteEnvelope(const(char)[] dsn, long unixSeconds, const RiteReport r) {
    Envelope e;
    auto word = VERDICT_WORD[cast(size_t) r.verdict];
    if (!openLog(e, dsn, unixSeconds, r.performance,
                 r.verdict == Verdict.Halt ? "error" : "info"))
        return Envelope.init;

    e.putEscaped(r.ritual);
    e.put(" ");
    e.putEscaped(r.rite);
    e.put(" ");
    e.put(word);
    if (r.gotoSpent) e.put(", max_goto spent");
    else if (r.evalsSpent) e.put(", max_evals spent");
    else if (r.jumpedTo.length > 0) {
        e.put(", goto ");
        e.putEscaped(r.jumpedTo);
    }
    e.put(`","attributes":{`);
    if (hostName().length > 0) e.putAttr("host", hostName());
    e.putAttr("performance", r.performance);
    e.putAttr("ritual", r.ritual);
    e.putAttr("rite", r.rite);
    e.putAttr("verdict", word);
    if (r.jumpedTo.length > 0) e.putAttr("goto", r.jumpedTo);

    // Jev's answer in its own fields, typed so a series can be drawn from
    // them, and the reply whole so nothing of it is lost to the reading.
    if (r.jev.length > 0) {
        import noul : jevAnswer, JevAnswer;
        JevAnswer a;
        if (jevAnswer(r.jev, r.rite, a)) {
            e.putAttr("jev_type", a.type);
            if (a.type == "noul") e.putDouble("jev_noul", a.noul);
            if (a.type == "score") {
                e.putDouble("jev_score", a.score);
                e.putDouble("jev_confidence", a.confidence);
                e.putNum("jev_level", a.level);
            }
            if (a.type == "choice") {
                e.putAttr("jev_choice", a.choice());
                e.putDouble("jev_confidence", a.confidence);
            }
        }
        // The answers alone. The usage beside them is a measurement, sent as
        // one by jevMetricsEnvelope, and its key names got the whole reply
        // filtered by Sentry on 2026-09-27.
        import noul : answersOf;
        e.putAttr("jev_reply", answersOf(r.jev));
    }

    // A list has no attribute type, so the codes go as the author wrote them.
    e.put(`"catches":{"value":"`);
    foreach (i; 0 .. r.catchCount) {
        if (i > 0) e.put(",");
        e.putLong(r.catches[i]);
    }
    e.put(`","type":"string"},`);

    e.putNum("code", r.code);
    e.putNum("pass", r.pass);
    e.putNum("took_ms", r.tookMs);
    e.putNum("open_ms", r.openMs);
    e.putNum("evals", cast(long) r.evals);
    e.putNum("gotos", cast(long) r.gotos);
    e.putNum("max_goto", cast(long) r.maxGoto);
    e.putFlag("max_goto_hit", r.gotoSpent);
    e.putFlag("max_evals_hit", r.evalsSpent, true);
    e.put(`}}]}` ~ "\n");
    return e;
}

// What one asking of Jev cost, as two measurements on the performance's
// trace. Empty when the rite was not Jev's or the reply carried no usage.
Envelope jevMetricsEnvelope(const(char)[] dsn, long unixSeconds, const RiteReport r) {
    import noul : jevAnswer, JevAnswer;
    Envelope e;
    if (r.jev.length == 0) return e;
    JevAnswer a;
    if (!jevAnswer(r.jev, r.rite, a)) return e;
    if (a.inputTokens < 0 && a.outputTokens < 0) return e;

    Batch!(3072) b;
    void one(const(char)[] name, long value) {
        auto m = metricItem(unixSeconds, r.performance, name, value, "none");
        m.str("performance", r.performance);
        m.str("ritual", r.ritual);
        m.str("rite", r.rite);
        m.str("jev_type", a.type);
        m.close();
        b.add(m.text());
    }
    if (a.inputTokens >= 0) one("ground.jev.input", a.inputTokens);
    if (a.outputTokens >= 0) one("ground.jev.output", a.outputTokens);
    e.len = envelopeInto(b, dsn, METRIC_CONTENT, METRIC_TYPE, e.buf[]);
    e.over = b.over || e.len == 0;
    return e;
}

// The start of a performance and its ending, in the ending's own word.
// `agent` is what became of the agent at an ending: stopped, failed or unbound,
// and empty at a start, where there is none to have stopped. One left running
// outranks how the ritual ended, because it is the one that costs the machine.
Envelope performanceEnvelope(const(char)[] dsn, long unixSeconds, const(char)[] performance,
                             const(char)[] ritual, const(char)[] state,
                             const(char)[] agent = "", const(char)[] why = "") {
    Envelope e;
    bool leaked = agent.length > 0 && agent != "stopped";
    auto level = (leaked || state == "halted") ? "error" : state == "aborted" ? "warn" : "info";
    if (!openLog(e, dsn, unixSeconds, performance, level)) return Envelope.init;

    e.putEscaped(ritual);
    e.put(" ");
    e.putEscaped(state);
    if (leaked) {
        e.put(", agent ");
        e.putEscaped(agent);
    }
    if (why.length > 0) {
        e.put(": ");
        e.putEscaped(why);
    }
    e.put(`","attributes":{`);
    if (hostName().length > 0) e.putAttr("host", hostName());
    e.putAttr("performance", performance);
    e.putAttr("ritual", ritual);
    if (agent.length > 0) e.putAttr("agent", agent);
    if (why.length > 0) e.putAttr("why", why);
    e.putAttr("state", state, true);
    e.put(`}}]}` ~ "\n");
    return e;
}

unittest {
    // "yes add host"
    // book: sentry-hostName
    import matcher : contains;
    enum dsn = "https://key123@o1.ingest.example/42";
    auto host = hostName();
    assert(host.length > 0, "a machine has a name");

    auto it = openItem(1000, "s", "info", "x");
    it.close();
    assert(contains(it.text(), `"attributes":{"host":{"value":"`));
    assert(contains(it.text(), host));

    auto m = metricItem(1000, "s", "ground.hook.duration", 1, "microsecond");
    m.close();
    assert(contains(m.text(), `"attributes":{"host":{"value":"`));
    assert(contains(m.text(), host));

    RiteReport r;
    r.performance = "p-1";
    r.ritual = "p";
    r.rite = "R";
    auto rite = riteEnvelope(dsn, 1000, r);
    assert(contains(rite.text(), `"attributes":{"host":{"value":"`));
    assert(contains(rite.text(), host));

    auto perf = performanceEnvelope(dsn, 1000, "p-1", "p", "done");
    assert(contains(perf.text(), `"attributes":{"host":{"value":"`));
    assert(contains(perf.text(), host));
}

// At compile time there is no machine, so the items spelled out in
// sentry_test.d carry no host.
static assert(hostName() == "");
