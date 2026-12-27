# NixOS configuration

In this repository you can find my NixOS configuration flake.
This configuration was built based mainly on the following resources:
- [hlissner's dotfiles](https://github.com/hlissner/dotfiles);
- [erase your darlings](https://grahamc.com/blog/erase-your-darlings);

I use [Home Manager](https://github.com/nix-community/home-manager).

------

|                |                                                          |
|----------------|----------------------------------------------------------|
| **Shell:**     | zsh                                                      |
| **WM:**        | hyprland + waybar                                        |
| **Terminal:**  | kitty                                                    |
| **Launcher:**  | rofi                                                     |
| **Browser:**   | firefox                                                  |

## Pluto releases

GitHub Actions evaluates Mercury and builds Pluto on pull requests and pushes to
main. Monday's scheduled run and manual runs refresh flake.lock first. Enable
**Allow GitHub Actions to create and approve pull requests** in the repository's
Actions settings for the update PR. The workflow never approves or merges it.

The existing nixos-upgrade timer still trusts main until the first switch.
Before that switch, check Tailscale SSH and sudo from a second session and
retain Hetzner console access. Verify the pinned user keys in
hosts/pluto/allowed-signers against Halley and Mercury. After switching, check
that pluto-deploy.timer is active and nixos-upgrade.timer is gone.

1. Review the changes since the last authorized revision, including flake.lock.
   Push main to start CI. A push or merge alone does not authorize activation.
2. On Halley or Mercury, run `deploy-pluto` from a clean jj checkout directly
   above main. Use the command installed by a trusted Home Manager generation.
   The default key is ~/.ssh/id_ed25519.pub with its private key in ssh-agent.
   Set PLUTO_KEY to a private key path to sign without an agent.
3. Check the revision and type `deploy`. The command pushes a follow-up commit
   containing pluto.release. The signature covers the timestamp, exact revision
   and Nix hash of the tracked tree. Either pinned key can authorize a release.
4. Pluto polls every two minutes. It waits for the NixOS push workflow on
   main to succeed for the exact signed source revision. You can sign while
   CI runs. A green PR, scheduled job or approval commit cannot substitute for
   that result. If the run failed, rerun it or push and authorize a fix.
   Check `journalctl -u pluto-deploy` on Pluto.
   Approvals expire after 24 hours. Previously activated timestamps are ignored.
   To roll back, revert the change on main and sign a fresh release.

Keep both private keys off CI. If either is compromised, disable the timer on
Pluto and replace the signer list from a trusted local configuration before
resuming. A signer can authorize arbitrary root-level changes.
