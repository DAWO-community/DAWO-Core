{
  # FIDO2 unlock of the LUKS root - opt-in, default off.
  #
  # dawo.diskUnlock.fido2.enable = true: systemd-stage-1 asks for an enrolled
  # FIDO2 key (a YubiKey) and its PIN at boot instead of the passphrase. That
  # is possession and knowledge before anything is decrypted, where TPM2
  # unlock is convenience: a stolen laptop boots to its login screen.
  #
  # Like TPM2, this only enables the unlock path. Each key is enrolled once on
  # the device with systemd-cryptenroll, and the passphrase keyslot stays as
  # break-glass; without an enrolled key the passphrase prompt comes as before.
  # It does not need Secure Boot to be safe: the key does not depend on what
  # booted. On-device steps: docs/secureboot-tpm.md.
  flake.modules.nixos.boot-fido2-unlock =
    {
      config,
      lib,
      ...
    }:
    let
      cfg = config.dawo.diskUnlock.fido2;
    in
    {
      options.dawo.diskUnlock.fido2 = {
        enable = lib.mkEnableOption ''
          FIDO2 unlock of the LUKS root: an enrolled key (a YubiKey) and its PIN
          at boot; passphrase kept as break-glass. Requires a one-time on-device
          systemd-cryptenroll per key first (see docs/secureboot-tpm.md)'';

        device = lib.mkOption {
          type = lib.types.str;
          default = "crypted-main";
          description = "LUKS mapper name. The disko single-nvme-luks layout uses crypted-main.";
        };
      };

      config = lib.mkIf cfg.enable {
        # systemd in stage-1 talks to the key; its fido2 support adds libfido2
        # to the initrd.
        boot.initrd.systemd.enable = true;
        boot.initrd.systemd.fido2.enable = true;
        # Ask for an enrolled FIDO2 key for this volume. With TPM2 unlock on as
        # well, both options are set and systemd-cryptsetup tries the tokens it
        # finds enrolled.
        boot.initrd.luks.devices.${cfg.device}.crypttabExtraOpts = [ "fido2-device=auto" ];
      };
    };
}
