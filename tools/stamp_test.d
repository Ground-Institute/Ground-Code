module stamp_test;

import stamp : revStamp, pbtStamp, pbtEntry;

// 「[Opus 5.5] The commit an engine names is the one its tree is at: HEAD's whole id in a repository, and」
// 「[Opus 5.5] nothing in a tree that is none, whatever .rev it was copied with.」
static assert(revStamp(true, "0123456789abcdef0123456789abcdef01234567") == "0123456789abcdef0123456789abcdef01234567\n");
static assert(revStamp(true, null) == "");
static assert(revStamp(false, null) == "");

// "every ritual performance to say which version of its .pbt file it was given"
// 「[Opus 5.6] The version is the id git gives the file's bytes: `printf 'hello\n' | git hash-object --stdin`.」
// 「[Opus 5.6] Run, not compiled: Phobos ends a SHA-1 with a cast the compiler does not evaluate.」
unittest {
    assert(pbtStamp("orchard.pbt", "hello\n") == "#pbt orchard.pbt ce013625030ba8dba906f756967f9e9ca394464a\n");
    // "but what if its not git tracked"
    assert(pbtEntry("hello\n") == "ce013625030ba8dba906f756967f9e9ca394464a 6\nhello\n\n");
}
