#!/bin/sh
# Runs daily as root on the Synology NAS, from /volume1/docker/certs/pull.sh.
# Fetches the certificate from Pluto and installs it over the one imported in DSM.
set -eu
umask 077
dir=/volume1/docker/certs
new=$dir/new

mkdir -p "$new"
ssh -i "$dir/id_ed25519" -p 2222 -o BatchMode=yes -o ConnectTimeout=30 \
  -o StrictHostKeyChecking=accept-new -o UserKnownHostsFile="$dir/known_hosts" \
  nas-cert@100.126.246.110 > "$dir/cert.tar"
tar -C "$new" -xf "$dir/cert.tar"
mv "$new/key.pem" "$new/privkey.pem"
openssl x509 -in "$new/cert.pem" -noout -checkend 0

changed=0
# DSM keeps a copy of the certificate for every service that uses it.
for cert in $(find /usr/syno/etc/certificate /usr/local/etc/certificate -name cert.pem); do
  openssl x509 -in "$cert" -noout -text | grep -q 'DNS:jellyfin\.home\.riscadoa\.com' || continue
  cmp -s "$new/cert.pem" "$cert" && continue
  target=$(dirname "$cert")
  for f in cert.pem chain.pem fullchain.pem privkey.pem; do
    cat "$new/$f" > "$target/$f"
  done
  changed=1
done

if [ "$changed" = 1 ]; then
  /usr/syno/bin/synow3tool --gen-all
  systemctl reload nginx
  echo "Certificate updated"
fi
