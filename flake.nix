# flake.nix
#
# Author: Ricardo Antunes <me@riscadoa.com>
# URL:    https://github.com/RiscadoA/nixconfig
#
# The core of my nix configuration.

{
  description = "Nix configuration for a multi user system.";

  inputs = {
    nixpkgs.url = "github:nixos/nixpkgs/nixos-26.11";
    nixpkgs-unstable.url = "github:nixos/nixpkgs/nixos-unstable";
    home = {
      url = "github:nix-community/home-manager/release-26.11";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    agenix = {
      url = "github:ryantm/agenix";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    niri-flake.url = "github:sodiboo/niri-flake";
    # Deliberately doesn't follow our nixpkgs, so its binary cache is usable.
    nixos-raspberrypi.url = "github:nvmd/nixos-raspberrypi/main";
  };

  outputs = inputs @ { self, ... }:
    let
      inherit (builtins) readDir listToAttrs concatLists attrNames attrValues removeAttrs;
      inherit (inputs.nixpkgs) lib;
      inherit (inputs.home.nixosModules) home-manager;
      inherit (lib) mapAttrs removeSuffix hasSuffix nixosSystem;

      pkgs = mkPkgs inputs.nixpkgs [ self.overlays.default ];
      pkgs' = mkPkgs inputs.nixpkgs-unstable [ ];

      systemModules = mkModules ./modules/system;
      homeModules = mkModules ./modules/home;
      profiles = mkModules ./profiles;

      mkPkgs = pkgs: extraOverlays: system: import pkgs {
        inherit system;
        config.allowUnfree = true;
        config.permittedInsecurePackages = [
          "electron-25.9.0"
          "dotnet-runtime-7.0.20" # Required for vintage story
        ];
        # Gemini CLI is still wanted locally; silence its upstream removal notice.
        config.problems.handlers."gemini-cli".removal = "ignore";
        overlays = extraOverlays ++ (attrValues self.overlays);
      };

      mkOverlays = dir: listToAttrs (map
        (name: {
          name = removeSuffix ".nix" name;
          value = import "${dir}/${name}" {
            packageDir = ./packages;
          };
        })
        (attrNames (readDir dir)) ++ [{
        name = "default";
        value = final: prev: {
          unstable = pkgs' prev.stdenv.hostPlatform.system;
        };
      }]);

      # Imports every nix module from a directory, recursively.
      mkModules = dir: concatLists (attrValues (mapAttrs
        (name: value:
          if value == "directory"
          then mkModules "${dir}/${name}"
          else if value == "regular" && hasSuffix ".nix" name
          then [ (import "${dir}/${name}") ]
          else [ ])
        (readDir dir)));

      # Imports every user defined in a host directory.
      mkUsers = dir: map
        (name: {
          name = removeSuffix ".nix" name;
          value = import "${dir}/${name}";
        })
        (attrNames (readDir dir));

      mkSystem = name: if name == "charon" then "aarch64-linux" else "x86_64-linux";

      # Imports every host defined in a directory.
      mkHosts = dir: listToAttrs (map
        (name: {
          inherit name;
          value = nixosSystem {
            pkgs = pkgs (mkSystem name);
            specialArgs = { 
              configDir = ./config;
              secrets = ./secrets;
            };
            modules =
              let
                users = mkUsers "${dir}/${name}/users";
              in
              [
                { networking.hostName = name; }
                { nixpkgs.hostPlatform = mkSystem name; }
                (import "${dir}/system.nix")
                (import "${dir}/${name}/hardware.nix")
                (import "${dir}/${name}/system.nix")
                home-manager
                inputs.agenix.nixosModules.default
                {
                  home-manager = {
                    useGlobalPkgs = true;
                    useUserPackages = true;
                    extraSpecialArgs = {
                      configDir = ./config;
                      secrets = ./secrets;
                    };
                    sharedModules = homeModules ++ profiles ++ [
                      inputs.agenix.homeManagerModules.default
                      inputs.niri-flake.homeModules.niri
                      (import "${dir}/home.nix")
                      (import "${dir}/${name}/home.nix")
                    ];
                    users = listToAttrs (map
                      (user: {
                        name = user.name;
                        value = args @ { pkgs, ... }: removeAttrs (user.value args) [ "user" ];
                      })
                      users);
                  };
                }
              ] ++ systemModules
              ++ (map
                (user: args @ { pkgs, ... }: {
                  users.users.${user.name} = (user.value args).user;
                })
                users);
          };
        })
        (attrNames (removeAttrs (readDir dir) [ "system.nix" "home.nix" "europa" ])));
    in
    {
      overlays = mkOverlays ./overlays;
      nixosConfigurations = mkHosts ./hosts // {
        europa = inputs.nixos-raspberrypi.lib.nixosSystem {
          modules = [ ./hosts/europa/system.nix ];
        };
      };
      devShells.x86_64-linux.default = (pkgs "x86_64-linux").mkShell {
        packages = [
          inputs.agenix.packages.x86_64-linux.default
          (pkgs "x86_64-linux").age
          (pkgs "x86_64-linux").python3
        ];
      };
    };
}
