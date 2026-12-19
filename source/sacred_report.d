/// 「[Opus 5.5] Where a D program's errors are sent: the DSN is read here, and the address to post to」
/// 「[Opus 5.5] and the line that opens an envelope come from here. The program posts.」
module sacred_report;

@nogc nothrow:

/// 「[Opus 5.5] A DSN, read: https://<key>@<host>/<project>, or https://<key>@<host>/<mount>/<project>.」
/// 「[Opus 5.5] Key, host and project, or it is not one.」
struct Dsn
{
@nogc nothrow:
    private const(char)[] whole;
    private const(char)[] at;
    /// 「[Opus 5.5] What is between the host and the project, its slash at the end; empty for none.」
    private const(char)[] mount;
    private const(char)[] number;

    bool ok() const => number.length > 0;
    const(char)[] host() const => at;
    const(char)[] project() const => number;

    /// 「[Opus 5.5] Where an envelope is posted, written into `into`. Returns its length, or 0 when it」
    /// 「[Opus 5.5] does not fit or this is no DSN.」
    size_t url(char[] into) const
    {
        if (!ok)
            return 0;
        size_t n;
        return put(into, n, "https://") && put(into, n, at) && put(into, n, "/") && put(into, n, mount)
            && put(into, n, "api/") && put(into, n, number) && put(into, n, "/envelope/") ? n : 0;
    }

    /// 「[Opus 5.5] The line that opens an envelope, its newline with it, as `url` writes the address.」
    /// 「[Opus 5.5] The DSN rides in it, so no header carries the key.」
    size_t header(char[] into) const
    {
        if (!ok)
            return 0;
        size_t n;
        return put(into, n, `{"dsn":"`) && put(into, n, whole) && put(into, n, "\"}\n") ? n : 0;
    }
}

/// 「[Opus 5.5] Reads a DSN. What is not one is not ok.」
Dsn readDsn(const(char)[] dsn)
{
    enum scheme = "https://";
    if (dsn.length <= scheme.length || dsn[0 .. scheme.length] != scheme)
        return Dsn.init;
    // 「[Opus 5.5] It is written into JSON as it is, so it holds nothing JSON would escape.」
    foreach (c; dsn)
        if (c <= ' ' || c == '"' || c == '\\' || c >= 0x7f)
            return Dsn.init;
    auto rest = dsn[scheme.length .. $];

    size_t at = rest.length;
    foreach (i, c; rest)
        if (c == '@')
        {
            at = i;
            break;
        }
    if (at == 0 || at == rest.length)
        return Dsn.init;

    auto after = rest[at + 1 .. $];
    size_t slash = after.length;
    foreach (i, c; after)
        if (c == '/')
        {
            slash = i;
            break;
        }
    if (slash == 0 || slash == after.length)
        return Dsn.init;

    auto path = after[slash + 1 .. $];
    while (path.length > 0 && path[$ - 1] == '/')
        path = path[0 .. $ - 1];
    // 「[Opus 5.5] Sentry's rule: the last segment is the project, and what is before it the mount.」
    // 「[Opus 5.5] A query or a fragment is no path: the address would end before the api.」
    size_t last = 0;
    foreach (i, c; path)
    {
        if (c == '?' || c == '#')
            return Dsn.init;
        if (c == '/')
            last = i + 1;
    }
    auto project = path[last .. $];
    if (project.length == 0)
        return Dsn.init;
    foreach (c; project)
        if (c < '0' || c > '9')
            return Dsn.init;

    return Dsn(dsn, after[0 .. slash], path[0 .. last], project);
}

private:

/// 「[Opus 5.5] Writes `part` at `n` and moves `n`; false when it does not fit.」
bool put(char[] into, ref size_t n, const(char)[] part)
{
    foreach (c; part)
    {
        if (n == into.length)
            return false;
        into[n++] = c;
    }
    return true;
}
