module stamp_test;

import stamp : revStamp, pbtStamp, pbtEntry, slugOf, whose, Whose;

// 「[Opus 5.5] The commit an engine names is the one its tree is at: HEAD's whole id in a repository, and」
// 「[Opus 5.5] nothing in a tree that is none, whatever .rev it was copied with.」
static assert(revStamp(true, "0123456789abcdef0123456789abcdef01234567") == "0123456789abcdef0123456789abcdef01234567\n");
static assert(revStamp(true, null) == "");
static assert(revStamp(false, null) == "");

// "every ritual performance to say which version of its .pbt file it was given"
// 「[Opus 5.6] The version is the id git gives the file's bytes: `printf 'hello\n' | git hash-object --stdin`.」
// 「[Opus 5.6] Run, not compiled: Phobos ends a SHA-1 with a cast the compiler does not evaluate.」
unittest {
    assert(pbtStamp("alice/orchard", "orchard.pbt", "hello\n") == "#pbt ce013625030ba8dba906f756967f9e9ca394464a alice/orchard orchard.pbt\n");
    assert(pbtStamp("", "orchard.pbt", "hello\n") == "#pbt ce013625030ba8dba906f756967f9e9ca394464a - orchard.pbt\n");
    // "but what if its not git tracked"
    assert(pbtEntry("hello\n") == "ce013625030ba8dba906f756967f9e9ca394464a 6\nhello\n\n");
}

// 「[Opus 5.6] A remote's address as owner/repo, however it is written.」
static assert(slugOf("git@github.com:alice/orchard.git") == "alice/orchard");
static assert(slugOf("https://github.com/alice/orchard") == "alice/orchard");
static assert(slugOf("ssh://git@github.com/alice/orchard.git/") == "alice/orchard");
static assert(slugOf("orchard") == "");
static assert(slugOf("") == "");

// "i need to be able to tell what version a ritual was given ritual performances"
// 「[Opus 5.6] Copies of several repositories in one directory: .origins says, by what each name begins」
// 「[Opus 5.6] with here, whose it is, and what is left is its name there. One it does not name is as it was.」
private enum ORIGINS = "orchard- alice/orchard\npond- bob/pond\n";
static assert(whose(ORIGINS, "", "orchard-pick.pbt") == Whose("alice/orchard", "pick.pbt"));
static assert(whose(ORIGINS, "", "pond-swim.pbt") == Whose("bob/pond", "swim.pbt"));
static assert(whose(ORIGINS, "", "comet.pbt") == Whose("", "comet.pbt"));
static assert(whose(ORIGINS, "alice/laptop", "comet.pbt") == Whose("alice/laptop", "comet.pbt"));
static assert(whose("", "alice/laptop", "orchard-pick.pbt") == Whose("alice/laptop", "orchard-pick.pbt"));
static assert(whose("pond- bob/pond", "", "pond-swim.pbt") == Whose("bob/pond", "swim.pbt"));
static assert(whose(ORIGINS, "", "pond-") == Whose("", "pond-"));
// 「[Opus 5.6] A dash is nobody: what the names begin with is known, and whose they are is not.」
static assert(whose("pond- -\n", "", "pond-swim.pbt") == Whose("-", "swim.pbt"));
