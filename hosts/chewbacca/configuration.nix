# Edit this configuration file to define what should be installed on
# your system.  Help is available in the configuration.nix(5) man page
# and in the NixOS manual (accessible by running ‘nixos-help’).

{
  config,
  lib,
  pkgs,
  inputs,
  nixpkgs-unstable,
  system,
  ...
}:
let
  apps2samsung = import ../../packages/apps2samsung.nix { inherit pkgs; };
  bambam = import ../../packages/bambam.nix { inherit pkgs; };
  unstable = import nixpkgs-unstable {
    inherit system;
    config.allowUnfree = true;
  };
  plezyShared = pkgs.symlinkJoin {
    name = "plezy-shared";
    paths = [ pkgs.plezy ];
    nativeBuildInputs = [ pkgs.makeWrapper ];
    postBuild = ''
      rm "$out/bin/plezy"
      makeWrapper "${pkgs.plezy}/bin/plezy" "$out/bin/plezy" \
        --set XDG_DATA_HOME "/var/lib/plezy" \
        --set TMPDIR "/var/lib/plezy/tmp" \
        --run "umask 0007"
    '';
  };
in

{
  imports = [
    ./hardware-configuration.nix
    inputs.chuwi-minibook.nixosModules.default
  ];

  hardware.chuwi-minibook = {
    enable = true;
    # Upstream Mutter 50.6 already includes the logical-normal panel transform fix
    # (commit ebcac7d67b35fb3cf8a9dd86a5efe35a741b90cb).
    mutter.enable = false;
    sensorProxy = {
      orientationSensor = "display";
      panelOrientation = "normal";
    };

    kernelPanelOrientation.enable = false;

    vbt = {
      enable = true;
      refreshRate = 60;
      rotation = 1;
      source = ./firmware/source-vbt.bin;
    };
  };

  # Bootloader.
  boot.loader.systemd-boot.enable = true;
  boot.loader.efi.canTouchEfiVariables = true;
  boot.kernelParams = [
    "iwlwifi.power_save=0"
    "iwlwifi.uapsd_disable=1"
  ];

  networking.hostName = "chewbacca"; # Define your hostname.

  # networking.wireless.enable = true;  # Enables wireless support via wpa_supplicant.

  # Configure network proxy if necessary
  # networking.proxy.default = "http://user:password@proxy:port/";
  # networking.proxy.noProxy = "127.0.0.1,localhost,internal.domain";

  # Enable networking
  networking.networkmanager.enable = true;
  networking.networkmanager.wifi.powersave = false;

  hardware.graphics.enable = true;

  # Upstream systemd 60-evdev.hwdb has a Chuwi MiniBook X fuzz quirk for
  # "XXXX0000:05 0911:5288 Touchpad", but on this hardware the device name
  # omits " Touchpad". Match the touchpad interface (ev=1b) and set fuzz on
  # both single-touch (00/01) and multitouch (35/36) axes so libinput enables
  # hysteresis to stop cursor dithering while holding a finger still to click.
  services.udev.extraHwdb = ''
    evdev:name:XXXX0000:05 0911:5288*:phys:*:ev:1b:dmi:*:pnMiniBookX:*
     EVDEV_ABS_00=:::8
     EVDEV_ABS_01=:::8
     EVDEV_ABS_35=:::8
     EVDEV_ABS_36=:::8
  '';

  services.xserver.enable = true;

  services.desktopManager.gnome.enable = true;

  services.displayManager.sessionPackages = [ bambam.bambam ];

  # Allow accounts with empty passwords to log in via the GDM greeter
  # (only for the gdm-password PAM service). This must be paired with
  # giving the account an empty password (done in users/bambam.nix).
  security.pam.services."gdm-password".allowNullPassword = true;

  services.desktopManager.gnome.extraGSettingsOverrides = ''
    [org.gnome.mutter]
    experimental-features=['scale-monitor-framebuffer', 'xwayland-native-scaling']
  '';

  # services.vscode-server.enable = true;

  # List packages installed in system profile. To search, run:
  # $ nix search wget
  # Provide a local package for Bambam. Nixpkgs may not ship this package
  # under the name `bambam`, so we build it from upstream here.
  #
  # IMPORTANT: you must replace the sha256 in `packages/bambam.nix` if you
  # change the `rev`. You can obtain the correct hash with:
  #
  #   nix-prefetch-git https://github.com/porridge/bambam --rev v1.4.1
  #
  # and copy the resulting "sha256" value into `packages/bambam.nix`.
  # Add bambam and cage to the system profile so commands are available.
  environment.systemPackages = (
    with pkgs;
    [
      apps2samsung
      bambam.bambam
      pkgs.cage
      pkgs.wlr-randr
      pkgs.xwayland-satellite
      iw
      usbutils
      ethtool
      msr-tools
    ]
  );

  # Restrict Plezy and its shared data directory to members of the `plezy` group
  # (excluding restricted users like `bambam`).
  users.groups.plezy.members = [
    "jon"
    "coleite"
  ];
  users.users.jon.packages = [ plezyShared ];
  users.users.coleite.packages = [ plezyShared ];

  # Shared Plezy data directory (offline downloads, database, and preferences)
  # with full read/write access for members of the `plezy` group.
  systemd.tmpfiles.rules = [
    "d /var/lib/plezy 2770 root plezy -"
    "d /var/lib/plezy/com.edde746.plezy 2770 root plezy -"
    "d /var/lib/plezy/tmp 2770 root plezy -"
    "a+ /var/lib/plezy - - - - g:plezy:rwx,d:g:plezy:rwx,o::---,d:o::---,m::rwx,d:m::rwx"
    "a+ /var/lib/plezy/com.edde746.plezy - - - - g:plezy:rwx,d:g:plezy:rwx,o::---,d:o::---,m::rwx,d:m::rwx"
    "a+ /var/lib/plezy/tmp - - - - g:plezy:rwx,d:g:plezy:rwx,o::---,d:o::---,m::rwx,d:m::rwx"
    "f /var/lib/cloudflare-warp/mdm.xml 0644 root root - <dict><key>organization</key><string>cnz</string></dict>"
  ];

  services.cloudflare-warp = {
    enable = true;
    # nixpkgs 26.05's cloudflare-warp 2026.3.846.0 URL returns 404; use unstable's
    # versioned downloads.cloudflareclient.com package instead.
    package = unstable.cloudflare-warp;
  };

  # Newer WARP releases invoke nft via this absolute path.
  systemd.services.cloudflare-warp.serviceConfig.BindReadOnlyPaths = [
    "${pkgs.nftables}/bin/nft:/usr/sbin/nft"
  ];

}
