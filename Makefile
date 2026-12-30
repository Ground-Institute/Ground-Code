.PHONY: build sand sand-for sands keep-sand test test-tools test-ug test-mcp install install-ug prune-dub-cache wind ug book annot press binder ground_hook ground_code ground_sky ground_drive ground_parity

PREFIX ?= $(HOME)/.local

# Every recipe runs with the compiler, dub and sqlite flake.lock pins, the ones
# CI and the releases build with. Homebrew's were x86_64 on an arm64 machine:
# the build ran under Rosetta, 35s against 14s native, and so did every hook.
# Outside the pinned shell make enters it and runs the same goals there.
# --profile roots that toolchain, since the installed ground loads its sqlite
# from the store and a garbage collection would otherwise take it away.
PINNED := $(findstring /nix/store/,$(shell command -v ldc2))
DEVSHELL := $(PREFIX)/lib/ground/devshell

ifeq ($(PINNED),)
GOALS := $(or $(MAKECMDGOALS),build)
.PHONY: $(GOALS)
$(firstword $(GOALS)):
	mkdir -p $(dir $(DEVSHELL))
	nix develop .#default --profile $(DEVSHELL) --command make $(GOALS)
ifneq ($(words $(GOALS)),1)
$(wordlist 2,$(words $(GOALS)),$(GOALS)):
	@:
endif
else

# 「[Opus 5.6] -i compiles what wind.d imports. A list of its files was kept here and in release/linux.」
wind:
	ldc2 -of=tools/wind -I=tools -I=source -I=libpbt -i tools/wind.d -L-lgit2

# "ground_hook as the hooks binary"
# Each binary of its own is bin/<name>.d and what it imports: -i compiles the
# modules the entry point reaches, so no list of them is kept by hand.
# -d-version=Floor: an engine is built from ground's tracked controls alone (source/sand/text.d).
BIN_FLAGS = -betterC --lowmem -O -release -d-version=Floor -J=. -I=source -I=libpbt -i
# 「[Opus 5.5] -betterC and -O are for the hooks, started once an event. ground code runs a whole client」
# 「[Opus 5.5] session and waits on the network, not the CPU: unoptimised, it compiles in 16 s, not 45 s.」
ground_code: BIN_FLAGS = --lowmem -release -d-version=Floor -J=. -I=source -I=libpbt -i
# The C++ shim is an archive, so a binary takes it only where it calls it.
BIN_LIBS = -L-Lbuild -L-lgroundc -L-lphonenumber \
	-L-lsqlite3 -L-lcurl -L-lgit2 -L-lmcp -L-lacp -L-ljson-c -L-lsodium -L-lm -L-lpthread -L-ldl \
	$(if $(filter Darwin,$(shell uname -s)),-L-lc++,-L-lstdc++)

# What make install puts beside ground; ground_parity is for whoever develops ground.
BINS = ground_hook ground_code ground_sky ground_drive

build/libgroundc.a: phone/phone.cc
	mkdir -p build
	c++ -std=c++20 -O2 -c phone/phone.cc -o build/phone.o
	ar rcs $@ build/phone.o

# 「[Opus 5.5] wind rewrites .version and .ctfe/ in place while an ldc2 reads them through -J, so it runs」
# 「[Opus 5.5] once for a make, before any binary compiles, and make -j compiles the binaries side by side.」
.PHONY: stamp
stamp: wind
	date -u +%Y-%m-%dT%H:%M:%SZ > .builddate
	tools/wind

$(BINS) ground_parity: stamp build/libgroundc.a
	ldc2 $(BIN_FLAGS) -of=$@ bin/$@.d $(BIN_LIBS)

# ground_parity is for whoever develops ground: it reads the pinned agents'
# schemas and libmcp's C at compile time, a cost the hook binary does not carry.
install-parity: ground_parity
	mkdir -p $(PREFIX)/bin
	cp ground_parity $(PREFIX)/bin/ground_parity.new
	mv -f $(PREFIX)/bin/ground_parity.new $(PREFIX)/bin/ground_parity

# "only the compiled controls being their own thing shipped to the user"
# The sand alone, for an engine to load (ADR-050): its data, and ground_sand to
# hand it over. The engine's modules are read for their types and never linked.
SAND_LIB = build/libground_sand.$(if $(filter Darwin,$(shell uname -s)),dylib,so)
# "isnt hardcoded stuff just like the bane of the existence of the whole comet infrastructure"
# 「[Fable 5.2] What compiles a sand is said once, here, for this platform and for any other. A node」
# 「[Fable 5.2] kept its own copy of it for the comets it builds (QNTX server/comet), and from ground」
# 「[Fable 5.2] 90b98fb, which moved pbt to libpbt, to 2026-12-23 that copy compiled no sand.」
SAND_FLAGS = -betterC --lowmem -O -release -fvisibility=hidden --function-sections --data-sections \
	-J=. -I=source -I=libpbt -i=sand.builtin -i=sand.view
sand: wind
	tools/wind
	mkdir -p build
	ldc2 $(SAND_FLAGS) -shared \
		$(if $(filter Darwin,$(shell uname -s)),-L-dead_strip,-relocation-model=pic -L--gc-sections -L-zdefs) \
		-of=$(SAND_LIB) bin/sand.d
	ldc2 -betterC --lowmem -J=. -I=source -I=libpbt -i=sand.view -of=build/sandabi tools/sandabi.d
	build/sandabi > build/libground_sand.abi

# "like, the issue will not go away"
# 「[Fable 5.2] The sand for a platform that is not this one: make sand-for SAND_FOR=aarch64-darwin.」
# 「[Fable 5.2] A sand imports no symbol, so it is compiled for the platform's triple and linked」
# 「[Fable 5.2] with nothing, by lld, into build/ under the name that platform loads. CI builds it」
# 「[Fable 5.2] for each platform a node builds comets for, so a change that breaks it is refused here.」
SAND_PLATFORMS = aarch64-darwin x86_64-darwin aarch64-linux x86_64-linux
ifneq ($(filter %-darwin,$(SAND_FOR)),)
SAND_FOR_ARCH = $(if $(filter aarch64-%,$(SAND_FOR)),arm64,x86_64)
SAND_FOR_TRIPLE = $(SAND_FOR_ARCH)-apple-macos14.0
SAND_FOR_LIB = build/libground_sand.dylib
SAND_FOR_LINK = ld64.lld -dylib -arch $(SAND_FOR_ARCH) -platform_version macos 14.0 14.0 -dead_strip -o $(SAND_FOR_LIB) build/sand.o
else
SAND_FOR_TRIPLE = $(SAND_FOR)-gnu
SAND_FOR_PIC = -relocation-model=pic
SAND_FOR_LIB = build/libground_sand.so
SAND_FOR_LINK = ld.lld -shared --gc-sections -z defs -o $(SAND_FOR_LIB) build/sand.o
endif
sand-for: wind
	@test -n "$(filter $(SAND_PLATFORMS),$(SAND_FOR))" || { echo "make sand-for: SAND_FOR names the platform, one of: $(SAND_PLATFORMS); it is '$(SAND_FOR)'" >&2; exit 2; }
	tools/wind
	mkdir -p build
	ldc2 $(SAND_FLAGS) -mtriple=$(SAND_FOR_TRIPLE) $(SAND_FOR_PIC) -c --singleobj -of=build/sand.o bin/sand.d
	$(SAND_FOR_LINK)

# 「[Fable 5.2] Every one of them, as CI builds them.」
sands:
	@for p in $(SAND_PLATFORMS); do $(MAKE) sand-for SAND_FOR=$$p || exit 1; done

# build uses the "production" configuration, which excludes source/*_test.d.
# Those files are static assert, not unittest, so they evaluate at CTFE in every
# build including release. Measured 2026-07-28 with ldc2 -ftime-trace: semantic
# analysis was 221s of a 311s release build, and __equals over by-value
# ParseResult copies inside the test modules was 107s of that on its own.
# Excluding them took the release build from 311s to 12s.
#
# The assertions still run. They run under make test, which uses the default
# "application" configuration with every source file included. Defining the
# exclusion as a separate config rather than as the default is deliberate:
# dub test derives its build from the default configuration, so excluding the
# tests there would have silently stopped testing them.
#
# To measure a build: /usr/bin/time -l make build (-v on Linux).
#
# Measured 2026-07-28, production config, same machine:
#   plain      11.66s   532 MiB peak
#   --lowmem   13.67s   335 MiB peak
#
# --lowmem is on, in dub.json. It puts the LDC frontend under a GC so CTFE
# arenas get collected rather than growing monotonically. 2s against a 60s
# bar is cheap; 37% off peak is not, on an 8GB machine, on the axis that
# took the machine down on 2026-07-27. CTFE memory also scales with the
# control set, and that set grows every time a repo comes under ground:
# 891 files from 8 projects as of this measurement.
#
# Revisit if build time ever approaches the bar. Memory is the cheaper
# thing to spend right now; time is not.
build: wind
	dub build --build=release --config=production

# ug is its own binary: no sqlite, no controls, no druntime. It is built by
# ldc2 directly because dub builds one target and that target is ground.
UG_SOURCES = ug/main.d ug/input.d ug/head.d ug/report.d \
             ug/clock.d ug/row.d ug/json.d ug/git.d ug/status.d \
             ug/sql.d ug/perf.d ug/qntx.d ug/probe.d ug/path.d ug/statusline.d \
             ug/tmux.d ug/kept.d ug/named.d ug/usage.d ug/fable.d source/sessionmodel.d source/spend.d source/libgit2.d source/costgate.d \
             source/http.d source/zbuf.d source/token.d source/signed.d source/dq/sign.d source/sacred_error.d \
             source/code/node.d source/nodeconfig.d source/storedir.d source/sandpath.d source/qntxblock.d \
             source/sand/lib.d source/lexer.d libpbt/pbt/read.d

# ground owns the schema and every row ug reads. ug writes one thing: the usage
# reading from its input, which no hook is handed, every four hours and once
# per new session. libgit2 reads the tree's status in its own process.
UG_LIBS = -L-lsqlite3 -L-lgit2 -L-lcurl -L-lsodium
ug: $(UG_SOURCES)
	ldc2 -betterC -of=ug/ug -I=ug -I=source -I=libpbt $(UG_SOURCES) $(UG_LIBS)

# "so, why would the part that asks the node, not be able to be its own tiny binary"
# mycelia asks the node, from its own repository (Ground-Institute/mycelia);
# ground_tmux draws what it kept (ug/kept.d). ground_tmux is ug/bin/ground_tmux.d
# and the modules ug is built from, without ug's own main.
UG_MODULES = $(filter-out ug/main.d,$(UG_SOURCES))
ug/ground_tmux: $(UG_MODULES) ug/bin/ground_tmux.d
	ldc2 -betterC -of=$@ -I=ug -I=source -I=libpbt ug/bin/ground_tmux.d $(UG_MODULES) $(UG_LIBS)

# "make test should be the fast version"
# "and ci does slower shit"
# What a change against origin/main can reach runs here, compiled once; CI runs every suite.
test: wind build/libgroundc.a sand
	@git diff --quiet origin/main -- ug || $(MAKE) test-ug
	@tests=`sh tools/touched.sh origin/main`; \
	if [ -z "$$tests" ]; then echo "test: no module or control changed against origin/main"; exit 0; fi; \
	echo "test: $$tests"; \
	date -u +%Y-%m-%dT%H:%M:%SZ > .builddate; tools/wind; \
	mkdir -p build; \
	ldc2 --lowmem -d-version=Floor -J=. -I=source -I=libpbt -i -unittest -main -of=build/touched-test $$tests $(BIN_LIBS) && build/touched-test

# ground's side of libmcp: the D binding's layout against the C, ground mcp
# against the library's test server, the harness dispatch, and ground code
# owning a session's servers. libmcp is this repository's libmcp/.
# libmcp embeds its validator, while curl/json-c remain shared dependencies.
# --static here would also demand every private curl archive/development symlink.
LIBMCP_SRC ?= $(CURDIR)/libmcp
MCP_LIBS = $(foreach f,$(shell pkg-config --libs libmcp json-c libcurl),-L$(f)) -L-lm -L-lpthread $(if $(filter Darwin,$(shell uname -s)),-L-liconv,-L-ldl)
MCP_SERVER = LIBMCP_SERVER=$(LIBMCP_SRC)/tests/server.py
# 「[Opus 5.5] ground_code is the one ground binary these run; dub's ground was built for none of them.」
test-mcp: ground_code
	mkdir -p build
	cc -c $(LIBMCP_SRC)/tests/abi.c $(shell pkg-config --cflags libmcp) -o build/abi.o
	ldc2 -betterC -I=source -of=build/abi-test mcp/abi.d build/abi.o $(MCP_LIBS)
	build/abi-test
	ldc2 -betterC -I=source -of=build/mcp-client mcp/client.d source/mcpcmd.d $(MCP_LIBS)
	$(MCP_SERVER) python3 mcp/test_d.py build/mcp-client
	ldc2 -betterC -I=source -of=build/mcp-harness mcp/harness.d source/code/mcp.d source/code/reply.d source/libjsonc.d $(MCP_LIBS)
	$(MCP_SERVER) python3 mcp/test_harness.py build/mcp-harness
	$(MCP_SERVER) python3 mcp/test_ground.py ./ground_code
	ldc2 -betterC -I=source -of=build/checked-test mcp/checked.d source/code/mcp.d source/code/reply.d source/libjsonc.d $(MCP_LIBS)
	python3 mcp/test_checked.py build/checked-test
	ldc2 -betterC -I=source -of=build/abort-test mcp/abort.d source/code/mcp.d source/code/reply.d source/libjsonc.d $(MCP_LIBS)
	python3 mcp/test_abort.py build/abort-test

# 「[Opus 5.5] The live checks' driver and the MCP servers they hand a session: C11 and POSIX, under libacp's warnings.」
LIVE_CFLAGS = -std=c11 -O2 -Wall -Wextra -Wpedantic -Werror -Wshadow -Wconversion -Wsign-conversion -Wstrict-prototypes \
	-Wmissing-prototypes -Wcast-qual -Wformat=2 -Wundef -Wvla -Wnull-dereference -Wimplicit-fallthrough
build/acp_live: mcp/live/acp_live.c
	mkdir -p build
	cc $(LIVE_CFLAGS) $< -o $@
build/echo_server: mcp/live/echo_server.c
	mkdir -p build
	cc $(LIVE_CFLAGS) $< -o $@
build/elicit_server: mcp/live/elicit_server.c
	mkdir -p build
	cc $(LIVE_CFLAGS) $< -o $@

# CTFE assertions in tools/*_test.d — failure shows as compile error.
test-tools:
	ldc2 -c -od=/tmp -I=tools tools/filelist.d tools/filelist_test.d
	ldc2 -c -od=/tmp -I=tools tools/cases.d tools/cases_test.d
	ldc2 -c -od=/tmp -I=tools tools/concept.d tools/concept_test.d
	ldc2 -c -od=/tmp -I=tools -J=doc tools/bind.d tools/bind_test.d
# -J=doc lets the book's own preamble be read at CTFE, so a face the machine
# resolves rather than the closure fails the build instead of the tag.
	ldc2 -c -od=/tmp -I=tools -J=doc tools/typeset.d tools/typeset_test.d
	ldc2 -c -od=/tmp -I=tools tools/openapi.d tools/openapi_test.d
	ldc2 -c -od=/tmp -I=tools tools/floor.d tools/floor_test.d
	ldc2 -c -od=/tmp -I=tools tools/machine.d tools/machine_test.d
	ldc2 -c -od=/tmp -I=tools tools/keep.d tools/keep_test.d
	ldc2 -unittest -main -od=/tmp -of=/tmp/ground-stamp-test -I=tools tools/stamp.d tools/stamp_test.d
	/tmp/ground-stamp-test
	ldc2 -unittest -main -od=/tmp -of=/tmp/ground-projects-test -I=tools -I=libpbt tools/projects.d libpbt/pbt/read.d tools/projects_test.d
	/tmp/ground-projects-test
	ldc2 -unittest -main -od=/tmp -of=/tmp/ground-evalfile-test -I=tools -I=libpbt tools/evalfile.d tools/projects.d tools/stamp.d libpbt/pbt/read.d tools/evalfile_test.d
	/tmp/ground-evalfile-test
	ldc2 -c -od=/tmp -I=tools -I=source tools/press.d tools/cases.d tools/concept.d tools/notes.d source/fmt.d tools/press_test.d
	ldc2 -c -od=/tmp -I=tools tools/notes.d tools/cases.d tools/notes_test.d

# Same shape for ug/*_test.d.
test-ug:
	ldc2 -c -betterC -od=/tmp -I=ug ug/clock.d ug/clock_test.d
	ldc2 -c -betterC -od=/tmp -I=ug ug/json.d ug/json_test.d
	ldc2 -c -betterC -od=/tmp -I=ug -I=source ug/git.d ug/git_test.d
	ldc2 -c -betterC -od=/tmp -I=ug ug/status.d ug/status_test.d
	ldc2 -c -betterC -od=/tmp -I=ug ug/perf.d ug/perf_test.d
	ldc2 -c -betterC -od=/tmp -I=ug ug/perf.d ug/scan_test.d
	ldc2 -c -betterC -od=/tmp -I=ug ug/sql.d ug/sql_test.d
	ldc2 -c -betterC -od=/tmp -I=ug ug/qntx.d ug/json.d ug/qntx_test.d
	ldc2 -c -betterC -od=/tmp -I=ug -I=source -I=libpbt ug/probe.d ug/qntx.d ug/json.d source/http.d source/zbuf.d ug/probe_test.d
	ldc2 -c -betterC -od=/tmp -I=ug ug/path.d ug/path_test.d
	ldc2 -c -betterC -od=/tmp -I=ug ug/row.d ug/clock.d ug/path.d ug/status.d ug/row_test.d
	ldc2 -c -betterC -od=/tmp -I=ug -I=source ug/tmux.d ug/statusline.d ug/json.d ug/tmux_test.d
	ldc2 -c -betterC -od=/tmp -I=ug -I=source ug/kept.d ug/tmux.d ug/statusline.d ug/json.d ug/kept_test.d
	ldc2 -c -betterC -od=/tmp -I=ug -I=source -I=libpbt ug/usage.d source/sessionmodel.d source/spend.d ug/usage_test.d
	ldc2 -c -betterC -od=/tmp -I=ug -I=source -I=libpbt ug/fable.d ug/json.d ug/statusline.d ug/probe.d ug/qntx.d source/http.d source/zbuf.d ug/fable_test.d
	ldc2 -betterC -of=/tmp/ug-close-test -I=ug ug/sql.d ug/close_test.d -L-lsqlite3
	/tmp/ug-close-test
	ldc2 -betterC -of=/tmp/ug-named-test -I=ug ug/named.d ug/named_test.d
	/tmp/ug-named-test
	ldc2 -betterC -of=/tmp/ug-host-test -I=ug -I=source -I=libpbt -i ug/host_test.d $(UG_LIBS)
	/tmp/ug-host-test

# ug the way Claude Code runs it: frames cancelled mid-run, against a QNTX that
# never answers. Not part of make test, because it waits on curl's timeout.
test-ug-live: build ug
	ldc2 -betterC -of=/tmp/ug-live-test ug/live_test.d -L-lsqlite3
	/tmp/ug-live-test ug/ug ./ground

# The row runs from PREFIX, not from the checkout: a status line pointed at a
# build directory goes blank the moment that directory moves.
#
# A binary is renamed into place, never copied over the one already there. cp
# onto an existing file keeps its inode. On 2026-09-14, arm64 macOS: the ground
# cp wrote over the running one was SIGKILLed on every launch, codesign said
# valid, and the same bytes copied to a new inode ran.
install-ug: ug ug/ground_tmux
	mkdir -p $(PREFIX)/bin
	for b in ug ground_tmux; do cp ug/$$b $(PREFIX)/bin/$$b.new && mv -f $(PREFIX)/bin/$$b.new $(PREFIX)/bin/$$b; done

# "make ground aget fix it"
# 「[Opus 5.5] A tree without controls/local folds no project, and its sand in place of the machine's is the floor:」
# 「[Opus 5.5] refused before anything is copied (tools/keep.d).」
INSTALLED_SAND = $(HOME)/.local/share/ground/sand/$(notdir $(SAND_LIB))
tools/keepsand: tools/keepsand.d tools/keep.d
	ldc2 -of=tools/keepsand -I=tools tools/keepsand.d tools/keep.d

keep-sand: sand tools/keepsand
	tools/keepsand .ctfe/sand.projects $(INSTALLED_SAND)

# "more elegant would be"
# "to just take into account the worktree"
# "and make it clear that that ground is active for that worktree"
# 「[Opus 5.5] A tree whose .git is a file is a worktree. Its install is its own: the programs and a」
# 「[Opus 5.5] sand go to .ground in it, and what the machine runs is not touched (source/standing.d).」
# 「[Opus 5.5] Its sand folds the controls the machine's sand was folded from, kept beside that sand.」
WORKTREE := $(shell [ -f .git ] && pwd)
MACHINE_LOCAL = $(HOME)/.local/share/ground/sand/local

ifneq ($(WORKTREE),)
install:
	@if ls $(MACHINE_LOCAL)/*.pbt >/dev/null 2>&1; then \
		mkdir -p controls/local && rm -f controls/local/*.pbt controls/local/*.py controls/local/.origin && \
		for f in $(MACHINE_LOCAL)/*.pbt $(MACHINE_LOCAL)/*.py $(MACHINE_LOCAL)/.origin; do [ ! -f "$$f" ] || cp "$$f" controls/local/ || exit 1; done; \
	elif ! ls controls/local/*.pbt >/dev/null 2>&1; then \
		echo "install: $(MACHINE_LOCAL) holds no controls, so this worktree's sand would be the floor"; exit 1; \
	fi
	$(MAKE) build $(BINS) keep-sand
	mkdir -p .ground/bin .ground/sand
	for b in ground $(BINS); do cp $$b .ground/bin/$$b.new && mv -f .ground/bin/$$b.new .ground/bin/$$b; done
	cp $(SAND_LIB) .ground/sand/$(notdir $(SAND_LIB)).new && mv -f .ground/sand/$(notdir $(SAND_LIB)).new .ground/sand/$(notdir $(SAND_LIB))
	cp .ctfe/sand.projects .ground/sand/$(notdir $(SAND_LIB)).projects
	@echo "install: ground $$(cat .version) is this worktree's, in $(WORKTREE)/.ground. It runs for sessions standing in $(WORKTREE); the machine's ground is untouched."
else
# 「[Opus 5.5] ug is installed by the recipe, after keep-sand has passed: as a prerequisite beside it, make -j」
# 「[Opus 5.5] could copy ug before the check refused.」
install: build $(BINS) keep-sand
	$(MAKE) install-ug
	mkdir -p $(MACHINE_LOCAL)
# 「[Opus 5.6] The .py an eval names go with the pbt that names it, or the next sand folded from here stops at it.」
	rm -f $(MACHINE_LOCAL)/*.pbt $(MACHINE_LOCAL)/*.py $(MACHINE_LOCAL)/.origin
	for f in controls/local/*.pbt controls/local/*.py controls/local/.origin; do [ ! -f "$$f" ] || cp "$$f" $(MACHINE_LOCAL)/ || exit 1; done
	mkdir -p $(PREFIX)/bin
	for b in ground $(BINS); do cp $$b $(PREFIX)/bin/$$b.new && mv -f $(PREFIX)/bin/$$b.new $(PREFIX)/bin/$$b; done
# "i want FLOOR+LOCALSAND+COMET"
# This machine's own sand, held with the floor and any comet (source/sand/load.d).
	mkdir -p $(HOME)/.local/share/ground/sand
	cp $(SAND_LIB) $(HOME)/.local/share/ground/sand/$(notdir $(SAND_LIB)).new && mv -f $(HOME)/.local/share/ground/sand/$(notdir $(SAND_LIB)).new $(HOME)/.local/share/ground/sand/$(notdir $(SAND_LIB))
	cp .ctfe/sand.projects $(INSTALLED_SAND).projects.new && mv -f $(INSTALLED_SAND).projects.new $(INSTALLED_SAND).projects
# The ACP schemas flake.nix pins, linked from the store; the link roots them
# against a garbage collection. ground parity reads them under ~/.local, so a
# PREFIX elsewhere shows the schema as absent rather than measuring another.
	mkdir -p $(PREFIX)/lib/ground
	nix build .#acp-schemas --out-link $(PREFIX)/lib/ground/acp
	nix build .#mcp-schemas --out-link $(PREFIX)/lib/ground/mcp
	nix build .#dsh-hooks --out-link $(PREFIX)/lib/ground/dsh
	nix build .#shipped-sources --out-link $(PREFIX)/lib/ground/shipped
	nix build .#acp-sdks --out-link $(PREFIX)/lib/ground/acp-sdk
	$(MAKE) prune-dub-cache
	./ground attest
# Every install by someone who has built parity is a run of it, so the series
# has a point per ground built. Nobody else needs it, and install does not build it.
	@if [ -x ground_parity ]; then ./ground_parity; else echo "install: ground_parity not built, no point added to the series (make ground_parity)"; fi
	./ground decay
endif

# dub keys its cache by version and every commit is a version: 129 builds, 18G.
DUB_CACHE := $(HOME)/.dub/cache/ground
prune-dub-cache:
	ls -td $(DUB_CACHE)/*/ | tail -n +4 | xargs rm -rf

# The book is generated from the source it documents, so it cannot describe a
# ground that does not exist. Both comment kinds are prose: a // line and a
# /// line reach the page alike.
press: tools/press.d tools/cases.d tools/concept.d tools/notes.d source/fmt.d
	ldc2 -of=tools/press -I=tools -I=source tools/press.d tools/cases.d tools/concept.d tools/notes.d source/fmt.d

# -J=doc lets bind.d carry doc/book.css, so the stylesheet is a file to read
# and the pages still stand on their own.
binder: tools/binder.d tools/bind.d doc/tokens.css doc/book.css
	ldc2 -of=tools/binder -I=tools -J=doc tools/binder.d tools/bind.d

# One typesetter, and the web copy is bound from what it set. Page 12 on the
# screen is the sheet carrying 12 on paper, because it is that sheet and not a
# second rendering of the same source.
book: press binder build ground_parity
	mkdir -p doc/tex doc/measured
# What this ground measured, read out of the store: the parity table as it
# stands and the series of every run before it, and libMCP's against MCP.
	./ground_parity tex > doc/measured/parity.tex
	./ground_parity tex mcp > doc/measured/libmcp.tex
# press clears doc/tex itself, once it has proved every example fits a page.
# Clearing here meant a halt deleted the last good book on its way out.
	./tools/press
# What each build cost, as the node holds the bench:ctfe rows.
	./ground ctfe tex > doc/measured/ctfe.tex
	rm -f doc/html/*.html
# B5, and the margin is only what keeps the ink off the edge.
	@printf '%s\n' \
	  "\\usepackage[paperwidth=176mm,paperheight=250mm," \
	  "            inner=20mm,outer=16mm,top=18mm,bottom=20mm]{geometry}" \
	  > doc/edition.tex
	@printf '%s\n' \
	  "\\newcommand{\\groundcommit}{`git rev-parse --short HEAD`}" \
	  "\\newcommand{\\groundbuilt}{`date -u +%Y-%m-%dT%H:%M:%SZ`}" \
	  "\\newcommand{\\groundapi}{Claude Code hooks}" \
	  > doc/provenance.tex
	cd doc && latexmk -xelatex -silent -interaction=nonstopmode -jobname=book book.tex
	GROUND_COMMIT=`git rev-parse --short HEAD` \
	GROUND_BUILT=`date -u +%Y-%m-%dT%H:%M:%SZ` \
	./tools/binder

# The annotation copy. A4, and the 70mm outer margin is the whole point of it:
# a column to write in beside every row, down every page. No web copy — this
# edition is read on paper or not at all.
annot: press
	mkdir -p doc/tex
	./tools/press
	@printf '%s\n' \
	  "\\usepackage[paperwidth=210mm,paperheight=297mm," \
	  "            inner=20mm,outer=70mm,top=18mm,bottom=20mm]{geometry}" \
	  > doc/edition.tex
	@printf '%s\n' \
	  "\\newcommand{\\groundcommit}{`git rev-parse --short HEAD`}" \
	  "\\newcommand{\\groundbuilt}{`date -u +%Y-%m-%dT%H:%M:%SZ`}" \
	  "\\newcommand{\\groundapi}{Claude Code hooks}" \
	  > doc/provenance.tex
# Its own jobname, so the two editions cannot overwrite each other. The folio
# map is named after the job already, so it follows without being told.
	cd doc && latexmk -xelatex -silent -interaction=nonstopmode -jobname=annot book.tex
	@echo "annot: doc/annot.pdf is the A4 annotation copy"

endif
