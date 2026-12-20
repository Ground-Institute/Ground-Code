module sand.lib;

// 「[Fable 5.2] A sand opened, and what it hands over by name. An engine with a loader asks the」
// 「[Fable 5.2] loader; the static one of the release for Linux (-d-version=StaticEngine,」
// 「[Fable 5.2] release/linux) has none and reads the sand itself (sand/elf.d). Opened, a sand stays」
// 「[Fable 5.2] for the life of the process: the engine reads its data until exit.」

import zbuf : ZBuf;

version (StaticEngine) {
    version (linux) {} else static assert(0, "StaticEngine reads a sand as an ELF, which is Linux's");
    import sand.elf : ElfHeld, openElf, symElf;
}

struct SandLib {
    version (StaticEngine) ElfHeld held;
    else void* dl;
}

private size_t lengthOf(const(char)* s) {
    size_t n = 0;
    while (s[n] != 0) n++;
    return n;
}

/// 「[Fable 5.2] The sand at path, opened. False when it did not open, and why says what the one asked said.」
bool openLib(const(char)* path, ref SandLib lib, ref ZBuf why) {
    version (StaticEngine) return openElf(path, lib.held, why);
    else {
        import core.sys.posix.dlfcn : dlopen, dlerror, RTLD_NOW, RTLD_LOCAL;
        lib.dl = dlopen(path, RTLD_NOW | RTLD_LOCAL);
        if (lib.dl !is null) return true;
        auto e = dlerror();
        if (e !is null) why.put(e[0 .. lengthOf(e)]);
        return false;
    }
}

/// 「[Fable 5.2] What the sand holds by name, or null, and then why says what the one asked said.」
void* symLib(ref SandLib lib, const(char)* name, ref ZBuf why) {
    version (StaticEngine) {
        auto at = symElf(lib.held, name[0 .. lengthOf(name)]);
        if (at is null) { why.put("it holds no "); why.put(name[0 .. lengthOf(name)]); }
        return at;
    } else {
        import core.sys.posix.dlfcn : dlsym, dlerror;
        auto at = dlsym(lib.dl, name);
        if (at is null) {
            auto e = dlerror();
            if (e !is null) why.put(e[0 .. lengthOf(e)]);
        }
        return at;
    }
}
