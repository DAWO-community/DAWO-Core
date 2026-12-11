{
  # Generic hardware baseline for every DAWO laptop - the bits that were
  # duplicated across the per-model modules. A model module adds only its
  # specifics (a nixos-hardware profile, CPU microcode, model initrd modules);
  # an unknown fleet model can rely on this base + nixos-facter instead of a
  # hand-written module. See hardware.md for the pick/look-up/make convention.
  flake.modules.nixos.hardware-dawo-base =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    {
      nixpkgs.hostPlatform = lib.mkDefault "x86_64-linux";

      # Firmware: redistributable blobs + vendor firmware updates (fwupd).
      hardware.enableRedistributableFirmware = lib.mkDefault true;
      services.fwupd.enable = lib.mkDefault true;

      hardware.bluetooth = {
        enable = lib.mkDefault true;
        powerOnBoot = lib.mkDefault false;
      };

      # Bluetooth LE keyboards and mice (HID over GATT) become input devices
      # through uhid: BlueZ hands the HID reports to the kernel via /dev/uhid.
      # Without it they pair, connect and report their battery, and never type
      # or move. Loaded at boot rather than left to the static device node, so
      # it does not depend on kmod-static-nodes having run, and a user cannot
      # load it later: that needs root.
      boot.kernelModules = lib.mkIf config.hardware.bluetooth.enable [ "uhid" ];

      # The line above is not enough on its own. On a field laptop (2026-12-11)
      # systemd-modules-load loaded nothing from modules-load.d at boot, uhid
      # included, without an error, and bluetoothd logged "input-hog profile
      # accept failed" for both devices. It only came after a switch restarted
      # modules-load. So load it ourselves, right before bluetoothd. A unit of
      # its own, because bluetooth.service is sandboxed without
      # CAP_SYS_MODULE.
      systemd.services.dawo-uhid = lib.mkIf config.hardware.bluetooth.enable {
        description = "Load uhid for Bluetooth LE keyboards and mice";
        # multi-user.target as well: a switch does not start a new unit that
        # is only wanted by a service that is already running.
        wantedBy = [
          "bluetooth.service"
          "multi-user.target"
        ];
        before = [ "bluetooth.service" ];
        serviceConfig = {
          Type = "oneshot";
          RemainAfterExit = true;
          ExecStart = "${pkgs.kmod}/bin/modprobe uhid";
        };
      };

      # NTFS read/write for USB sticks/disks formatted on Windows.
      boot.supportedFilesystems = [ "ntfs" ];

      # zram: compressed RAM swap - better low-memory behaviour than leaning on
      # the disk swapfile alone.
      zramSwap.enable = lib.mkDefault true;
    };
}
