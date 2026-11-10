{
  config,
  ...
}:
{
  flake.modules.nixos.profiles-dawo-generic =
    { lib, ... }:
    {
      # Auto-update on by default; a workplace overrides repoUrl to its overlay.
      dawo.autoUpdate.enable = lib.mkDefault true;

      # Dutch desktop, Dutch conventions, every offered language generated so a
      # user can switch without a rebuild. An overlay abroad changes the two
      # options rather than the module.
      dawo.localization.enable = lib.mkDefault true;

      imports = with config.flake.modules.nixos; [

        # Hardware baseline (firmware/fwupd/bluetooth/initrd-systemd/platform);
        # a host adds its model module (nixos-hardware) or nixos-facter on top.
        hardware-dawo-base

        # DisplayLink docks (opt-in, off). Imported so the option exists on
        # every host; a device with such a dock sets dawo.displaylink.enable
        # and must have the non-redistributable blob available to build.
        hardware-displaylink

        # TPM2 LUKS auto-unlock (opt-in, off; enable per device after the
        # on-device enroll - removes the boot passphrase prompt, see
        # docs/secureboot-tpm.md). Secure Boot itself is the boot-loader block.
        boot-tpm2-unlock
        boot-fido2-unlock

        # Hardening (mandatory-core tier; opt-in blocks enabled per workplace)
        profiles-dawo-core

        # Desktop (DE-agnostic: blocks are gated, a host enables exactly one of
        # dawo.desktop.plasma.enable / dawo.desktop.gnome.enable; desktop-select
        # asserts the choice)
        desktop-plasma
        desktop-gnome
        desktop-sddm-bzk
        desktop-select

        # Environment
        environment-dawo-vars
        environment-dawo-pkgs
        environment-fonts
        environment-dawo-version

        # Apps - opt-in sets (off by default; a host/overlay enables what it wants)
        apps-sets

        # Tools - opt-in ops/support diagnostics (off by default)
        tools-diagnostics

        # Localization
        localization-languages

        # Networking
        networking-client

        # NixOS
        nixos-nix-settings
        nixos-secrets
        nixos-system

        # Programs
        programs-git
        programs-zsh
        programs-chromium
        programs-firefox

        # Services
        services-audio
        services-auto-update
        services-update-status
        services-identity
        services-sextant
        services-flatpak
        services-printing
        services-scanning
        services-tailscale

        # Users
        users-basics
        users-dawo
        users-deploy
      ];
    };
}
