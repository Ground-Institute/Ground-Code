# 「[Fable 5.2] libpbt's own workflow. .github/workflows/libpbt.yml is emitted from this and is」
# 「[Fable 5.2] never edited by hand:」
#   「[Fable 5.2] nix eval --json --file ci/libpbt.nix | jq . > .github/workflows/libpbt.yml」
#
# "because for a libpbt change, we dont need to wait for ground-code to adopt it right away if its just a small thing Mycelia needed."
# 「[Fable 5.2] A pull request that changes libpbt and nothing else runs this and not ci.nix. What main」
# 「[Fable 5.2] holds is built whole there, with ground on it.」
{
  name = "libpbt";

  on = {
    push = {
      branches = [ "main" ];
      paths = [ "libpbt/**" ];
    };
    pull_request.paths = [ "libpbt/**" "ci/libpbt.nix" ".github/workflows/libpbt.yml" ];
  };

  jobs.libpbt = {
    runs-on = "ubuntu-latest";
    steps = [
      { uses = "actions/checkout@v6"; }
      { uses = "cachix/install-nix-action@v30"; }
      # 「[Fable 5.2] The compiler flake.lock pins, and not the dev shell, which builds libmcp and libacp first.」
      { run = "nix shell --inputs-from . nixpkgs#ldc -c make -C libpbt test"; }
    ];
  };
}
