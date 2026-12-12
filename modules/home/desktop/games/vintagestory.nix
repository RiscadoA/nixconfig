# modules/home/desktop/games/vintagestory.nix
#
# Author: Ricardo Antunes <me@riscadoa.com>
# URL:    https://github.com/RiscadoA/nixconfig
#
# vintagestory home configuration.

{ lib, config, pkgs, ... }:
let
  inherit (lib) mkEnableOption mkOption types mkIf;
  inherit (builtins) fetchurl;
  cfg = config.modules.desktop.games.vintagestory;

  vintagestory = pkgs.unstable.vintagestory.overrideAttrs (oldAttrs: rec {
    version = "1.23.0-pre.3";
    src = pkgs.fetchurl {
      url = "https://cdn.vintagestory.at/gamefiles/pre/vs_client_linux-x64_${version}.tar.gz";
      hash = "sha256-acR/QzxwYxiGOaXEUFFUzg2+oadrnn0avi48lHgUUQM=";
    };
  });
in
{
  options.modules.desktop.games.vintagestory.enable = mkEnableOption "vintagestory";

  config = mkIf cfg.enable {
    home.packages = [
      (pkgs.symlinkJoin {
        name = "vintagestory";
        paths = [ vintagestory ];
        buildInputs = [ pkgs.makeWrapper ];
        postBuild = ''
          wrapProgram $out/bin/vintagestory \
            --set mesa_glthread false \
            --set __NV_PRIME_RENDER_OFFLOAD 1 \
            --set __NV_PRIME_RENDER_OFFLOAD_PROVIDER NVIDIA-G0 \
            --set __GLX_VENDOR_LIBRARY_NAME nvidia \
            --set __VK_LAYER_NV_optimus NVIDIA_only
        '';
      })
    ];
  };
}
