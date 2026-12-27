#!/usr/bin/env bash
set -euo pipefail
# Before cutover the original SSH-encrypted files must remain usable.
[[ -f secrets/recipients.json ]] || exit 0
rules=$(nix-instantiate --eval --strict --json secrets/secrets.nix)
while IFS= read -r -d '' file; do
  count=$(jq -er --arg name "${file#secrets/}" '.[$name].publicKeys | length | select(. > 0)' <<< "$rules")
  age-inspect --json "$file" | jq -e --argjson count "$count" '
    .postquantum == "yes" and (.stanza_types | length == $count)
  ' >/dev/null || { echo "Check PQ recipients for $file" >&2; exit 1; }
done < <(find secrets -type f -name '*.age' -print0)
