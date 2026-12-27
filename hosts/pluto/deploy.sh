set -euo pipefail
url=https://raw.githubusercontent.com/RiscadoA/nixconfig/main/pluto.release
status=$(curl -sS --max-time 60 --max-filesize 8192 -o candidate -w '%{http_code}' "$url")
case $status in
  404) exit 0 ;; # No release published yet.
  200) ;;
  *) echo "Release fetch failed ($status)" >&2; exit 1 ;;
esac
head -n1 candidate > manifest
tail -n+2 candidate > signature
ssh-keygen -Y verify -f "$SIGNERS" -I pluto -n nixconfig-pluto -s signature < manifest
read -r issued rev hash < manifest
[[ $issued =~ ^[1-9][0-9]{9}$ && $rev =~ ^[a-f0-9]{40}$ && $hash =~ ^sha256-[a-zA-Z0-9+/]{43}=$ ]]
last=0
if [[ -f activated ]]; then read -r last < activated; fi
if (( issued <= last )); then exit 0; fi
now=$(date +%s)
(( issued <= now + 300 && now - issued < 86400 ))

# The approval commit is separate. Check the source revision it authorizes.
api=https://api.github.com/repos/RiscadoA/nixconfig/actions/workflows/nixos.yml/runs
curl -fsS --max-time 45 --max-filesize 1048576 -o runs.json \
  "$api?event=push&branch=main&head_sha=$rev&per_page=1"
if ! jq -e --arg rev "$rev" '
  .workflow_runs[0] |
  .head_sha == $rev and .head_branch == "main" and .event == "push" and
  .head_repository.full_name == "RiscadoA/nixconfig" and
  .path == ".github/workflows/nixos.yml" and
  .status == "completed" and .conclusion == "success"
' runs.json > /dev/null; then
  echo "Waiting for successful NixOS push CI for $rev"
  exit 0
fi

# Verify the unpacked tree before allowing Nix to evaluate the flake.
src=$(nix store prefetch-file --unpack --json --expected-hash "$hash" \
  "https://codeload.github.com/RiscadoA/nixconfig/tar.gz/$rev" | jq -er .storePath)
echo "Activating Pluto revision $rev"
nixos-rebuild switch --flake "path:$src#pluto" --no-update-lock-file
echo "$issued" > activated.new
mv activated.new activated
