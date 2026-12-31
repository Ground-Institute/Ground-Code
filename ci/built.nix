# 「[Opus 5.5] The workflow that offers ground to be put on a machine. .github/workflows/built.yml is emitted」
# 「[Opus 5.5] from this and is never edited by hand:」
#
#   「[Opus 5.5] nix eval --json --file ci/built.nix | jq . > .github/workflows/built.yml」
#
# "if they dont offer it, make them offer it, it's that simple."
# "No more custom scripts"
# "Mycelia owned in the way that Mycelia will update itself, and the rest without needing the rest"
# "but you can get them there?"
# "by configuring it's Mycelia pbt ?"
#
# 「[Opus 5.5] A machine whose pbt says it serves ground has it put by mycelia (Ground-Institute/」
# 「[Opus 5.5] mycelia stands.d), which asks a project for one thing: a release built-<branch> holding」
# 「[Opus 5.5] a tree for each commit, Ground-Code-x86_64-linux-<commit>.tar.gz, and a file head naming」
# 「[Opus 5.5] the newest. The tree is release/linux's seven static binaries in bin/, and commit;」
# 「[Opus 5.6] a Mac's is release/macos's seven in bin/, the libraries they load in lib/, and commit.」
# 「[Opus 5.6] The file runs-on says a hook and a session start them: mycelia ends none of it (stands.d).」
# 「[Opus 5.5] Only a pushed branch is offered, and only it and a pull request that changes this」
# 「[Opus 5.5] workflow are built: a pull request's minutes are already counted (#393).」
let
  commit = "\${{ github.event.pull_request.head.sha || github.sha }}";
  release = "built-\${{ github.ref_name }}";
in
{
  name = "built";
  on = {
    push.branches = [ "main" "*-stack" ];
    # 「[Opus 5.5] A pull request that changes this workflow builds and proves the tree, and offers nothing.」
    pull_request.paths = [ "ci/built.nix" ".github/workflows/built.yml" ];
  };
  concurrency = {
    group = "built-\${{ github.event.pull_request.number || github.ref_name }}";
    cancel-in-progress = false;
  };
  permissions.contents = "write";

  jobs.tree = {
    name = "ground, as a tree a machine is put";
    runs-on = "ubuntu-latest";
    container = "alpine:3.22";
    env.COMMIT = commit;
    steps = [
      { run = "apk add --no-cache git tar"; }
      {
        uses = "actions/checkout@v6";
        "with".fetch-depth = 0;
      }
      { run = "git config --global --add safe.directory \"$GITHUB_WORKSPACE\""; }
      {
        # 「[Opus 5.5] The static libraries release/linux builds, as the release workflow keeps them.」
        uses = "actions/cache@v4";
        "with" = {
          path = "/opt/static";
          key = "static-deps-\${{ hashFiles('release/linux', 'libmcp/json-c-strict-utf8.patch') }}";
        };
      }
      {
        name = "ground, static, in Alpine";
        run = "sh release/linux \"$COMMIT\"";
      }
      {
        name = "The tree";
        run = ''
          mkdir -p tree/bin
          cp ground-x86_64-linux/* tree/bin/
          printf '%s\n' "$COMMIT" > tree/commit
          : > tree/runs-on
          tar -czf "Ground-Code-x86_64-linux-$COMMIT.tar.gz" -C tree .
          ls -l "Ground-Code-x86_64-linux-$COMMIT.tar.gz"
        '';
      }
      {
        uses = "actions/upload-artifact@v7";
        "with" = {
          name = "ground-tree";
          path = "Ground-Code-x86_64-linux-*.tar.gz";
          if-no-files-found = "error";
        };
      }
    ];
  };

  # "the release job itself proves it: it downloads its own asset into a clean container with no Nix"
  # 「[Opus 5.5] The tree, opened where nothing was built, holds what it says and each binary starts.」
  jobs.starts = {
    name = "it starts from the tree, opened where nothing was built";
    needs = [ "tree" ];
    runs-on = "ubuntu-latest";
    container = {
      image = "debian:12";
      options = "--cap-add SYS_PTRACE";
    };
    env.COMMIT = commit;
    steps = [
      {
        uses = "actions/download-artifact@v8";
        "with".name = "ground-tree";
      }
      {
        uses = "actions/checkout@v6";
        "with".path = "src";
      }
      {
        env.NOT_NAMED = "\${{ vars.NOT_NAMED }}";
        run = ''
          mkdir opened
          tar -xzf "Ground-Code-x86_64-linux-$COMMIT.tar.gz" -C opened
          test "$(cat opened/commit)" = "$COMMIT"
          test -f opened/runs-on
          sh src/release/proven "$PWD/opened/bin"
        '';
      }
    ];
  };

  # "but Mycelia could own this"
  # 「[Opus 5.6] ground for an arm64 Mac, built when a branch is pushed. It holds up no head: a Mac that asks」
  # 「[Opus 5.6] before its tree is there keeps what stands, and asks again.」
  jobs.tree-macos = {
    name = "ground, as a tree a Mac is put";
    needs = [ "starts" ];
    "if" = "github.event_name == 'push'";
    runs-on = "macos-latest";
    timeout-minutes = 30;
    env = {
      COMMIT = commit;
      RELEASE = release;
      GH_TOKEN = "\${{ github.token }}";
    };
    steps = [
      {
        uses = "actions/checkout@v6";
        "with".fetch-depth = 0;
      }
      { uses = "cachix/install-nix-action@v31"; }
      {
        name = "ground, built and started on a Mac";
        run = "release/macos \"$COMMIT\"";
      }
      {
        name = "The tree, on the release a machine asks";
        run = ''
          printf '%s\n' "$COMMIT" > ground-aarch64-macos/commit
          : > ground-aarch64-macos/runs-on
          tar -czf "Ground-Code-aarch64-macos-$COMMIT.tar.gz" -C ground-aarch64-macos .
          if ! gh release view "$RELEASE" > /dev/null 2>&1; then
            gh release create "$RELEASE" --prerelease --target "$COMMIT" --title "$RELEASE" \
              --notes "ground as a tree for each commit, and head naming the newest: what mycelia puts on a machine that serves ground." || gh release view "$RELEASE" > /dev/null
          fi
          gh release upload "$RELEASE" "Ground-Code-aarch64-macos-$COMMIT.tar.gz" --clobber
        '';
      }
    ];
  };

  jobs.offered = {
    name = "on the release a machine asks, and head names it";
    needs = [ "starts" ];
    "if" = "github.event_name == 'push'";
    runs-on = "ubuntu-latest";
    env = {
      COMMIT = commit;
      RELEASE = release;
      GH_TOKEN = "\${{ github.token }}";
      GH_REPO = "\${{ github.repository }}";
    };
    steps = [
      {
        uses = "actions/download-artifact@v8";
        "with".name = "ground-tree";
      }
      {
        run = ''
          if ! gh release view "$RELEASE" > /dev/null 2>&1; then
            gh release create "$RELEASE" --prerelease --target "$COMMIT" --title "$RELEASE" \
              --notes "ground as a tree for each commit, and head naming the newest: what mycelia puts on a machine that serves ground." || gh release view "$RELEASE" > /dev/null
          fi
          gh release upload "$RELEASE" "Ground-Code-x86_64-linux-$COMMIT.tar.gz" --clobber
          printf '%s\n' "$COMMIT" > head
          gh release upload "$RELEASE" head --clobber
          gh release view "$RELEASE" --json assets --jq '.assets | map(select(.name != "head")) | sort_by(.createdAt) | reverse | .[20:] | .[].name' |
            while read -r old; do gh release delete-asset "$RELEASE" "$old" --yes; done
        '';
      }
    ];
  };
}
