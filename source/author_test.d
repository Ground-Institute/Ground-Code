module author_test;

// "so each agent session should get it's own key an identity? so they also stop comitting as me?"

version (Posix):

import author;
import zbuf : ZBuf;
import matcher : indexOf;

// 「[Fable 5.2] A home of the test's own, a session's key kept in it, and where its name is kept.」
private const(char)* testSession(const(char)[] id, ref char[256] nameAt, ref ZBuf did) {
    import core.stdc.stdio : snprintf;
    import core.sys.posix.stdlib : setenv;
    import core.sys.posix.unistd : getpid;
    import naming : sessionKeyFile;
    import sacred_error : SacredError;
    import signed : keepKey, putDID;
    char[256] home;
    snprintf(home.ptr, home.length, "/tmp/ground-author-%d", getpid());
    setenv("HOME", home.ptr, 1);
    auto keyAt = sessionKeyFile(id);
    assert(keyAt !is null);
    SacredError why;
    auto key = keepKey(keyAt, why);
    assert(key.held, "the session's key was not kept");
    did.reset();
    putDID(did, key.public_);
    snprintf(nameAt.ptr, nameAt.length, "/tmp/ground-author-%d/.qntx/sessions/%.*s/name", getpid(), cast(int) id.length, id.ptr);
    return keyAt;
}

private void named(ref char[256] nameAt, const(char)[] name) {
    import core.stdc.stdio : fopen, fwrite, fputs, fclose;
    auto f = fopen(nameAt.ptr, "w");
    assert(f !is null, "the name was not written");
    fwrite(name.ptr, 1, name.length, f);
    fputs("\nhttps://laye.example\nuser\n", f);
    fclose(f);
}

// 「[Fable 5.2] Who a commit is by once a shell has run the file, as git reads its environment:」
// 「[Fable 5.2] the author, a bar, the committer. What the test's own shell holds is put away first.」
private const(char)[] byWhom(const(char)[] envAt) {
    import core.stdc.stdio : snprintf, fread;
    import sessionstart : popen, pclose;
    __gshared char[1024] command;
    __gshared char[1024] said;
    snprintf(command.ptr, command.length,
        "sh -c 'unset GIT_AUTHOR_NAME GIT_AUTHOR_EMAIL GIT_COMMITTER_NAME GIT_COMMITTER_EMAIL; . \"$1\"; "
        ~ "printf \"%%s <%%s>|%%s <%%s>\" \"$GIT_AUTHOR_NAME\" \"$GIT_AUTHOR_EMAIL\" \"$GIT_COMMITTER_NAME\" \"$GIT_COMMITTER_EMAIL\"' sh '%.*s'",
        cast(int) envAt.length, envAt.ptr);
    auto p = popen(command.ptr, "r");
    assert(p !is null);
    auto n = fread(said.ptr, 1, said.length, p);
    pclose(p);
    return said[0 .. n];
}

private const(char)[] envFile(ref char[256] at, const(char)[] id) {
    import core.stdc.stdio : snprintf, remove;
    import core.sys.posix.unistd : getpid;
    auto n = snprintf(at.ptr, at.length, "/tmp/ground-author-%d/env-%.*s", getpid(), cast(int) id.length, id.ptr);
    remove(at.ptr);
    return at[0 .. n];
}

private long sizeOf(const(char)[] at) {
    import core.stdc.stdio : fopen, fseek, ftell, fclose, SEEK_END;
    auto f = fopen(at.ptr, "r");
    if (f is null) return -1;
    fseek(f, 0, SEEK_END);
    auto n = ftell(f);
    fclose(f);
    return n;
}

// 「[Fable 5.2] A commit made in a session is by the session: its name, at the address its DID」
// 「[Fable 5.2] is at the host it was named at, as QNTX's Node Agent's is (server/claude_git.go).」
// 「[Fable 5.2] Author and committer both: the person made neither.」
unittest {
    // 「[Fable 5.2, Opus 5.5] book: author-1」
    char[256] nameAt, envAt;
    ZBuf did, why;
    auto keyAt = testSession("ses-author", nameAt, did);
    named(nameAt, "Alder");
    auto env = envFile(envAt, "author");
    keepAuthor(keyAt, "https://laye.example:8443/x", env, why);
    assert(why.len == 0, why.slice());

    ZBuf one;
    one.put("Alder <");
    one.put(did.slice()["did:key:".length .. $]);
    one.put("@laye.example>");
    ZBuf both;
    both.put(one.slice());
    both.put("|");
    both.put(one.slice());
    assert(byWhom(env) == both.slice(), byWhom(env));

    // "why would ground ask for a rename, its the same session"
    // 「[Fable 5.2] A session that takes another name commits by that one from then on.」
    named(nameAt, "Birch");
    assert(indexOf(byWhom(env), "Birch <") == 0, byWhom(env));

    // 「[Fable 5.2] A session that starts again, resumed or compacted, is written down once.」
    auto was = sizeOf(env);
    keepAuthor(keyAt, "https://laye.example:8443/x", env, why);
    assert(why.len == 0, why.slice());
    assert(sizeOf(env) == was, "the session's author was written a second time");
}

// 「[Fable 5.2] A session with no name is nobody to commit as: git is told nothing, and says so itself.」
unittest {
    char[256] nameAt, envAt;
    ZBuf did, why;
    auto keyAt = testSession("ses-unnamed", nameAt, did);
    auto env = envFile(envAt, "unnamed");
    keepAuthor(keyAt, "https://laye.example", env, why);
    assert(why.len == 0, why.slice());
    assert(byWhom(env) == " <>| <>", byWhom(env));
}

// 「[Fable 5.2] What another hook wrote there stays, and a harness that hands no file is asked nothing.」
unittest {
    import core.stdc.stdio : fopen, fputs, fclose;
    char[256] nameAt, envAt;
    ZBuf did, why;
    auto keyAt = testSession("ses-beside", nameAt, did);
    named(nameAt, "Alder");
    auto env = envFile(envAt, "beside");
    auto f = fopen(env.ptr, "w");
    fputs("export GIT_AUTHOR_DATE='2026-12-09T00:00:00'\n", f);
    fclose(f);
    auto was = sizeOf(env);
    keepAuthor(keyAt, "https://laye.example", env, why);
    assert(why.len == 0, why.slice());
    assert(sizeOf(env) > was, "nothing was written beside what stood there");
    assert(indexOf(byWhom(env), "Alder <") == 0, byWhom(env));

    keepAuthor(keyAt, "https://laye.example", null, why);
    assert(why.len == 0, why.slice());
}

// 「[Fable 5.2] A file that cannot be written is said, with where and why.」
unittest {
    char[256] nameAt;
    ZBuf did, why;
    auto keyAt = testSession("ses-unwritten", nameAt, did);
    keepAuthor(keyAt, "https://laye.example", "/tmp/ground-author-no-such-folder/env", why);
    assert(indexOf(why.slice(), "/tmp/ground-author-no-such-folder/env") >= 0, why.slice());
    assert(indexOf(why.slice(), "commits") >= 0, why.slice());
}

// 「[Fable 5.2] The host a node answers on, out of its address.」
unittest {
    assert(hostOfNode("https://laye.ground.institute") == "laye.ground.institute");
    assert(hostOfNode("http://l.localhost:8760/x") == "l.localhost");
    assert(hostOfNode("laye.example") == "laye.example");
    assert(hostOfNode("") == "localhost");
}
