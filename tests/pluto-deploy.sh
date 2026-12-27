#!/usr/bin/env bash
# Run from the repository root. No network, real signing keys or activation.
set -euo pipefail
script=$PWD/hosts/pluto/deploy.sh
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
cd "$tmp"
ssh-keygen -q -N '' -t ed25519 -f key
echo "pluto $(cat key.pub)" > signers
export SIGNERS=$PWD/signers
sha=7168ad27ca556587f9c9349d3192f59b8f686bfa
printf "%s %s %s\n" "$(date +%s)" "$sha" "sha256-iqhtCKp3gWqd72PUtACF8IQrbzz6DJG4I/KuDBeMRVU=" > data
ssh-keygen -Y sign -f key -n nixconfig-pluto data
cat data data.sig > release
curl() {
  case ${!#} in
    https://raw.githubusercontent.com/*) cp release candidate; printf 200 ;;
    *"head_sha=$sha&per_page=1") cp response runs.json ;;
    *) exit 1 ;;
  esac
}
nix() { echo fetch >> calls; echo '{"storePath":"/test"}'; }
nixos-rebuild() { echo switch >> calls; }
jq -n --arg sha "$sha" '{workflow_runs:[{head_sha:$sha,head_branch:"main",
  event:"push",head_repository:{full_name:"RiscadoA/nixconfig"},
  path:".github/workflows/nixos.yml",status:"completed",conclusion:"success"}]}' > green
for change in '.workflow_runs=[]' '.workflow_runs[0].status="in_progress"' \
  '.workflow_runs[0].conclusion="failure"' '.workflow_runs[0].head_sha="other"' \
  '.workflow_runs[0].event="pull_request"' '.workflow_runs[0].head_branch="other"'; do
  jq "$change" green > response
  ( source "$script" )
  [[ ! -e calls && ! -e activated ]]
done
cp green response
( source "$script" )
( source "$script" )
[[ $(cat calls) == $'fetch\nswitch' ]]
