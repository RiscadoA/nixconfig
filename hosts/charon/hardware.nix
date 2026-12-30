{ config, lib, pkgs, modulesPath, ... }:
{
  imports =
    [
      (modulesPath + "/installer/scan/not-detected.nix")
      # Lets us build a flashable card (config.system.build.sdImage). Also
      # defines the root filesystem and grows it on first boot.
      (modulesPath + "/installer/sd-card/sd-image-aarch64.nix")
    ];

  boot.initrd.availableKernelModules = [ "usbhid" ];
  boot.initrd.kernelModules = [ ];
  boot.kernelModules = [ ];
  boot.extraModulePackages = [ ];

  swapDevices = [ ];

  # The SD image's base profile pulls in ZFS, which charon doesn't use.
  boot.supportedFilesystems.zfs = lib.mkForce false;

  networking.useDHCP = lib.mkDefault true;

  nixpkgs.hostPlatform = lib.mkDefault "aarch64-linux";
  powerManagement.cpuFreqGovernor = lib.mkDefault "ondemand";
}
