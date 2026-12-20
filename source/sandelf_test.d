module sandelf_test;

// "Why isn't it the dynamically linked sand that the Node builds? I can hardly believe we need to pay the CTFE tax every single time"
// "nothing about ground or mycelia or laye or QNTX demands it to be custom compiled for their standard users"
//
// 「[Fable 5.2] The release for Linux is static, and a static engine has no loader to ask: q's Node Agent」
// 「[Fable 5.2] answered every sand with "Dynamic loading not supported. held: the floor" (2026-12-20).」
// 「[Fable 5.2] So the engine reads a sand itself. These are a sand as small as one can be, written here」
// 「[Fable 5.2] byte by byte, so they run on every machine and not only where a sand is an ELF.」

import sand.elf : ElfPlan, planElf, layElf, relocateElf, symbolElf, EM_X86_64, EM_AARCH64;
import zbuf : ZBuf;

private void put16(ubyte[] b, size_t at, ushort v) { b[at] = cast(ubyte) v; b[at + 1] = cast(ubyte)(v >> 8); }
private void put32(ubyte[] b, size_t at, uint v) { foreach (i; 0 .. 4) b[at + i] = cast(ubyte)(v >> (8 * i)); }
private void put64(ubyte[] b, size_t at, ulong v) { foreach (i; 0 .. 8) b[at + i] = cast(ubyte)(v >> (8 * i)); }
private ulong get64(const(ubyte)[] b, size_t at) { ulong v; foreach (i; 0 .. 8) v |= cast(ulong) b[at + i] << (8 * i); return v; }

// 「[Fable 5.2] Where each part of the written sand is. One segment holds all of it, at the address its offset is.」
private enum : size_t {
    PHDRS = 64, DYNSYM = 0x100, DYNSTR = 0x180, HASH = 0x1c0, RELA = 0x200, DYNAMIC = 0x280,
    SLOT_RELATIVE = 0x380, SLOT_WEAK = 0x388, SLOT_OWN = 0x390, HANDS_OVER = 0x3a0, SIZE = 0x400,
}

private struct Written {
    ushort machine = EM_X86_64;
    uint relative = 8;    // R_X86_64_RELATIVE
    uint globDat = 6;     // R_X86_64_GLOB_DAT
    ubyte askedBind = 2;  // STB_WEAK: what the sand asks for and may go without
    bool tls;
}

// 「[Fable 5.2] A sand of one segment: ground_sand at HANDS_OVER, a slot that points into the sand itself, a slot」
// 「[Fable 5.2] for a symbol it asks for and does not hold, and a slot for its own ground_sand.」
private void write(ubyte[] b, Written w) {
    b[] = 0;
    b[0] = 0x7f; b[1] = 'E'; b[2] = 'L'; b[3] = 'F';
    b[4] = 2; b[5] = 1; b[6] = 1;        // 64-bit, little-endian, version 1
    put16(b, 16, 3);                     // ET_DYN
    put16(b, 18, w.machine);
    put64(b, 32, PHDRS);
    put16(b, 54, 56);
    put16(b, 56, w.tls ? 3 : 2);

    void phdr(size_t n, uint type, uint flags, ulong at, ulong size) {
        auto p = PHDRS + n * 56;
        put32(b, p, type); put32(b, p + 4, flags);
        put64(b, p + 8, at); put64(b, p + 16, at); put64(b, p + 24, at);
        put64(b, p + 32, size); put64(b, p + 40, size); put64(b, p + 48, 0x1000);
    }
    phdr(0, 1, 6, 0, SIZE);              // PT_LOAD, read and write
    phdr(1, 2, 6, DYNAMIC, 0x100);       // PT_DYNAMIC
    if (w.tls) phdr(2, 7, 4, SLOT_OWN, 8);

    enum names = "\0ground_sand\0asked\0";
    foreach (i, c; names) b[DYNSTR + i] = c;

    void sym(size_t n, uint name, ubyte info, ushort shndx, ulong value) {
        auto s = DYNSYM + n * 24;
        put32(b, s, name); b[s + 4] = info; put16(b, s + 6, shndx); put64(b, s + 8, value);
    }
    sym(1, 1, 0x12, 1, HANDS_OVER);                           // ground_sand: global, a function, held
    sym(2, 13, cast(ubyte)((w.askedBind << 4) | 0), 0, 0);    // asked: not held

    put32(b, HASH, 1); put32(b, HASH + 4, 3);                 // one bucket, three symbols

    void rela(size_t n, ulong where, ulong sym, uint type, long addend) {
        auto r = RELA + n * 24;
        put64(b, r, where); put64(b, r + 8, (sym << 32) | type); put64(b, r + 16, cast(ulong) addend);
    }
    rela(0, SLOT_RELATIVE, 0, w.relative, HANDS_OVER);
    rela(1, SLOT_WEAK, 2, w.globDat, 0);
    rela(2, SLOT_OWN, 1, w.globDat, 0);
    put64(b, SLOT_WEAK, 0xdead);                              // what a loader that skipped it would leave

    size_t d = DYNAMIC;
    void dyn(long tag, ulong v) { put64(b, d, cast(ulong) tag); put64(b, d + 8, v); d += 16; }
    dyn(4, HASH); dyn(5, DYNSTR); dyn(6, DYNSYM); dyn(10, names.length);
    dyn(7, RELA); dyn(8, 3 * 24); dyn(9, 24);
    dyn(0, 0);
}

private bool held(ref Written w, ref ubyte[SIZE] image, ref ElfPlan p, ref ZBuf why, ulong bias) {
    ubyte[SIZE] file;
    write(file[], w);
    return planElf(file[], w.machine, p, why) && layElf(file[], p, image[], why) && relocateElf(image[], bias, p, why);
}

// 「[Fable 5.2] A sand read by the engine is where it was put: what points into the sand points there, what it asks」
// 「[Fable 5.2] for and may go without is nothing, and ground_sand is found by its name.」
unittest {
    Written w;
    ubyte[SIZE] image;
    ElfPlan p;
    ZBuf why;
    enum ulong bias = 0x7000_0000_0000;
    assert(held(w, image, p, why, bias), why.slice());
    assert(p.span == 0x1000, "one page holds it");
    assert(get64(image[], SLOT_RELATIVE) == bias + HANDS_OVER, "a pointer into the sand is where the sand is");
    assert(get64(image[], SLOT_WEAK) == 0, "what it may go without is nothing");
    assert(get64(image[], SLOT_OWN) == bias + HANDS_OVER, "its own symbol is its own");
    assert(symbolElf(image[], p, "ground_sand") == HANDS_OVER);
    assert(symbolElf(image[], p, "ground_sand_node") == -1, "a name it does not hold");
    assert(symbolElf(image[], p, "asked") == -1, "a name it only asks for is not one it holds");
}

// 「[Fable 5.2] The same sand for the other machine ground is released for.」
unittest {
    Written w;
    w.machine = EM_AARCH64;
    w.relative = 1027;
    w.globDat = 1025;
    ubyte[SIZE] image;
    ElfPlan p;
    ZBuf why;
    assert(held(w, image, p, why, 0x10000), why.slice());
    assert(get64(image[], SLOT_RELATIVE) == 0x10000 + HANDS_OVER);
    assert(get64(image[], SLOT_OWN) == 0x10000 + HANDS_OVER);
}

private bool says(ref ZBuf why, const(char)[] words) {
    auto s = why.slice();
    if (s.length < words.length) return false;
    foreach (i; 0 .. s.length - words.length + 1)
        if (s[i .. i + words.length] == words) return true;
    return false;
}

// 「[Fable 5.2] A sand built for another machine is refused, and says for which.」
unittest {
    ubyte[SIZE] file;
    Written w;
    write(file[], w);
    ElfPlan p;
    ZBuf why;
    assert(!planElf(file[], EM_AARCH64, p, why));
    assert(says(why, "machine 62") && says(why, "183"), why.slice());
}

// 「[Fable 5.2] What is no sand at all says so: a file of another kind, and one cut short.」
unittest {
    ubyte[SIZE] file;
    Written w;
    write(file[], w);
    ElfPlan p;
    ZBuf why;
    assert(!planElf(file[0 .. 40], w.machine, p, why));
    assert(says(why, "cut short"), why.slice());

    why.reset();
    file[1] = 'X';
    assert(!planElf(file[], w.machine, p, why));
    assert(says(why, "not an ELF"), why.slice());
}

// "A sand imports no symbol and links against nothing" (QNTX ADR-050). One that asks for a symbol it
// 「[Fable 5.2] cannot go without is refused by the symbol's name: nothing here could give it.」
unittest {
    Written w;
    w.askedBind = 1;   // STB_GLOBAL
    ubyte[SIZE] image;
    ElfPlan p;
    ZBuf why;
    assert(!held(w, image, p, why, 0x10000));
    assert(says(why, "asked"), why.slice());
    assert(says(why, "links against nothing"), why.slice());
}

// 「[Fable 5.2] A sand with storage of its own for every thread is refused: the engine sets none up.」
unittest {
    Written w;
    w.tls = true;
    ubyte[SIZE] image;
    ElfPlan p;
    ZBuf why;
    assert(!held(w, image, p, why, 0x10000));
    assert(says(why, "thread"), why.slice());
}

// 「[Fable 5.2] A relocation of a kind the engine does not know is refused by its number, never skipped.」
unittest {
    Written w;
    w.globDat = 37;    // R_X86_64_IRELATIVE: asks for code to be run to find the address
    ubyte[SIZE] image;
    ElfPlan p;
    ZBuf why;
    assert(!held(w, image, p, why, 0x10000));
    assert(says(why, "relocation of kind 37"), why.slice());
}

// 「[Fable 5.2] A relocation that names a place outside the sand is refused, and nothing outside is written.」
unittest {
    ubyte[SIZE] file;
    Written w;
    write(file[], w);
    put64(file[], RELA, 0x100000);   // far past the one page
    ubyte[SIZE] image;
    ElfPlan p;
    ZBuf why;
    assert(planElf(file[], w.machine, p, why) && layElf(file[], p, image[], why), why.slice());
    assert(!relocateElf(image[], 0x10000, p, why));
    assert(says(why, "outside"), why.slice());
}

// 「[Fable 5.2] make sand's library, read by the engine itself, hands over what the loader's hands over: the same」
// 「[Fable 5.2] engine layout, as many rituals by the same names, as many controls, and the same node.」
version (linux) unittest {
    import sand.elf : ElfHeld, openElf, symElf;
    import sand.view : Sand, SAND_ABI;
    import qntxblock : ParsedQntx, NODE_ABI;
    import core.sys.posix.dlfcn : dlopen, dlsym, RTLD_NOW, RTLD_LOCAL;

    enum BUILT = "build/libground_sand.so\0";
    alias SandFn = extern (C) const(Sand)* function();
    alias AbiFn = extern (C) ulong function();
    alias NodeFn = extern (C) const(ParsedQntx)* function();

    __gshared ElfHeld h;
    ZBuf why;
    assert(openElf(BUILT.ptr, h, why), why.slice());
    auto handsOver = cast(SandFn) symElf(h, "ground_sand");
    assert(handsOver !is null, "the sand holds ground_sand");
    auto mine = handsOver();

    auto lib = dlopen(BUILT.ptr, RTLD_NOW | RTLD_LOCAL);
    assert(lib !is null, "the loader opens make sand's library");
    auto theirs = (cast(SandFn) dlsym(lib, "ground_sand"))();

    assert(mine !is theirs, "two of it are held, one by each");
    assert(mine.abi == SAND_ABI);
    assert(mine.preToolUse.length == theirs.preToolUse.length);
    assert(mine.parsed.ritualCount == theirs.parsed.ritualCount);
    foreach (i; 0 .. mine.parsed.ritualCount)
        assert(mine.parsed.rituals[i].name == theirs.parsed.rituals[i].name, "a ritual's name, through the pointers the engine set");

    assert((cast(AbiFn) symElf(h, "ground_sand_node_abi"))() == NODE_ABI);
    auto node = (cast(NodeFn) symElf(h, "ground_sand_node"))();
    assert(node.url == (cast(NodeFn) dlsym(lib, "ground_sand_node"))().url);
}
