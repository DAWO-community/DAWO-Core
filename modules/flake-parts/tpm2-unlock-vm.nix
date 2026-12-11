{ config, ... }:
{
  # TPM2 unlock of a LUKS root in a VM with a software TPM, after nixpkgs'
  # systemd-initrd-luks-tpm2 test. Evaluation shows the crypttab options;
  # only booting shows that a key enrolled against PCR 15 at zero still
  # unlocks the root, and that nothing after an unlock can unseal it again,
  # whether that unlock used the TPM or a passphrase. The second is what a
  # root volume swapped in with a known passphrase does: its /init runs with
  # PCR 7 unchanged and asks the TPM for the real key.
  #
  # The crypttab options and kernel parameters are the ones dawo-t495s gets
  # with dawo.diskUnlock.tpm2.enable, since the test VM's own LUKS devices
  # are overridden. No Secure Boot in the VM, hence allowWithoutSecureBoot:
  # PCR 7 only has to read the same on every boot here. Needs KVM.
  perSystem =
    { pkgs, lib, ... }:
    let
      host = config.flake.nixosConfigurations.dawo-t495s;
      withTpm2 =
        (host.extendModules {
          modules = [
            {
              dawo.diskUnlock.tpm2 = {
                enable = true;
                allowWithoutSecureBoot = true;
              };
            }
          ];
        }).config;
      crypttabOpts = withTpm2.boot.initrd.luks.devices.crypted-main.crypttabExtraOpts;
      kernelParams = lib.subtractLists host.config.boot.kernelParams withTpm2.boot.kernelParams;
    in
    {
      checks.tpm2-unlock-vm = pkgs.testers.runNixOSTest {
        name = "tpm2-unlock";
        nodes.machine = {
          virtualisation = {
            emptyDiskImages = [ 512 ];
            useBootLoader = true;
            # Booting off the encrypted disk needs the store from the host.
            mountHostNixStore = true;
            # Only OVMFFull measures into the TPM.
            efi.OVMF = pkgs.OVMFFull;
            useEFIBoot = true;
            tpm.enable = true;
          };
          boot.loader.systemd-boot.enable = true;
          boot.initrd.availableKernelModules = [ "tpm_tis" ];
          boot.kernelParams = kernelParams;
          environment.systemPackages = [ pkgs.cryptsetup ];

          specialisation.boot-luks.configuration = {
            boot.initrd.luks.devices = lib.mkVMOverride {
              cryptroot = {
                device = "/dev/vdb";
                crypttabExtraOpts = crypttabOpts;
              };
            };
            virtualisation.rootDevice = "/dev/mapper/cryptroot";
          };
        };
        testScript =
          { nodes, ... }:
          let
            boot-luks = nodes.machine.specialisation.boot-luks.configuration.system.build.toplevel;
            zero = lib.concatStrings (lib.replicate 64 "0");
          in
          ''
            # Unseals the TPM2 token of a LUKS header without unlocking any
            # volume, by adding a recovery key to a copy of the header.
            def unseals(header):
                return machine.execute(
                    f"loop=$(losetup --find --show {header}) && "
                    "systemd-cryptenroll --unlock-tpm2-device=auto --recovery-key $loop; "
                    "rc=$?; losetup -d $loop; exit $rc"
                )[0] == 0

            machine.wait_for_unit("multi-user.target")

            with subtest("a disk enrolled the way the docs say, against PCR 7 and PCR 15 at zero"):
                machine.succeed(
                    "echo -n supersecret | cryptsetup luksFormat -q --iter-time=1 /dev/vdb -",
                    "PASSWORD=supersecret systemd-cryptenroll --tpm2-device=auto"
                    " --tpm2-pcrs=7+15:sha256=${zero} /dev/vdb",
                    "cryptsetup luksHeaderBackup /dev/vdb --header-backup-file /tmp/header.img",
                    "echo -n supersecret | cryptsetup luksOpen -q /dev/vdb cryptroot",
                    "mkfs.ext4 -q /dev/mapper/cryptroot",
                    "mkdir -p /mnt",
                    "mount /dev/mapper/cryptroot /mnt",
                    "cp /tmp/header.img /mnt/header.img",
                    "umount /mnt",
                    "cryptsetup close cryptroot",
                )

            with subtest("the token unseals while no volume has been measured"):
                assert unseals("/tmp/header.img")

            machine.succeed("${boot-luks}/bin/switch-to-configuration boot", "sync")
            machine.crash()

            with subtest("the TPM unlocks the root without a passphrase"):
                machine.wait_for_unit("multi-user.target")
                assert "/dev/mapper/cryptroot on / type ext4" in machine.succeed("mount")

            with subtest("after a TPM unlock, the running system cannot unseal the token"):
                assert not unseals("/header.img")

            # Without a TPM2 token the initrd asks for the passphrase, which
            # is the path a swapped-in volume takes.
            machine.succeed("systemd-cryptenroll --wipe-slot=tpm2 /dev/vdb", "sync")
            machine.crash()

            with subtest("after a passphrase unlock, the booted system cannot unseal the token"):
                machine.start()
                machine.wait_for_console_text("Please enter passphrase for disk cryptroot")
                machine.send_console("supersecret\n")
                machine.wait_for_unit("multi-user.target")
                assert "/dev/mapper/cryptroot on / type ext4" in machine.succeed("mount")
                assert not unseals("/header.img")
          '';
      };
    };
}
