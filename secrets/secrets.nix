# The migration installs recipients.json only after verifying all ciphertexts.
if !builtins.pathExists ./recipients.json then import ./legacy.nix else
let
  keys = builtins.fromJSON (builtins.readFile ./recipients.json);
  users = [ keys.mercury keys.halley ];
  server = users ++ [ keys.pluto ];
in
assert builtins.all (key: builtins.match "age1pq1[a-z0-9]+" key != null) server;
assert keys.mercury != keys.halley && !(builtins.elem keys.pluto users);
{
  "gmail-username.age".publicKeys = users;
  "gmail-password.age".publicKeys = users;
  "pluto/cloudflare-dns-api-token.age".publicKeys = server;
  "pluto/cloudflared-credentials.json.age".publicKeys = server;
  "pluto/immich-gocryptfs-password.age".publicKeys = server;
}
