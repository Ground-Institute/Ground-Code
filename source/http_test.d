module http_test;

import http : certificates, CERTIFICATES;

// "nothing about ground or mycelia or laye or QNTX demands it to be custom compiled for their standard users"
unittest {
    import core.stdc.string : strcmp;
    static bool same(const(char)* a, const(char)* b) { return a !is null && strcmp(a, b) == 0; }

    // 「[Opus 5.6] t's: Alpine's file is not there, and the machine's own is.」
    assert(same(certificates(null, CERTIFICATES[], (const(char)* p) => strcmp(p, "/etc/ssl/certs/ca-certificates.crt") == 0),
        "/etc/ssl/certs/ca-certificates.crt"));
    // 「[Opus 5.6] Alpine's, as before.」
    assert(same(certificates(null, CERTIFICATES[], (const(char)* p) => true), "/etc/ssl/cert.pem"));
    // 「[Opus 5.6] The one SSL_CERT_FILE names is taken, there or not: one that is not is said by libcurl.」
    assert(same(certificates("/mine.pem", CERTIFICATES[], (const(char)* p) => true), "/mine.pem"));
    assert(same(certificates("", CERTIFICATES[], (const(char)* p) => true), "/etc/ssl/cert.pem"), "named empty is not named");
    assert(certificates(null, CERTIFICATES[], (const(char)* p) => false) is null, "none there leaves libcurl its own");
}
