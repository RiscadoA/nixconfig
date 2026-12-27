#!/usr/bin/env bash
# Run with nix develop -c bash tests/migrate-age.sh. Only disposable keys are used.
set -euo pipefail
umask 077
repo=$PWD
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
export HOME=$tmp
keys=$HOME/.config/agenix
mkdir -p "$keys" "$HOME/.ssh" "$tmp/project/secrets/pluto"
cd "$tmp/project"
cp "$repo/secrets/secrets.nix" secrets/
ssh-keygen -q -t ed25519 -N '' -f "$HOME/.ssh/id_ed25519"
for host in identity halley pluto; do
  age-keygen -o "$keys/$host.agekey" 2>/dev/null
  age-keygen -y "$keys/$host.agekey" > "$keys/$host.pub"
done
printf 'disposable\0fixture\n' > fixture
for name in gmail-username gmail-password pluto/cloudflare-dns-api-token \
  pluto/cloudflared-credentials.json pluto/immich-gocryptfs-password; do
  AGE_PQC_REQUIRED=ALLOW_INSECURE age -R "$HOME/.ssh/id_ed25519.pub" -o "secrets/$name.age" fixture
done
sha256sum secrets/*.age secrets/pluto/*.age > before
mv "$keys/halley.pub" saved.pub
cp "$keys/pluto.pub" "$keys/halley.pub"
if python3 "$repo/bin/migrate-age"; then exit 1; fi
mv saved.pub "$keys/halley.pub"
sha256sum -c before
python3 "$repo/bin/migrate-age"
bash "$repo/tests/check-age.sh"
export AGE_PQC_REQUIRED=YES
for f in secrets/*.age secrets/pluto/*.age; do
  age -d -i "$keys/halley.agekey" "$f" | cmp fixture -
  if [[ $f == secrets/pluto/* ]]; then
    age -d -i "$keys/pluto.agekey" "$f" | cmp fixture -
  elif age -d -i "$keys/pluto.agekey" "$f" >/dev/null 2>&1; then
    exit 1
  fi
done
if python3 "$repo/bin/migrate-age"; then exit 1; fi
