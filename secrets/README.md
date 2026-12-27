# Migrating agenix to post-quantum age

Use three separate native age identities. Mercury and Halley can decrypt all
five files. Pluto can decrypt only the three files under `pluto/`. Waybar uses
the desktop user's identity. Keep private keys outside this repository, the
Nix store and chat. Back up the keys on encrypted offline storage.

## 1. Generate keys locally

On **each** machine, set this shell variable to the age 1.4.0 package pinned
by this configuration.

```sh
agebin=$(nix build --no-link --print-out-paths github:NixOS/nixpkgs/ff8c1669a92f2e940794464130164ea73ed8c9a6#age)/bin
"$agebin/age" --version
```

On **Mercury and Halley**, as riscadoa, run the following separately on each.
If you already generated identity.agekey, skip the generation line and
derive recipient.pub from your existing identity, even if you previously
saved the public key as halley.pub.

```sh
umask 077
install -d -m 700 ~/.config/agenix
"$agebin/age-keygen" -o ~/.config/agenix/identity.agekey
"$agebin/age-keygen" -y ~/.config/agenix/identity.agekey > ~/.config/agenix/recipient.pub
sha256sum ~/.config/agenix/recipient.pub
```

On **Pluto**, keep the private identity root-only.

```sh
sudo install -d -m 700 /var/lib/agenix
sudo "$agebin/age-keygen" -o /var/lib/agenix/identity.agekey
sudo "$agebin/age-keygen" -y /var/lib/agenix/identity.agekey > ~/pluto-age.pub
sha256sum ~/pluto-age.pub
```

If a key already exists, stop and check its origin. Never overwrite it.
Only the public recipient starts with `age1pq1`.

## 2. Migrate on Halley or Mercury

From the repository root, copy only the public recipients. Compare the
checksums with the values displayed on the original machines.

```sh
case "$(hostname -s)" in
  halley) peer=mercury; peer_ip=100.124.202.87 ;;
  mercury) peer=halley; peer_ip=100.110.14.22 ;;
esac

ssh "riscadoa@$peer_ip" 'cat ~/.config/agenix/recipient.pub' > ~/.config/agenix/"$peer".pub
ssh riscadoa@100.126.246.110 'cat ~/pluto-age.pub' > ~/.config/agenix/pluto.pub
sha256sum ~/.config/agenix/"$peer".pub ~/.config/agenix/pluto.pub
jj status
```

Start with a clean checkout. The helper detects the local hostname and uses ~/.ssh/id_ed25519 to read
the old files. Legacy age warnings are expected for these last decryptions.

```sh
nix develop -c python3 bin/migrate-age
jj diff --stat
```

Expect five changed ciphertexts and one new public recipients.json. The
helper checks every plaintext in memory before installing the batch. The
JSON file switches both NixOS and Home Manager to PQ-only identities.
Keep all six changes together. If interrupted, inspect the working copy
before rebuilding. Keep the prior encrypted revision and SSH keys for recovery.

## 3. Verify before pushing

Send only ciphertext for testing. In the same shell as step 2,
copy the relevant files into fresh private directories on the other desktop and Pluto.

```sh
ssh "riscadoa@$peer_ip" 'mkdir -m 700 ~/age-check'
scp secrets/*.age secrets/pluto/*.age "riscadoa@${peer_ip}:age-check/"
ssh riscadoa@100.126.246.110 'mkdir -m 700 ~/age-check'
scp secrets/pluto/*.age riscadoa@100.126.246.110:age-check/
```

On the other desktop in the shell from step 1, expect five successful decryptions.

```sh
for f in ~/age-check/*.age; do
  AGE_PQC_REQUIRED=YES "$agebin/age" -d -i ~/.config/agenix/identity.agekey "$f" >/dev/null && echo "OK $f" || break
done
```

On Pluto in the shell from step 1, expect three.

```sh
for f in ~/age-check/*.age; do
  sudo env AGE_PQC_REQUIRED=YES "$agebin/age" -d -i /var/lib/agenix/identity.agekey "$f" >/dev/null && echo "OK $f" || break
done
```

Only after all checks pass, run on the initiating desktop from a cleanly based main checkout.

```sh
jj commit secrets -m "Re-encrypt agenix secrets for native PQ identities"
jj bookmark move main --to @-
jj git push --remote origin --bookmark main
```

Rebuild Mercury and Halley from the updated checkout. Follow the
[Pluto release procedure](../README.md#pluto-releases) and verify the timer,
Cloudflare tunnel, ACME renewal and both Gmail widgets.

## 4. Rotate historical credentials

Old ciphertext remains in history. Issue replacements, deploy and test each
replacement, then revoke the old credential. For Gmail IMAP, check whether
Waybar uses a [Google app password](https://support.google.com/accounts/answer/185833).
If so replace that app password. On either desktop after migration, use a local
editor without swap or backup files and a private runtime directory.

```sh
nix develop
cd secrets
export AGE_PQC_REQUIRED=YES TMPDIR="$XDG_RUNTIME_DIR"
EDITOR='vim -n -i NONE -u NONE' agenix -i ~/.config/agenix/identity.agekey -e gmail-password.age
```

Repeat the review, push and desktop rebuild steps before revoking the old
app password. Rotate the scoped Cloudflare DNS token and tunnel credential
separately. Check for remaining Immich volumes and backups before changing
the gocryptfs password. Changing a stored password alone can lock you out.
