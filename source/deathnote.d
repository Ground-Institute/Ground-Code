module deathnote;

// 「[Opus 5.6] A driver ended by a signal it can catch writes which one to a file named by」
// 「[Opus 5.6] its pid, and the sweep that finds it gone reads the file. SIGKILL cannot be」
// 「[Opus 5.6] caught, so a driver it ends is still gone without a word.」

import core.sys.posix.signal : SIGILL, SIGTRAP, SIGABRT, SIGBUS, SIGFPE, SIGSEGV, SIGSYS;

const(char)[] signalName(int sig) @nogc nothrow {
    switch (sig) {
        case 1:  return "SIGHUP";
        case 2:  return "SIGINT";
        case 3:  return "SIGQUIT";
        case SIGILL:  return "SIGILL";
        case SIGTRAP: return "SIGTRAP";
        case SIGABRT: return "SIGABRT";
        case SIGBUS:  return "SIGBUS";
        case SIGFPE:  return "SIGFPE";
        case SIGSEGV: return "SIGSEGV";
        case SIGSYS:  return "SIGSYS";
        case 15: return "SIGTERM";
        default: return "";
    }
}

// 「[Opus 5.6] The note is the number and a newline: written from a signal handler, which」
// 「[Opus 5.6] may call nothing that allocates or locks.」
size_t deathNoteInto(int sig, char[] dest) @nogc nothrow {
    char[12] d = 0;
    size_t n;
    int v = sig < 0 ? 0 : sig;
    do { d[n++] = cast(char)('0' + v % 10); v /= 10; } while (v > 0 && n < d.length);
    size_t o;
    foreach_reverse (i; 0 .. n) { if (o >= dest.length) return o; dest[o++] = d[i]; }
    if (o < dest.length) dest[o++] = '\n';
    return o;
}

int signalIn(const(char)[] note) @nogc nothrow {
    int v;
    size_t i;
    while (i < note.length && note[i] >= '0' && note[i] <= '9') { v = v * 10 + (note[i] - '0'); i++; }
    return i == 0 ? 0 : v;
}

private __gshared char[512] notePath = 0;

// 「[Opus 5.6] ~/.local/share/ground/drive-<pid>.died, zero-terminated into dest.」
// 「[Opus 5.6] Built once at start: the handler only reads what this wrote.」
private size_t notePathInto(long pid, ref char[512] dest) {
    import sky : buildGroundPath;
    char[24] digits = 0;
    size_t n;
    long v = pid < 0 ? 0 : pid;
    do { digits[n++] = cast(char)('0' + v % 10); v /= 10; } while (v > 0 && n < digits.length);
    char[24] key = 0;
    foreach (i; 0 .. n) key[i] = digits[n - 1 - i];
    return buildGroundPath(dest, "drive-", key[0 .. n], ".died");
}

private extern (C) void writeDeathNote(int sig) nothrow @nogc {
    import core.sys.posix.fcntl : open, O_WRONLY, O_CREAT, O_TRUNC;
    import core.sys.posix.unistd : write, close, _exit;
    char[16] b = 0;
    auto n = deathNoteInto(sig, b[]);
    auto fd = open(&notePath[0], O_WRONLY | O_CREAT | O_TRUNC, 420); // 0644
    if (fd >= 0) {
        cast(void) write(fd, &b[0], n);
        close(fd);
    }
    _exit(128 + sig);
}

// 「[Opus 5.6] From the driver, once, as it starts.」
void armDeathNote(long pid) {
    import core.sys.posix.signal : sigaction, sigaction_t, sigemptyset, signal,
                                   SIGHUP, SIGINT, SIGQUIT, SIGTERM, SIGPIPE, SIG_IGN;
    if (notePathInto(pid, notePath) == 0) return;
    sigaction_t act;
    act.sa_handler = &writeDeathNote;
    sigemptyset(&act.sa_mask);
    foreach (sig; [SIGHUP, SIGINT, SIGQUIT, SIGTERM]) sigaction(sig, &act, null);
    // 「[Opus 5.6] A reader that is gone is an error on the write, not the end of the driver.」
    signal(SIGPIPE, SIG_IGN);
}

// 「[Opus 5.6] The signal a gone driver noted, or 0. Read once: the note is removed.」
int readDeathNote(long pid) {
    import core.stdc.stdio : fopen, fread, fclose, remove;
    __gshared char[512] path = 0;
    if (notePathInto(pid, path) == 0) return 0;
    auto f = fopen(&path[0], "r");
    if (f is null) return 0;
    char[16] b = 0;
    auto n = fread(&b[0], 1, b.length, f);
    fclose(f);
    remove(&path[0]);
    return signalIn(b[0 .. n]);
}

// "i feels like a truly crshed ground, would leave behind something, a file"
//
// 「[Opus 5.6] Every ground program leaves one: deathnotes/<program>-<pid>.died, written by the program」
// 「[Opus 5.6] as it dies, one line each: the signal, the program, its commit, the session, what it was」
// 「[Opus 5.6] doing, when, and where in it; then the calls it was in. The next hook or courier reads it.」
// 「[Opus 5.6] SIGKILL, which is also what the kernel ends a program with when memory is out, leaves none.」

private immutable int[7] CRASHES = [SIGILL, SIGTRAP, SIGABRT, SIGBUS, SIGFPE, SIGSEGV, SIGSYS];
private enum COMMIT = import(".version");
private enum DIR = "deathnotes";

private __gshared char[512] notesDir = 0;
private __gshared size_t notesDirLen;
private __gshared char[32] program = 0;
private __gshared size_t programLen;
private __gshared char[128] session = 0;
private __gshared size_t sessionLen;
private __gshared char[256] doing = 0;
private __gshared size_t doingLen;
private __gshared size_t imageAt;
private __gshared bool fixed;
private __gshared align(16) ubyte[64 * 1024] ownStack;

// 「[Opus 5.6] Where the program's own code begins, as the linker says it: a static one has no loader to ask.」
version (OSX) private extern (C) extern __gshared ubyte _mh_execute_header;
else {
    private extern (C) extern __gshared ubyte __executable_start;
    private extern (C) extern __gshared ubyte etext;
}

// 「[Opus 5.6] A static ground is musl's, which names no calls: it says their addresses, and addr2line」
// 「[Opus 5.6] names them from the binary of that commit, which keeps its symbols.」
version (CRuntime_Musl) {} else version = NamesCalls;
private extern (C) nothrow @nogc {
    version (NamesCalls) {
        int backtrace(void** buffer, int size);
        void backtrace_symbols_fd(const(void*)* buffer, int size, int fd);
    }
    uint alarm(uint seconds);
    int mkdir(const(char)* path, uint mode); // as errors.d declares it
}

// 「[Opus 5.6] ~/.local/share/ground/deathnotes, zero-terminated into dest.」
size_t deathNotesDirInto(ref char[512] dest) {
    import sky : buildGroundPath;
    return buildGroundPath(dest, DIR, "", "");
}

private void keep(size_t N)(ref char[N] into, ref size_t len, const(char)[] s) nothrow @nogc {
    size_t n;
    foreach (c; s) if (n < N) into[n++] = c == '\n' ? ' ' : c;
    len = n;
}

// 「[Opus 5.6] First in a program's main. A note that cannot have a place is said, not skipped.」
void leaveDeathNotes(const(char)[] name) {
    char[512] dir = 0;
    if (deathNotesDirInto(dir) == 0) {
        import core.stdc.stdio : fputs, stderr;
        fputs("ground: no HOME, so a crash of this program would leave no death note\n", stderr);
        return;
    }
    leaveDeathNotesIn(dir, name);
}

void leaveDeathNotesIn(ref char[512] dir, const(char)[] name) {
    import core.sys.posix.signal : sigaction, sigaction_t, sigemptyset, sigaltstack, stack_t,
                                   SA_SIGINFO, SA_ONSTACK, SA_RESETHAND;
    notesDir = dir;
    notesDirLen = 0;
    while (notesDirLen < notesDir.length && notesDir[notesDirLen] != 0) notesDirLen++;
    keep(program, programLen, name);
    version (OSX) imageAt = cast(size_t) &_mh_execute_header;
    else {
        imageAt = cast(size_t) &__executable_start;
        // 「[Opus 5.6] An ELF of type 2 is loaded where its symbols say, so an address in it is said as it is.」
        fixed = *cast(const(ushort)*) (imageAt + 16) == 2;
    }

    // 「[Opus 5.6] Out of stack there is none left to write from.」
    stack_t own;
    own.ss_sp = ownStack.ptr;
    own.ss_size = ownStack.length;
    sigaltstack(&own, null);

    sigaction_t act;
    act.sa_sigaction = &crashed;
    // 「[Opus 5.6] Reset as it is delivered, so the signal raised again below ends the program as it would have.」
    act.sa_flags = SA_SIGINFO | SA_ONSTACK | cast(int) SA_RESETHAND;
    sigemptyset(&act.sa_mask);
    foreach (sig; CRASHES) sigaction(sig, &act, null);
}

// 「[Opus 5.6] For whom, and at what, as soon as the program knows.」
void deathNoteFor(const(char)[] who, const(char)[] at) nothrow @nogc {
    keep(session, sessionLen, who);
    keep(doing, doingLen, at);
}

// 「[Opus 5.6] The instruction it died at, off the machine's own record of the moment.」
private size_t diedAt(void* context) nothrow @nogc {
    import core.sys.posix.ucontext : ucontext_t;
    if (context is null) return 0;
    auto c = cast(ucontext_t*) context;
    version (OSX) {
        auto words = cast(const(ulong)*) c.uc_mcontext;
        if (words is null) return 0;
        // 「[Opus 5.6] Two words of exception state, then the registers: 29 x, fp, lr, sp on arm64, 16 on x86_64.」
        version (AArch64) return cast(size_t) words[2 + 32];
        else version (X86_64) return cast(size_t) words[2 + 16];
        else return 0;
    } else version (linux) {
        version (X86_64) {
            import core.sys.posix.ucontext : REG_RIP;
            return cast(size_t) c.uc_mcontext.gregs[REG_RIP];
        } else version (AArch64) return cast(size_t) c.uc_mcontext.pc;
        else return 0;
    } else return 0;
}

// 「[Opus 5.6] The frame it died in, and its stack, for the calls that led there.」
version (CRuntime_Musl) private void framesAt(void* context, out size_t frame, out size_t stack) nothrow @nogc {
    import core.sys.posix.ucontext : ucontext_t;
    if (context is null) return;
    auto c = cast(ucontext_t*) context;
    version (X86_64) {
        import core.sys.posix.ucontext : REG_RBP, REG_RSP;
        frame = cast(size_t) c.uc_mcontext.gregs[REG_RBP];
        stack = cast(size_t) c.uc_mcontext.gregs[REG_RSP];
    } else version (AArch64) {
        frame = cast(size_t) c.uc_mcontext.regs[29];
        stack = cast(size_t) c.uc_mcontext.sp;
    }
}

// 「[Opus 5.6] An address as addr2line takes it, or 0 when it is not in the program.」
private size_t inProgram(size_t at) nothrow @nogc {
    version (OSX) auto end = imageAt + 64 * 1024 * 1024;
    else auto end = cast(size_t) &etext;
    if (at < imageAt || at >= end) return 0;
    return fixed ? at : at - imageAt;
}

private size_t hexInto(size_t v, char[] dest) nothrow @nogc {
    char[16] d = 0;
    size_t n;
    do { d[n++] = "0123456789abcdef"[v & 15]; v >>= 4; } while (v > 0 && n < d.length);
    if (dest.length < n + 2) return 0;
    dest[0] = '0'; dest[1] = 'x';
    foreach (i; 0 .. n) dest[2 + i] = d[n - 1 - i];
    return n + 2;
}

private import core.sys.posix.signal : siginfo_t;

private extern (C) void crashed(int sig, siginfo_t*, void* context) nothrow @nogc {
    import core.sys.posix.fcntl : open, O_WRONLY, O_CREAT, O_TRUNC;
    import core.sys.posix.signal : raise;
    import core.stdc.time : time;
    import core.sys.posix.unistd : write, close, getpid;

    // 「[Opus 5.6] Naming the calls below asks the loader, which can wait on a lock the crash holds.」
    cast(void) alarm(2);

    __gshared char[1536] b = 0;
    size_t n;
    void put(const(char)[] s) { foreach (c; s) if (n < b.length) b[n++] = c; }
    void num(ulong v) {
        char[20] d = 0;
        size_t k;
        do { d[k++] = cast(char)('0' + v % 10); v /= 10; } while (v > 0);
        foreach_reverse (i; 0 .. k) put(d[i .. i + 1]);
    }

    // 「[Opus 5.6] Each folder on the way, 0755; one already there is fine, and the open says the rest.」
    foreach (i, c; notesDir[0 .. notesDirLen]) {
        if (c == '/' && i > 0) { b[i] = 0; cast(void) mkdir(&b[0], 493); }
        b[i] = c;
    }
    n = notesDirLen;
    b[n] = 0;
    cast(void) mkdir(&b[0], 493);
    put("/"); put(program[0 .. programLen]); put("-"); num(cast(ulong) getpid()); put(".died");
    if (n < b.length) b[n++] = 0; else b[$ - 1] = 0;
    auto fd = open(&b[0], O_WRONLY | O_CREAT | O_TRUNC, 420); // 0644

    // 「[Opus 5.6] The same from run to run, and nothing when it died outside its own code.」
    auto at = inProgram(diedAt(context));
    n = 0;
    num(cast(ulong) sig); put("\n");
    put(program[0 .. programLen]); put("\n");
    foreach (c; COMMIT) if (c != '\n' && c != '\r' && n < b.length) b[n++] = c;
    put("\n");
    put(session[0 .. sessionLen]); put("\n");
    put(doing[0 .. doingLen]); put("\n");
    num(cast(ulong) time(null)); put("\n");
    char[18] hex = 0;
    if (at != 0) put(hex[0 .. hexInto(at, hex[])]);
    put("\n");

    // 「[Opus 5.6] No file to be had, the note goes to stderr, whoever holds that.」
    auto to = fd >= 0 ? fd : 2;
    cast(void) write(to, &b[0], n);

    // 「[Opus 5.6] The driver's sweep reads a note of its own (ritual/orphan.d).」
    if (notePath[0] != 0) {
        char[16] d = 0;
        auto dn = deathNoteInto(sig, d[]);
        auto own = open(&notePath[0], O_WRONLY | O_CREAT | O_TRUNC, 420);
        if (own >= 0) {
            cast(void) write(own, &d[0], dn);
            close(own);
        }
    }

    version (NamesCalls) {
        void*[32] calls = null;
        auto deep = backtrace(&calls[0], cast(int) calls.length);
        if (deep > 0) backtrace_symbols_fd(cast(const(void*)*) &calls[0], deep, to);
    } else {
        // 「[Opus 5.6] Each line is written as it is found, so what was read is kept.」
        size_t frame, stack;
        framesAt(context, frame, stack);
        enum STACK_MAX = 8 * 1024 * 1024;
        // 「[Opus 5.6] C that keeps no frames stands between where it died and the last frame ground kept. What」
        // 「[Opus 5.6] points into the program there is said as found on the stack, which may be a call or be left over.」
        auto kept = frame >= stack && frame - stack <= STACK_MAX && (frame & 7) == 0;
        auto top = kept && frame - stack < 4096 ? frame : stack + 4096;
        size_t seen;
        for (auto w = (stack + 7) & ~cast(size_t) 7; stack != 0 && w < top && seen < 16; w += size_t.sizeof) {
            auto held = inProgram(*cast(const(size_t)*) w);
            if (held == 0) continue;
            seen++;
            n = 0;
            put("on its stack "); put(hex[0 .. hexInto(held, hex[])]); put("\n");
            cast(void) write(to, &b[0], n);
        }
        // 「[Opus 5.6] Each frame holds the one before it and where it returns to.」
        foreach (_; 0 .. 32) {
            if (frame < stack || frame - stack > STACK_MAX || (frame & 7) != 0) break;
            auto next = (cast(const(size_t)*) frame)[0];
            auto call = inProgram((cast(const(size_t)*) frame)[1]);
            if (call == 0) break;
            n = 0;
            put("called from "); put(hex[0 .. hexInto(call, hex[])]); put("\n");
            cast(void) write(to, &b[0], n);
            if (next <= frame) break;
            frame = next;
        }
    }
    if (fd >= 0) close(fd);
    cast(void) alarm(0);
    cast(void) raise(sig);
}

import errors : GroundError;

// 「[Opus 5.6] The node, or sentry, hears of a death past the outbox: that is posted after a courier」
// 「[Opus 5.6] has handed over, and handing over is what the courier of 2026-12-29 died of.」
__gshared void function(const ref GroundError) postDeath = &postNow;

private void postNow(const ref GroundError err) {
    version (unittest) {} else {
        import errors : postDirect;
        postDirect(err);
    }
}

// 「[Opus 5.6] Every note whose program is gone, told and taken away. With the store shut: the post forks.」
size_t readDeathNotes(bool function(long) alive) {
    import core.sys.posix.dirent : opendir, readdir, closedir;
    import core.stdc.stdio : rename, remove, fopen, fclose, fread;

    char[512] dir = 0;
    auto dl = deathNotesDirInto(dir);
    if (dl == 0) return 0;
    auto d = opendir(&dir[0]);
    if (d is null) return 0;
    scope (exit) closedir(d);

    size_t found;
    for (auto e = readdir(d); e !is null; e = readdir(d)) {
        size_t len;
        while (e.d_name[len] != 0) len++;
        auto name = e.d_name[0 .. len];
        enum END = ".died";
        if (len <= END.length || name[$ - END.length .. $] != END) continue;
        auto stem = name[0 .. $ - END.length];
        size_t dash = stem.length;
        while (dash > 0 && stem[dash - 1] != '-') dash--;
        auto pid = cast(long) signalIn(stem[dash .. $]);
        if (pid <= 0 || alive(pid)) continue;

        char[1024] from = 0, to = 0;
        size_t f, t;
        foreach (c; dir[0 .. dl]) { from[f++] = c; to[t++] = c; }
        from[f++] = '/'; to[t++] = '/';
        if (f + len + ".reading".length >= from.length) continue;
        foreach (c; name) { from[f++] = c; to[t++] = c; }
        foreach (c; ".reading") to[t++] = c;
        // 「[Opus 5.6] Renamed first, so one of two hooks at once has it, and one that dies reading leaves it to see.」
        if (rename(&from[0], &to[0]) != 0) continue;

        __gshared char[8192] note = 0;
        auto file = fopen(&to[0], "r");
        if (file is null) { cast(void) rename(&to[0], &from[0]); continue; }
        auto got = fread(&note[0], 1, note.length, file);
        fclose(file);
        if (tellNote(note[0 .. got], stem, pid)) cast(void) remove(&to[0]);
        found++;
    }
    return found;
}

// 「[Opus 5.6] False when no one could be told, and the note is kept.」
private bool tellNote(const(char)[] note, const(char)[] stem, long pid) {
    import core.stdc.time : time;
    import db : ZBuf;
    import errors : tellDeath;

    const(char)[][7] line;
    size_t at, start;
    foreach (i, c; note) {
        if (c != '\n') continue;
        line[at++] = note[start .. i];
        start = i + 1;
        if (at == line.length) break;
    }
    auto sig = signalIn(note);

    __gshared ZBuf ended;
    ended.reset();
    ended.put("died of ");
    if (signalName(sig).length > 0) ended.put(signalName(sig));
    else if (sig > 0) { ended.put("signal "); ended.putUint(cast(ulong) sig); }
    else ended.put("a signal its death note does not say");
    if (line[6].length > 0) { ended.put(" at "); ended.put(line[6]); }

    __gshared ZBuf said;
    said.reset();
    said.put(line[1].length > 0 ? line[1] : stem);
    said.put(" ");
    said.put(ended.slice());

    import zbuf : ZBufOf;
    __gshared ZBufOf!(8192 + 512) why;
    why.reset();
    why.put("ground "); why.put(line[2]);
    why.put(", pid "); why.putUint(cast(ulong) pid);
    if (line[4].length > 0) { why.put(", at "); why.put(line[4]); }
    why.put("\n");
    why.put(note[start .. $]);

    long when = 0;
    foreach (c; line[5]) if (c >= '0' && c <= '9') when = when * 10 + (c - '0');

    GroundError err;
    err.origin = "ground.died";
    err.message = cast(string) said.slice();
    err.exitCode = -1;
    err.sessionId = cast(string) line[3];
    err.controlName = cast(string) (line[1].length > 0 ? line[1] : stem);
    err.timestamp = when > 0 ? when : cast(long) time(null);
    err.stderr = cast(string) why.slice();
    postDeath(err);
    return tellDeath(err, pid, ended.slice());
}
