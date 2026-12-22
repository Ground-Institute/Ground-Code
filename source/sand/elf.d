module sand.elf;

// "Why isn't it the dynamically linked sand that the Node builds? I can hardly believe we need to pay the CTFE tax every single time"
// "nothing about ground or mycelia or laye or QNTX demands it to be custom compiled for their standard users"
//
// 「[Fable 5.2] A sand read by the engine itself, where the engine has no loader to ask: the release for」
// 「[Fable 5.2] Linux is static (release/linux), and q's Node Agent answered the sand its node built with」
// 「[Fable 5.2] "Dynamic loading not supported. held: the floor" (2026-12-20). A sand is its data and the」
// 「[Fable 5.2] few functions that hand it over: it links against nothing, so reading one is putting its」
// 「[Fable 5.2] segments in memory and pointing what points into it at where it was put. Read on q's:」
// 「[Fable 5.2] 249 relocations relative to itself, 4 for symbols it may go without, no storage per thread.」
// 「[Fable 5.2] What a sand asks beyond that is refused by what it asked, never skipped.」

import zbuf : ZBuf;

enum ushort EM_X86_64 = 62;
enum ushort EM_AARCH64 = 183;

version (X86_64) enum ushort EM_HERE = EM_X86_64;
else version (AArch64) enum ushort EM_HERE = EM_AARCH64;
else enum ushort EM_HERE = 0;

enum MAX_SEGS = 8;

struct ElfSeg {
    ulong vaddr, memsz, offset, filesz;
    uint flags;   // 1 runs, 2 is written, 4 is read
}

// 「[Fable 5.2] What a sand's headers say of it, and after relocateElf where its names are. Every address but lo」
// 「[Fable 5.2] is counted from lo, as a place in the image.」
struct ElfPlan {
    ElfSeg[MAX_SEGS] segs;
    size_t nsegs;
    ushort machine;
    ulong lo;        // the lowest address a segment names, down to its page
    ulong end;       // how far the image runs
    ulong span;      // end, up to a page of 4096
    ulong dynAt, dynSize;
    ulong symtab, strtab, strsz, nsyms;
}

private ushort rd16(const(ubyte)[] b, ulong at) { return cast(ushort)(b[at] | (b[at + 1] << 8)); }
private uint rd32(const(ubyte)[] b, ulong at) {
    uint v;
    foreach (i; 0 .. 4) v |= cast(uint) b[at + i] << (8 * i);
    return v;
}
private ulong rd64(const(ubyte)[] b, ulong at) {
    ulong v;
    foreach (i; 0 .. 8) v |= cast(ulong) b[at + i] << (8 * i);
    return v;
}
private void wr64(ubyte[] b, ulong at, ulong v) { foreach (i; 0 .. 8) b[at + i] = cast(ubyte)(v >> (8 * i)); }

// 「[Fable 5.2] Whether n bytes at `at` are within len, said without the sum running over.」
private bool within(ulong len, ulong at, ulong n) { return at <= len && n <= len - at; }

private bool no(ref ZBuf why, const(char)[] words) { why.put(words); return false; }

/// 「[Fable 5.2] What the headers of file say of a sand for machine. False, and why says it, when file is no sand」
/// 「[Fable 5.2] this engine reads.」
bool planElf(const(ubyte)[] file, ushort machine, ref ElfPlan p, ref ZBuf why) {
    p = ElfPlan.init;
    if (file.length < 64) {
        why.put("cut short: ");
        why.putUint(file.length);
        return no(why, " bytes, and the header of an ELF is 64");
    }
    if (file[0] != 0x7f || file[1] != 'E' || file[2] != 'L' || file[3] != 'F') return no(why, "not an ELF");
    if (file[4] != 2 || file[5] != 1) return no(why, "not a 64-bit little-endian ELF");
    if (rd16(file, 16) != 3) {
        why.put("not a shared library: an ELF of type ");
        why.putUint(rd16(file, 16));
        return false;
    }
    p.machine = rd16(file, 18);
    if (p.machine != machine) {
        why.put("built for machine ");
        why.putUint(p.machine);
        why.put(", and this engine is machine ");
        why.putUint(machine);
        return false;
    }
    auto phoff = rd64(file, 32);
    auto phentsize = rd16(file, 54);
    auto phnum = rd16(file, 56);
    if (phentsize != 56 || !within(file.length, phoff, cast(ulong) phnum * 56))
        return no(why, "cut short: its program headers run past its end");

    bool dyn = false;
    ulong low = ulong.max, high = 0;
    foreach (i; 0 .. phnum) {
        auto h = phoff + i * 56;
        auto type = rd32(file, h);
        if (type == 7) return no(why, "it keeps storage of its own for every thread, and the engine sets none up");
        if (type == 2) {
            p.dynAt = rd64(file, h + 16);
            p.dynSize = rd64(file, h + 40);
            dyn = true;
            continue;
        }
        if (type != 1) continue;
        if (p.nsegs == MAX_SEGS) return no(why, "more segments than the engine holds");
        ElfSeg s;
        s.flags = rd32(file, h + 4);
        s.offset = rd64(file, h + 8);
        s.vaddr = rd64(file, h + 16);
        s.filesz = rd64(file, h + 32);
        s.memsz = rd64(file, h + 40);
        if (s.filesz > s.memsz || !within(file.length, s.offset, s.filesz))
            return no(why, "cut short: a segment runs past its end");
        if (s.memsz > (1UL << 32) || s.vaddr > (1UL << 40)) return no(why, "a segment larger than a sand is");
        p.segs[p.nsegs++] = s;
        if (s.vaddr < low) low = s.vaddr;
        if (s.vaddr + s.memsz > high) high = s.vaddr + s.memsz;
    }
    if (p.nsegs == 0) return no(why, "it holds no segment");
    if (!dyn) return no(why, "it holds no dynamic section");
    p.lo = low & ~4095UL;
    p.end = high - p.lo;
    p.span = (p.end + 4095) & ~4095UL;
    if (p.dynAt < p.lo || !within(p.end, p.dynAt - p.lo, p.dynSize))
        return no(why, "its dynamic section is outside its segments");
    p.dynAt -= p.lo;
    return true;
}

/// 「[Fable 5.2] The segments of file, put in image as the plan places them; what no segment covers is zero.」
bool layElf(const(ubyte)[] file, ref const ElfPlan p, ubyte[] image, ref ZBuf why) {
    if (image.length < p.end) return no(why, "the room made for it is smaller than it is");
    // 「[Fable 5.2] memset and memcpy, not a slice assigned: that asks druntime for its copy, which the engine does not link.」
    import core.stdc.string : memcpy, memset;
    memset(image.ptr, 0, cast(size_t) p.end);
    foreach (ref s; p.segs[0 .. p.nsegs])
        memcpy(image.ptr + cast(size_t)(s.vaddr - p.lo), file.ptr + cast(size_t) s.offset, cast(size_t) s.filesz);
    return true;
}

private struct Kinds { uint relative, globDat, jumpSlot, abs64; }

private Kinds kindsOf(ushort machine) {
    if (machine == EM_AARCH64) return Kinds(1027, 1025, 1026, 257);
    return Kinds(8, 6, 7, 1);
}

// 「[Fable 5.2] How many symbols the table holds, as the GNU hash beside it tells: the highest a bucket starts at,」
// 「[Fable 5.2] and on from there to the end of its chain.」
private bool countByGnuHash(const(ubyte)[] image, ulong end, ulong g, ref ulong n) {
    if (!within(end, g, 16)) return false;
    ulong nbuckets = rd32(image, g), symoffset = rd32(image, g + 4), bloom = rd32(image, g + 8);
    auto buckets = g + 16 + bloom * 8;
    if (!within(end, buckets, nbuckets * 4)) return false;
    auto chain = buckets + nbuckets * 4;
    ulong highest = 0;
    foreach (i; 0 .. nbuckets) {
        auto v = rd32(image, buckets + i * 4);
        if (v > highest) highest = v;
    }
    if (highest < symoffset) { n = symoffset; return true; }
    for (auto i = highest;; i++) {
        auto at = chain + (i - symoffset) * 4;
        if (!within(end, at, 4)) return false;
        if (rd32(image, at) & 1) { n = i + 1; return true; }
    }
}

/// 「[Fable 5.2] What in image points into the sand is pointed at where the sand is: bias is the address its」
/// 「[Fable 5.2] address 0 stands at. After it the plan says where the names are, for symbolElf.」
bool relocateElf(ubyte[] image, ulong bias, ref ElfPlan p, ref ZBuf why) {
    auto end = p.end;
    ulong symtab, strtab, strsz, rela, relasz, jmprel, pltrelsz, relr, relrsz, hash, gnuHash;
    bool hasSym, hasStr, hasHash, hasGnu, hasRela, hasJmp, hasRelr;
    for (ulong d = p.dynAt; within(p.dynAt + p.dynSize, d, 16); d += 16) {
        auto tag = rd64(image, d), v = rd64(image, d + 8);
        if (tag == 0) break;
        switch (tag) {
            case 2: pltrelsz = v; break;
            case 4: hash = v; hasHash = true; break;
            case 5: strtab = v; hasStr = true; break;
            case 6: symtab = v; hasSym = true; break;
            case 7: rela = v; hasRela = true; break;
            case 8: relasz = v; break;
            case 9: if (v != 24) return no(why, "its relocations are of a size the engine does not read"); break;
            case 10: strsz = v; break;
            case 17: return no(why, "its relocations carry no addend, and the engine reads those that do");
            case 20: if (v != 7) return no(why, "its relocations carry no addend, and the engine reads those that do"); break;
            case 23: jmprel = v; hasJmp = true; break;
            case 35: relrsz = v; break;
            case 36: relr = v; hasRelr = true; break;
            case 0x6ffffef5: gnuHash = v; hasGnu = true; break;
            default: break;
        }
    }
    // 「[Fable 5.2] Every address the dynamic section gives is one in the sand: counted from lo, and within it.」
    bool placed(ref ulong at, ulong n) {
        if (at < p.lo) return false;
        at -= p.lo;
        return within(end, at, n);
    }
    if (!hasSym || !hasStr) return no(why, "it holds no table of its symbols");
    if (!placed(strtab, strsz)) return no(why, "its names are outside its segments");
    ulong nsyms;
    if (hasHash) {
        if (!placed(hash, 8)) return no(why, "its symbol count is outside its segments");
        nsyms = rd32(image, hash + 4);
    } else if (hasGnu) {
        if (!placed(gnuHash, 16) || !countByGnuHash(image, end, gnuHash, nsyms))
            return no(why, "its symbol count is outside its segments");
    } else return no(why, "it does not say how many symbols it holds");
    if (!placed(symtab, nsyms * 24)) return no(why, "its symbols are outside its segments");
    p.symtab = symtab;
    p.strtab = strtab;
    p.strsz = strsz;
    p.nsyms = nsyms;

    auto kinds = kindsOf(p.machine);
    bool apply(ulong table, ulong size) {
        if (!placed(table, size)) return no(why, "its relocations are outside its segments");
        for (ulong r = table; r + 24 <= table + size; r += 24) {
            auto where = rd64(image, r), info = rd64(image, r + 8), addend = rd64(image, r + 16);
            auto kind = cast(uint) info;
            auto sym = info >> 32;
            if (kind == 0) continue;
            if (where < p.lo || !within(end, where - p.lo, 8)) {
                why.put("a relocation names the address ");
                why.putUint(where);
                return no(why, ", outside the sand");
            }
            where -= p.lo;
            if (kind == kinds.relative) { wr64(image, where, bias + addend); continue; }
            if (kind != kinds.globDat && kind != kinds.jumpSlot && kind != kinds.abs64) {
                why.put("a relocation of kind ");
                why.putUint(kind);
                return no(why, ", which the engine does not apply");
            }
            if (sym >= nsyms) return no(why, "a relocation names a symbol past the last it holds");
            auto s = symtab + sym * 24;
            ulong value;
            if (rd16(image, s + 6) != 0) value = bias + rd64(image, s + 8);
            else if ((image[cast(size_t)(s + 4)] >> 4) != 2) {
                // 「[Fable 5.2] Not held and not one it may go without: nothing here could give it.」
                why.put("it asks for ");
                auto name = cast(ulong) rd32(image, s);
                while (name < strsz && image[cast(size_t)(strtab + name)] != 0)
                    why.putChar(cast(char) image[cast(size_t)(strtab + name++)]);
                return no(why, ", and a sand links against nothing");
            }
            wr64(image, where, kind == kinds.abs64 ? value + addend : value);
        }
        return true;
    }
    if (hasRela && !apply(rela, relasz)) return false;
    if (hasJmp && !apply(jmprel, pltrelsz)) return false;

    // 「[Fable 5.2] Relative relocations packed: an address, then maps of which of the 63 words after it are too.」
    if (hasRelr) {
        if (!placed(relr, relrsz)) return no(why, "its packed relocations are outside its segments");
        ulong where = 0;
        bool add(ulong at) {
            if (at < p.lo || !within(end, at - p.lo, 8)) return no(why, "a packed relocation names an address outside the sand");
            wr64(image, at - p.lo, rd64(image, at - p.lo) + bias);
            return true;
        }
        for (ulong r = relr; r + 8 <= relr + relrsz; r += 8) {
            auto e = rd64(image, r);
            if ((e & 1) == 0) {
                if (!add(e)) return false;
                where = e + 8;
                continue;
            }
            for (ulong i = 0; (e >>= 1) != 0; i++)
                if ((e & 1) && !add(where + i * 8)) return false;
            where += 63 * 8;
        }
    }
    return true;
}

/// 「[Fable 5.2] Where in image the symbol the sand holds by name is, or -1 when it holds none by it.」
long symbolElf(const(ubyte)[] image, ref const ElfPlan p, const(char)[] name) {
    foreach (i; 1 .. p.nsyms) {
        auto s = p.symtab + i * 24;
        if (rd16(image, s + 6) == 0) continue;
        ulong at = rd32(image, s);
        if (!within(p.strsz, at, name.length + 1)) continue;
        auto held = image[cast(size_t)(p.strtab + at) .. cast(size_t)(p.strtab + at + name.length + 1)];
        if (held[name.length] != 0) continue;
        bool same = true;
        foreach (j, c; name) if (held[j] != c) { same = false; break; }
        if (!same) continue;
        auto value = rd64(image, s + 8);
        if (value < p.lo || value - p.lo >= p.end) continue;
        return cast(long)(value - p.lo);
    }
    return -1;
}

version (linux) {
    /// 「[Fable 5.2] A sand the engine read: where it was put, and where its names are.」
    struct ElfHeld {
        ubyte* image;
        size_t span;
        ElfPlan plan;
    }

    private void sayErrno(ref ZBuf why, const(char)[] what) {
        import core.stdc.errno : errno;
        import core.stdc.string : strerror;
        auto s = strerror(errno);
        why.put(what);
        size_t n = 0;
        while (s[n] != 0) n++;
        why.put(s[0 .. n]);
    }

    /// 「[Fable 5.2] The sand at path, read into memory of its own and left as its segments ask: what runs may」
    /// 「[Fable 5.2] run, what is only read is only read. It stays for the life of the process.」
    bool openElf(const(char)* path, ref ElfHeld h, ref ZBuf why) {
        import core.sys.posix.fcntl : open, O_RDONLY;
        import core.sys.posix.unistd : close, sysconf, _SC_PAGESIZE;
        import core.sys.posix.sys.stat : fstat, stat_t;
        import core.sys.posix.sys.mman : mmap, munmap, mprotect, MAP_FAILED, MAP_PRIVATE, MAP_ANON,
                                         PROT_NONE, PROT_READ, PROT_WRITE, PROT_EXEC;

        auto fd = open(path, O_RDONLY);
        if (fd < 0) { sayErrno(why, "it was not opened: "); return false; }
        stat_t st;
        if (fstat(fd, &st) != 0) { sayErrno(why, "its size was not read: "); close(fd); return false; }
        auto size = cast(size_t) st.st_size;
        if (size == 0) { close(fd); return no(why, "cut short: it is empty"); }
        auto file = cast(ubyte*) mmap(null, size, PROT_READ, MAP_PRIVATE, fd, 0);
        close(fd);
        if (file is cast(ubyte*) MAP_FAILED) { sayErrno(why, "it was not read: "); return false; }
        scope (exit) munmap(file, size);

        if (!planElf(file[0 .. size], EM_HERE, h.plan, why)) return false;
        auto page = cast(size_t) sysconf(_SC_PAGESIZE);
        h.span = (cast(size_t) h.plan.end + page - 1) & ~(page - 1);
        h.image = cast(ubyte*) mmap(null, h.span, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANON, -1, 0);
        if (h.image is cast(ubyte*) MAP_FAILED) { h.image = null; sayErrno(why, "no memory was given for it: "); return false; }
        bool laid = layElf(file[0 .. size], h.plan, h.image[0 .. h.span], why)
            && relocateElf(h.image[0 .. h.span], cast(ulong) h.image - h.plan.lo, h.plan, why);
        if (!laid) { munmap(h.image, h.span); h.image = null; return false; }

        // 「[Fable 5.2] Each page as the segments on it ask, a run of pages that ask the same at a time.」
        int asked(size_t at) {
            int prot = PROT_NONE;
            foreach (ref s; h.plan.segs[0 .. h.plan.nsegs]) {
                auto from = cast(size_t)(s.vaddr - h.plan.lo), to = from + cast(size_t) s.memsz;
                if (to <= at || from >= at + page) continue;
                if (s.flags & 4) prot |= PROT_READ;
                if (s.flags & 2) prot |= PROT_WRITE;
                if (s.flags & 1) prot |= PROT_EXEC;
            }
            return prot;
        }
        size_t run = 0;
        while (run < h.span) {
            auto prot = asked(run);
            auto next = run + page;
            while (next < h.span && asked(next) == prot) next += page;
            if (mprotect(h.image + run, next - run, prot) != 0) {
                sayErrno(why, "its memory was not left as its segments ask: ");
                munmap(h.image, h.span);
                h.image = null;
                return false;
            }
            run = next;
        }
        return true;
    }

    /// 「[Fable 5.2] The address of the symbol the sand holds by name, or null.」
    void* symElf(ref ElfHeld h, const(char)[] name) {
        auto at = symbolElf(h.image[0 .. h.span], h.plan, name);
        return at < 0 ? null : h.image + at;
    }
}
