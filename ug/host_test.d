module host_test;

// "so give it a config per ground per node"
// 「[Opus 5.6] The usage reading goes to the node this machine's ground names, and nowhere where it names none.」

import core.stdc.stdio : printf, fopen, fputs, fclose;
import core.stdc.stdlib : exit;
import core.sys.posix.stdlib : setenv, unsetenv;
import core.sys.posix.sys.stat : mkdir;
import probe : host, noHost, post;

extern (C) char* mkdtemp(char* tmpl);

void check(bool ok, const(char)* what) {
    if (ok) return;
    printf("host_test: %s\n", what);
    exit(1);
}

__gshared char[64] tmpl = "/tmp/ug-host-XXXXXX\0";
__gshared const(char)[] home;

const(char)* at(const(char)[] rest) {
    __gshared char[600] p = 0;
    size_t o;
    foreach (c; home) p[o++] = c;
    foreach (c; rest) p[o++] = c;
    p[o] = 0;
    return p.ptr;
}

void nodes(const(char)* text) {
    auto f = fopen(at("/.local/share/ground/nodes.pbt"), "w");
    check(f !is null, "nodes.pbt was not written");
    fputs(text, f);
    fclose(f);
}

extern (C) int main() {
    auto made = mkdtemp(&tmpl[0]);
    check(made !is null, "no home of the test's own");
    size_t n = 0;
    while (made[n] != 0) n++;
    home = made[0 .. n];
    mkdir(at("/.local"), 448);
    mkdir(at("/.local/share"), 448);
    mkdir(at("/.local/share/ground"), 448);
    setenv("HOME", home.ptr, 1);
    unsetenv("QNTX_HOST");
    unsetenv("GROUND_SAND");

    check(host().length == 0, "a node was named where this machine names none");
    // 「[Opus 5.6] A key is kept, so what stops the post is that no node is named.」
    mkdir(at("/.qntx"), 448);
    auto k = fopen(at("/.qntx/key"), "w");
    check(k !is null, "no key was written");
    fclose(k);
    check(post(home, "/api/attestations", "{}").curlExit == -1, "a reading was sent though no node is named");

    nodes("qntx {\n  host: \"https://node.example\"\n}\n");
    check(host().length == 0, "a refused nodes.pbt named a node");
    check(noHost().length > 0, "why nodes.pbt was refused is not said");

    nodes("qntx {\n  url: \"https://node.example\"\n}\n");
    check(host() == "https://node.example", "the node nodes.pbt names is not the one asked");

    nodes("qntx {\n  url: \"https://node.example/n/A\"\n  gateway: \"https://node.example\"\n}\n");
    check(host() == "https://node.example", "the node signed in to is not the one asked");

    setenv("QNTX_HOST", "http://10.255.255.1", 1);
    check(host() == "http://10.255.255.1", "QNTX_HOST does not replace the node for one process");
    return 0;
}
