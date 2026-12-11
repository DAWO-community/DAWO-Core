# Secure Boot + TPM2 auto-unlock (on-device runbook)

Goal: turn on Secure Boot (lanzaboote-signed boot) and TPM2 auto-unlock of the
LUKS root, so the machine boots without anyone typing a disk passphrase - the UX
win for the pilot. The passphrase stays enrolled as break-glass.

Both ship in the image as opt-in blocks, OFF by default:
- `dawo.secureboot.enable` (boot-loader block)
- `dawo.diskUnlock.tpm2.enable` (boot-tpm2-unlock block)

This is a deliberate second step because a wrong enrolment can leave a machine
unbootable. Do it ON the device, with recovery ready. Order matters: Secure Boot
first (it defines PCR 7), then TPM2 enrol against PCR 7 and PCR 15.

## Before you start (recovery)

- The LUKS passphrase is in Proton Pass (BB Open Ops). It keeps working as
  break-glass even after TPM2 enrolment.
- Have a recovery USB (the DAWO installer ISO) on hand. Worst case: boot it and
  unlock the disk with the passphrase.
- Take a backup / be ready to reinstall (pilot devices hold no real data yet).

## 1. Secure Boot (lanzaboote)

```bash
sudo sbctl create-keys                       # generate the signing keys
# set dawo.secureboot.enable = true; for this host, then:
sudo nixos-rebuild switch --flake <ref>#<host>
sudo sbctl enroll-keys --microsoft           # BIOS must be in Setup Mode first
```
Reboot, turn Secure Boot ON in firmware. Check it took:
```bash
bootctl status | grep -i 'secure boot'       # -> enabled
```

## What the default costs, so a deployment can weigh it

Secure Boot is off unless a deployment turns it on. That is deliberate: enrolling
keys is a ceremony with a lockout at the end of it when it goes wrong, and the
core has to be installable by somebody who is not going to perform one.

What it costs, said plainly: the ESP is a plain vfat partition outside the LUKS
container, so on a device with Secure Boot off the kernel and initrd are not
signed and not encrypted. Somebody with the machine in their hands for five
minutes can replace the initrd and capture the passphrase on the next boot. Disk
encryption protects a laptop that is stolen and never returned; it does not
protect one that is borrowed.

An organisation that cares about that turns Secure Boot on. One that does not
should at least know which of the two it accepted.

## Why PCR 7, and what it does not cover

The enrolment below binds the TPM key to PCR 7, which measures the Secure Boot
state and its key database. It does not measure the kernel or the initrd, which
live in PCR 4, 9 and 11.

The trade: binding to those as well would detect a swapped kernel, and it would
also break the unlock on every kernel update, since the measurement changes with
the closure. Every update would then need a re-enrolment on the device, which on
a fleet means either an operator visit or an automation that holds the disk key,
and the second one gives back what the binding was for.

So PCR 7 with Secure Boot on: the signature chain protects what is booted, and
the TPM checks that the chain itself was not turned off. Without Secure Boot,
PCR 7 measures nothing worth measuring, which is why the build refuses that
combination unless a deployment sets
`dawo.diskUnlock.tpm2.allowWithoutSecureBoot`.

## Why PCR 15 at zero

PCR 7 checks that the boot chain is the signed one. It does not check that
the volume the initrd unlocks is the real one. Someone with the laptop can
image the disk, replace the LUKS partition with one of their own under the
same label, with a passphrase they know and their own `/init`, and boot. The
new volume has no TPM2 token, so the initrd asks for a passphrase; they type
theirs, and their `/init` runs with PCR 7 unchanged and asks the TPM for the
key to the real disk.

The module stops that with `tpm2-measure-pcr=yes`: after the root volume is
unlocked, by the TPM or by a passphrase, systemd-cryptsetup extends PCR 15
with a measurement of its volume key. PCR 15 is zero at power-on and the root
is the first volume measured into it, so a key enrolled against PCR 15 at zero
is released only before any volume is unlocked. A swapped-in volume moves
PCR 15 away from zero before its `/init` runs, and the running system cannot
unseal the key either. The test `checks.tpm2-unlock-vm` boots both ways.

This needs a stage 1 without an unauthenticated shell, since a shell there
sees PCR 15 at zero; the build refuses `boot.initrd.systemd.emergencyAccess =
true` with TPM2 unlock on.

## 2. TPM2 auto-unlock (PCR 7 = Secure Boot state, PCR 15 at zero)

```bash
# set dawo.diskUnlock.tpm2.enable = true; for this host, then:
sudo nixos-rebuild switch --flake <ref>#<host>
# enrol the LUKS key into the TPM, bound to PCR 7 and to PCR 15 at zero:
sudo systemd-cryptenroll --tpm2-device=auto \
  --tpm2-pcrs=7+15:sha256=0000000000000000000000000000000000000000000000000000000000000000 \
  /dev/disk/by-partlabel/disk-main-luks
```
Reboot: the disk should unlock from the TPM, no passphrase prompt.

## Verify

- Reboot and confirm no passphrase is asked.
- `dawo-proof` shows Secure Boot active.
- The passphrase still works if you do ask for it (break-glass).

## If it goes wrong

- TPM2 unlock failing falls back to the passphrase prompt automatically (e.g.
  after a firmware update changes PCR 7) - just type it, then re-enrol. This
  enrols anew and wipes the old TPM2 slot:
  `sudo systemd-cryptenroll --tpm2-device=auto --tpm2-pcrs=7+15:sha256=<64 zeros> --wipe-slot=tpm2 /dev/disk/by-partlabel/disk-main-luks`.
- A device enrolled against PCR 7 alone keeps unlocking, without the PCR 15
  protection, until it is re-enrolled with the same command (it asks for the
  passphrase once).
- Cannot boot at all: boot the recovery USB, `cryptsetup open` with the
  passphrase, fix the config, rebuild.
- To undo TPM2: `sudo systemd-cryptenroll --wipe-slot=tpm2 /dev/...` and set
  `dawo.diskUnlock.tpm2.enable = false;`.

## Remote / fleet method (proven on HP ProBook 4 G1i, 2026-06-24)

The whole ceremony can be driven remotely except the firmware steps. Push the
rebuilds as a **trusted-user** (the `deploy` user), or the target rejects the
unsigned, locally-built closure ("lacks a signature by a trusted key"):

```
# 1. on the device: create the sbctl keys (sbctl ships only once SB is enabled,
#    so bootstrap it):  sudo nix run nixpkgs#sbctl -- create-keys
# 2. from the operator: switch to the Secure-Boot host variant (signs the UKIs):
nixos-rebuild switch --flake .#<host>-sb --target-host deploy@<ip> --use-remote-sudo --fast
# 3. firmware in Setup Mode (see vendor note), then on the device:
sudo sbctl enroll-keys --microsoft
# 4. TPM2: enrol the LUKS key bound to PCR 7 and PCR 15 at zero (passphrase
#    stays as slot 0):
sudo systemd-cryptenroll --tpm2-device=auto \
  --tpm2-pcrs=7+15:sha256=0000000000000000000000000000000000000000000000000000000000000000 \
  --unlock-key-file=<(printf %s '<passphrase>') /dev/disk/by-partlabel/disk-main-luks
# 5. reboot -> signed boot enforced + disk unlocks from the TPM, no passphrase.
```

Notes:
- Setup Mode on some vendors is locked (e.g. HP Sure Start "Secure Boot Keys
  Protection"); the BIOS specifics live in the consumer overlay runbook
  (Zaanstad: docs/hp-secureboot-bios.md).
- The enrolled TPM2 slot commits after the next reboot (sbctl status may still
  show "Setup Mode" immediately after enroll-keys; it flips on reboot).
- After a TPM unlock the network/sshd can take a minute; "no route to host" while
  polling is not a failed unlock — check the screen (no LUKS prompt = success).
- PCR 7 binding proved stable across generations on the ProBook 4 G1i.

## HP Sure Start: getting into Setup Mode (EliteBook 835 G8, 2026-11-29)

HP protects the Secure Boot keys, so `sbctl enroll-keys` refuses while
`SetupMode` is 0. In the BIOS (F10), under Security → Secure Boot
Configuration:

1. turn off **Secure Boot Keys Protection** (HP Sure Start);
2. choose **Clear Secure Boot keys**; at the next boot HP asks for a
   four-digit code shown on screen;
3. check from Linux that the firmware is in Setup Mode before enrolling:
   `sbctl status`, or the last byte of
   `/sys/firmware/efi/efivars/SetupMode-*` is 1;
4. `sudo sbctl enroll-keys --microsoft`, then turn Secure Boot on.

## FIDO2 instead of the TPM

TPM2 unlock is convenience: a stolen laptop boots to its login screen
without anyone typing anything, and the disk is as safe as that login
screen. A FIDO2 key (a YubiKey) in a LUKS slot asks for the key and its
PIN at boot instead: possession and knowledge, before anything is
decrypted. On the test laptop it was quick enough that the TPM slot was
removed again.

Enrol each key (keep the passphrase in slot 0 as break-glass):

```
sudo systemd-cryptenroll --fido2-device=/dev/hidraw<N> \
  --fido2-with-client-pin=yes /dev/disk/by-partlabel/disk-main-luks
```

and let the initrd use it:

```nix
boot.initrd.systemd.fido2.enable = true;
boot.initrd.luks.devices.crypted-main.crypttabExtraOpts = [ "fido2-device=auto" ];
```

Notes:
- With `pcscd` running, libfido2 sees each YubiKey twice (over hidraw and
  over PC/SC) and `--fido2-device=auto` stops with "More than one FIDO
  device found". Give the hidraw path (`systemd-cryptenroll
  --fido2-device=list` shows it).
- Enrol a second key for every user, or a lost key means the passphrase.
- FIDO2 does not need Secure Boot to be safe, unlike TPM2 unlock (PCR 7);
  Secure Boot still protects the boot chain itself.
- A core option for this (`dawo.diskUnlock.fido2`) is on the roadmap.
