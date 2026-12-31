module storedir;

// 「[Opus 5.6] Apart from the store itself (db.d): the row reads which node is named here (nodeconfig.d), and opens no store of ground's for it.」

import zbuf : ZBuf;
import core.stdc.stdlib : getenv;

// 「[Opus 5.6] Said as db.d and errors.d say it: on a Mac mode_t is 16 bits, and two sayings of one C function do not compile together.」
extern (C) int mkdir(const(char)* path, uint mode);

// 「[Opus 5.6] The directory the store and the files beside it live in, made on the way.」
const(char)[] storeDir() {
    __gshared ZBuf pathBuf;
    pathBuf.reset();

    version (unittest) {
        // 「[Opus 5.6] A test process opens a store of its own: every test that ended in an」
        // 「[Opus 5.6] error wrote it into the real one, one run at a time.」
        import core.sys.posix.unistd : getpid;
        auto tmp = getenv("TMPDIR\0".ptr);
        size_t tmpLen = 0;
        if (tmp !is null) while (tmp[tmpLen] != 0) tmpLen++;
        auto dir = tmpLen > 0 ? tmp[0 .. tmpLen] : "/tmp";
        if (dir.length > 1 && dir[$ - 1] == '/') dir = dir[0 .. $ - 1];
        pathBuf.put(dir);
        pathBuf.put("/ground-unittest-");
        pathBuf.putUint(cast(ulong) getpid());
    } else {
        auto home = getenv("HOME\0".ptr);
        if (home is null) return null;
        size_t homeLen = 0;
        while (home[homeLen] != 0) homeLen++;
        pathBuf.put(home[0 .. homeLen]);
        pathBuf.put("/.local/share/ground");
    }

    // 「[Opus 5.6] mkdir -p: create each directory level」
    mkdirP(pathBuf.slice());
    return pathBuf.slice();
}

// 「[Opus 5.6] Create directory and parents. Walks the path creating each level.」
void mkdirP(const(char)[] path) {
    __gshared char[512] buf = 0;
    foreach (i, c; path) {
        if (i >= buf.length - 1) break;
        buf[i] = c;
        if (c == '/' && i > 0) {
            buf[i] = '\0';
            mkdir(&buf[0], 493); // 0755
            buf[i] = '/';
        }
    }
    if (path.length < buf.length) {
        buf[path.length] = '\0';
        mkdir(&buf[0], 493); // 0755
    }
}
