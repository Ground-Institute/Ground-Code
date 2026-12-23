module spend;

// "we can know many percent we have expended towards rituals"
// "knowing how much i spend on rituals compared to the rest of the spend is interesting to me"
// "its another ground thing as well"
// "because i want to see it when running ground usage"
//
// 「[Fable 5.2] Claude Code hands the status line what a session has cost so far,」
// 「[Fable 5.2] cost.total_cost_usd, and a ritual's agent is a session with a status line as」
// 「[Fable 5.2] any other. ug keeps what each session spent, hour by hour, and ground reads」
// 「[Fable 5.2] how much of it was spent by sessions a performance names as its agent. One」
// 「[Fable 5.2] module with the statements, compiled into both, so the two binaries cannot」
// 「[Fable 5.2] drift.」

// 「[Fable 5.2] Dollars as Claude Code writes them, in billionths: 0.01234 is 12_340_000.」
// 「[Fable 5.2] -1 when it is no number, or more than a session spends.」
long nanoOf(const(char)[] s) {
    long digits = 0;
    int fraction = 0;
    bool dot = false;
    bool any = false;
    size_t i = 0;
    for (; i < s.length; i++) {
        auto c = s[i];
        if (c == 'e' || c == 'E') break;
        if (c == '.') {
            if (dot) return -1;
            dot = true;
            continue;
        }
        if (c < '0' || c > '9') return -1;
        any = true;
        // 「[Fable 5.2] Past the twelfth place nothing reaches a billionth.」
        if (dot && fraction == 12) continue;
        if (digits > 900_000_000_000_000L) return -1;
        digits = digits * 10 + (c - '0');
        if (dot) fraction++;
    }
    if (!any) return -1;

    int exponent = 0;
    if (i < s.length) {
        i++;
        bool negative = false;
        if (i < s.length && (s[i] == '-' || s[i] == '+')) {
            negative = s[i] == '-';
            i++;
        }
        if (i >= s.length) return -1;
        for (; i < s.length; i++) {
            if (s[i] < '0' || s[i] > '9') return -1;
            if (exponent < 100) exponent = exponent * 10 + (s[i] - '0');
        }
        if (negative) exponent = -exponent;
    }

    int shift = 9 + exponent - fraction;
    for (; shift > 0; shift--) {
        if (digits > 900_000_000_000_000L) return -1;
        digits *= 10;
    }
    for (; shift < 0 && digits > 0; shift++) digits /= 10;
    return digits;
}

// 「[Fable 5.2] What a session spent since ug last saw it, added to the hour it was seen in.」
// 「[Fable 5.2] ?1 the session, ?2 what it has cost so far in billionths, ?3 the hour's first」
// 「[Fable 5.2] second. A cost under the one kept is a session whose count began again, and」
// 「[Fable 5.2] counts whole. A session ug has not seen before spends nothing here: what it」
// 「[Fable 5.2] cost before that is not this hour's.」
enum SPENT_SQL = "INSERT INTO spend (session, hour, nano) "
    ~ "SELECT ?1, ?3, CASE WHEN ?2 >= last_nano THEN ?2 - last_nano ELSE ?2 END FROM session_spend "
    ~ "WHERE session = ?1 AND last_nano <> ?2 "
    ~ "ON CONFLICT(session, hour) DO UPDATE SET nano = nano + excluded.nano";

// 「[Fable 5.2] What the session has cost so far, kept for the next frame. ?4 is now. Run」
// 「[Fable 5.2] after SPENT_SQL, which reads the one before it.」
enum SEEN_SQL = "INSERT INTO session_spend (session, last_nano, seen_at) VALUES (?1, ?2, ?4) "
    ~ "ON CONFLICT(session) DO UPDATE SET last_nano = excluded.last_nano, seen_at = excluded.seen_at "
    ~ "WHERE session_spend.last_nano <> excluded.last_nano";

// 「[Fable 5.2] All that was spent from ?1 on, what of it a ritual's agent spent, and the」
// 「[Fable 5.2] first hour anything was kept in. A performance's session is its agent's when」
// 「[Fable 5.2] an agent was started with it; with none, it is whichever session started in」
// 「[Fable 5.2] its tree first, a person's own, and that is not a ritual's spend.」
enum SHARE_SQL = "SELECT COALESCE(SUM(nano), 0), "
    ~ "COALESCE(SUM(CASE WHEN session IN (SELECT session FROM ritual_position WHERE session <> '' AND agent <> '') "
    ~ "THEN nano ELSE 0 END), 0), COALESCE(MIN(hour), 0) FROM spend WHERE hour >= ?1";

// 「[Fable 5.2] The share in tenths of a percent, as the bars are drawn in.」
long shareTenths(long all, long rituals) {
    if (all <= 0 || rituals <= 0) return 0;
    if (rituals >= all) return 1000;
    return rituals * 1000 / all;
}
