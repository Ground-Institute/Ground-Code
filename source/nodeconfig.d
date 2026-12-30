module nodeconfig;

// "so give it a config per ground per node"

// The nodes this ground speaks to when its controls name none: qntx blocks in nodes.pbt beside its
// store, read when it runs. What is not a node is said with its line, never read past.

import zbuf : ZBuf;

enum MAX_NODES = 8;

// The qntx block's fields, as qntxblock.d names them.
struct Node {
    const(char)[] url;
    const(char)[] model;   // what ground code prompts through the gateway
    const(char)[] gateway; // the node a prompt goes through; url when empty
}

struct NodeConfig {
    Node[MAX_NODES] nodes;
    size_t count;
    // "nothing about ground or mycelia or laye or QNTX demands it to be custom compiled for their standard users"
    // "me being myself as my own operator with my own agents."
    // 「[Opus 5.6] The laye of whoever runs this ground: a laye block, for a ground whose controls name none.」
    const(char)[] laye;
    ZBuf said;
    const(char)[] why() return { return said.slice(); }
}

// ~/.local/share/ground/nodes.pbt: what the ground installed here keeps, beside its store (db.d).
const(char)[] nodesPath() {
    import storedir : storeDir;
    __gshared ZBuf p;
    p.reset();
    p.put(storeDir());
    p.put("/nodes.pbt");
    return p.slice();
}

// The nodes text names, into c. The text is held by the caller for as long as c is read.
void readNodes(ref NodeConfig c, const(char)[] text) {
    c.count = 0;
    c.laye = null;
    c.said.reset();
    // 「[Opus 5.6] A file that is refused names nothing: not a node, and not a laye either.」
    scope (exit) if (c.said.len > 0) c.laye = null;
    size_t line = 0;
    size_t opened = 0;
    bool inBlock = false;
    bool ofLaye = false;
    Node n;
    size_t at = 0;
    while (at < text.length) {
        auto end = at;
        while (end < text.length && text[end] != '\n') end++;
        line++;
        auto l = strip(text[at .. end]);
        at = end + 1;
        if (l.length == 0 || l[0] == '#') continue;
        if (!inBlock) {
            ofLaye = l == "laye {";
            if (!ofLaye && l != "qntx {") return refuse(c, line, "only qntx blocks name nodes here, and a laye block the laye");
            if (ofLaye && c.laye.length > 0) return refuse(c, line, "names a second laye, and a ground has one");
            inBlock = true;
            opened = line;
            n = Node.init;
            continue;
        }
        if (l == "}") {
            if (n.url.length == 0) return refuseOpened(c, line, opened, ofLaye, "names no url");
            if (ofLaye) {
                c.laye = n.url;
                inBlock = false;
                continue;
            }
            if (c.count == MAX_NODES) return refuse(c, line, "names more nodes than a ground speaks to");
            c.nodes[c.count++] = n;
            inBlock = false;
            continue;
        }
        size_t colon = 0;
        while (colon < l.length && l[colon] != ':') colon++;
        auto key = strip(l[0 .. colon]);
        auto val = colon < l.length ? strip(l[colon + 1 .. $]) : l[0 .. 0];
        if (val.length < 2 || val[0] != '"' || val[$ - 1] != '"') {
            c.count = 0;
            c.said.put("nodes.pbt line ");
            c.said.putUint(line);
            c.said.put(": ");
            c.said.put(key);
            c.said.put(" is not a quoted value");
            return;
        }
        val = val[1 .. $ - 1];
        if (key == "url") n.url = val;
        else if (!ofLaye && key == "model") n.model = val;
        else if (!ofLaye && key == "gateway") n.gateway = val;
        else {
            c.count = 0;
            c.said.put("nodes.pbt line ");
            c.said.putUint(line);
            c.said.put(ofLaye ? ": a laye block holds url:, and " : ": a qntx block holds url:, model: and gateway:, and ");
            c.said.put(key);
            c.said.put(ofLaye ? " is not it" : " is none of them");
            return;
        }
    }
    if (inBlock) refuseOpened(c, line + 1, opened, ofLaye, "is not closed");
}

// The nodes in nodesPath(), into c; no file is no node and nothing to say.
void loadNodes(ref NodeConfig c) {
    import core.stdc.stdio : fopen, fread, fclose;
    import core.stdc.errno : errno, ENOENT;
    import core.stdc.string : strerror;
    __gshared char[16384] text = 0;
    c.count = 0;
    c.said.reset();
    auto path = nodesPath();
    __gshared ZBuf z;
    z.reset();
    z.put(path);
    auto f = fopen(z.ptr(), "rb");
    if (f is null) {
        if (errno == ENOENT) return;
        auto e = strerror(errno);
        size_t n = 0;
        while (e[n] != 0) n++;
        c.said.put(path);
        c.said.put(" would not open: ");
        c.said.put(e[0 .. n]);
        return;
    }
    auto n = fread(text.ptr, 1, text.length, f);
    fclose(f);
    if (n == text.length) {
        c.said.put(path);
        c.said.put(" is larger than ground reads");
        return;
    }
    readNodes(c, text[0 .. n]);
}

// "there is q, you auth to it, there is k ground writes into its ground namespace"
// "and q gies the sand"
struct NodeHere {
    const(char)[] url;       // where ground writes its namespace: the stream. Empty is no node.
    const(char)[] sandUrl;   // the node signed in to, the block's gateway: it gives the sand
    // "so comms stay online, even when working on a QNTX heavily"
    // 「[Opus 5.5] Where a session is named and says things to a name, and hears they」
    // 「[Opus 5.5] were received: laye's own address when the controls name one (laye { url }),」
    // 「[Opus 5.6] else the one nodes.pbt names, else the node signed in to. Empty is nowhere.」
    const(char)[] saidAt;
    ZBuf said;
    const(char)[] why() return { return said.slice(); }
}

// A block's gateway is the node you sign in to, as ground code prompts it (code/acp.d). A block
// naming one node gets the sand from it. Both are spoken to signed with ~/.qntx/key.
private void roles(ref NodeHere h, const(char)[] url, const(char)[] gateway) {
    h.url = url;
    h.sandUrl = gateway.length > 0 ? gateway : url;
}

// The nodes sky streams to and lands its sand from: the held sand's qntx block, else nodes.pbt's.
// nodes.pbt naming several is said: which one a machine pulls from is not decided.
// A template, so what imports nodeconfig for the file alone (ground code) compiles none of controls.
NodeHere nodeHere()() {
    import controls : layeNetwork;
    auto h = nodeOf();
    if (layeNetwork.url.length > 0) h.saidAt = layeNetwork.url;
    else if (h.saidAt.length == 0) h.saidAt = h.sandUrl;
    return h;
}

private NodeHere nodeOf()() {
    import controls : qntxNode;
    NodeHere h;
    if (qntxNode.url.length > 0) {
        roles(h, qntxNode.url, qntxNode.gateway);
        return h;
    }
    __gshared NodeConfig c;
    loadNodes(c);
    if (c.why().length > 0) {
        h.said.put(c.why());
        return h;
    }
    h.saidAt = c.laye;
    if (c.count == 1) {
        roles(h, c.nodes[0].url, c.nodes[0].gateway);
    } else if (c.count > 1) {
        h.said.put(nodesPath());
        h.said.put(" names ");
        h.said.putUint(c.count);
        h.said.put(" nodes, and which one this ground pulls its sand from is not decided");
    }
    return h;
}

private void refuse(ref NodeConfig c, size_t line, const(char)[] what) {
    c.count = 0;
    c.said.put("nodes.pbt line ");
    c.said.putUint(line);
    c.said.put(": ");
    c.said.put(what);
}

private void refuseOpened(ref NodeConfig c, size_t line, size_t opened, bool ofLaye, const(char)[] what) {
    c.count = 0;
    c.said.put("nodes.pbt line ");
    c.said.putUint(line);
    c.said.put(ofLaye ? ": the laye block opened on line " : ": the qntx block opened on line ");
    c.said.putUint(opened);
    c.said.put(" ");
    c.said.put(what);
}

private const(char)[] strip(const(char)[] s) {
    size_t b = 0, e = s.length;
    while (b < e && (s[b] == ' ' || s[b] == '\t' || s[b] == '\r')) b++;
    while (e > b && (s[e - 1] == ' ' || s[e - 1] == '\t' || s[e - 1] == '\r')) e--;
    return s[b .. e];
}
