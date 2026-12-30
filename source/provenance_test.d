module provenance_test;

import control_handlers : quoteClaims, quoteStandsAlone, quoteInCapitals;

private bool nothingStands(const(char)[] span) { return false; }

private enum NOTEBOOK = "# K\n\n\"a claim in prose\"\n\n```python\nkinds = ((\"is not alive\", \"restart\"),)\nodd = '\"'\n```\n\n\"a claim after it\"\n";

unittest {
    // "seems like a bug"
    // 「[Opus 5.6] book: provenance-code-in-a-document」
    // 「[Opus 5.6] Code in a document is code: its strings claim nothing, and an odd mark in」
    // 「[Opus 5.6] it does not turn the prose after it inside out.」
    auto c = quoteClaims(NOTEBOOK, "K notebook.md", &nothingStands);
    assert(c.count == 2, "the two in prose");
    assert(c.span(NOTEBOOK, 0) == "a claim in prose");
    assert(c.span(NOTEBOOK, 1) == "a claim after it");
}

unittest {
    enum write = `{"tool_name":"Write","tool_input":{"file_path":"/nonexistent/K.md","content":"# K\n\n` ~ "```python" ~ `\nkinds = ((\"is not alive\", \"restart\"),)\nx = \"GPU RESET BEGIN\"\n` ~ "```" ~ `\n"}}`;
    assert(!quoteStandsAlone("", write).fired);
    assert(!quoteInCapitals("", write).fired);

    // 「[Opus 5.6] Prose beside the fence is held to what it was.」
    enum welded = `{"tool_name":"Write","tool_input":{"file_path":"/nonexistent/K.md","content":"` ~ "```\\na\\n```" ~ `\nthey said \"it is not alive\" today\n"}}`;
    assert(quoteStandsAlone("", welded).fired);
    enum shouted = `{"tool_name":"Write","tool_input":{"file_path":"/nonexistent/K.md","content":"` ~ "```\\na\\n```" ~ `\n\"AND YES I WANT\"\n"}}`;
    assert(quoteInCapitals("", shouted).fired);
}

unittest {
    // 「[Opus 5.6] An edit brings only the lines it changes; the fence around them is in the file.」
    import core.stdc.stdio : fopen, fputs, fclose, remove;
    enum path = "/tmp/ground-fence-test.md";
    auto f = fopen(path, "wb");
    assert(f !is null);
    fputs("intro line\n\n```python\nkinds = 1\n```\n\nlast line\n", f);
    fclose(f);
    scope (exit) remove(path);

    enum inside = `{"tool_name":"Edit","tool_input":{"file_path":"` ~ path ~ `","old_string":"kinds = 1","new_string":"kinds = f(\"is not alive\")"}}`;
    assert(!quoteStandsAlone("", inside).fired);
    enum outside = `{"tool_name":"Edit","tool_input":{"file_path":"` ~ path ~ `","old_string":"last line","new_string":"last \"is not alive\" line"}}`;
    assert(quoteStandsAlone("", outside).fired);
}
