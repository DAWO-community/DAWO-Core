# Changelog

## 0.5.0

sshd is now optional while the SSH hardening stays mandatory, TPM2 disk unlock
is bound to the real root volume, and Bluetooth LE input, Plasma layouts,
directory login and Wi-Fi at the login screen work as people expect.

Breaking:

- feat(ssh)!: the SSH hardening moved from `dawo.ssh` to `dawo.sshBaseline`,
  forced on like the other baseline blocks. `dawo.ssh.enable` now only turns
  sshd on or off: on by default, a host may set it to `false`, and the
  hardening applies either way (`dawo-verify` passes the SSH rules with sshd
  off). `dawo.ssh.options.maxAuthTries` is now
  `dawo.sshBaseline.options.maxAuthTries`; the old name still works, with a
  warning, until fleets and consoles have moved. agenix moved to its own
  `nixos-secrets` module, which generates host keys without sshd #195 #274
- fix(boot): TPM2 unlock refuses `boot.initrd.systemd.emergencyAccess = true`,
  because an unauthenticated stage 1 shell could unseal the disk key (see
  Security). A hashed password is still allowed
- fix(auto-update): under Secure Boot (lanzaboote), comin's deployments got
  no boot entry, so a reboot went back to the last manual `nixos-rebuild` and
  kernel updates never booted. comin now sets the system profile and runs
  `switch-to-configuration boot` after a deployment. Devices that already have
  Secure Boot on need one `nixos-rebuild boot`, or two deployments without a
  reboot in between, before this takes effect

Security:

- fix(boot): with `dawo.diskUnlock.tpm2.enable`, the TPM released the disk
  key to whatever the initrd booted into as long as PCR 7 matched, so a root
  volume swapped in under the same label could unseal the real key. The root
  volume now measures its key into PCR 15 after every unlock, and the key is
  enrolled against PCR 15 at zero, so it is released only before any volume is
  unlocked. `checks.tpm2-unlock-vm` tests this with a software TPM. Devices
  enrolled against PCR 7 alone keep unlocking without this protection until
  they are re-enrolled (docs/secureboot-tpm.md)

New:

- feat(localization): `dawo.localization.options.keyboardLayout` (default
  `"us"`) and `keyboardVariant` (default `""`, so existing devices do not
  change). `"intl"` gives US international with dead keys, as Dutch users know
  it from Windows. Applies to the login screens, Plasma and GNOME as a default
  a user can change; the text console and disk passphrase prompt keep the
  plain layout #275
- feat(flatpak): `dawo.flatpak.userInstalls` lets users install Flatpaks from
  Flathub into their own installation, in Discover or with
  `flatpak install --user`, without an administrator. The system installation
  is still exactly `services.flatpak.packages`, and its Flathub remote is
  dropped by default. Off by default: what users install is outside
  `flake.lock` #273
- feat(users): `dawo.bootstrapUser.enforcePassword` resets the break-glass
  account to `initialHashedPassword` at every activation when it differs, so
  a password kept in a vault no longer drifts with `mutableUsers`. Requires
  `initialHashedPassword`; off by default #278

Other changes:

- fix(bluetooth): `uhid` is loaded by a `dawo-uhid` service before
  `bluetoothd`, also on a switch, so Bluetooth LE keyboards and mice type and
  move instead of only pairing #271
- fix(plasma): a user's panel, pinned launchers, widgets and theme survive a
  reboot. Plasma files are cleaned once per layout epoch instead of at every
  boot; bump `layoutEpoch` to reset everyone once. The cleanup no longer fails
  on a first boot without homes #272 #209
- fix(polkit): the active local session may save Wi-Fi networks as system
  connections, so a network a user adds is also there at the login screen. A
  remote or inactive session still needs an administrator #213
- fix(sddm): with `dawo.identity.enable`, local accounts (including `dawo`)
  are hidden, so SDDM opens on the user name field with the last user filled
  in. `dawo` still logs in by typing its name #277
- fix(identity): directory users whose `loginShell` is `/bin/sh` (the FreeIPA
  default) get bash instead of bash's POSIX mode #276
- fix(maid): `maid-activation` waits up to 60 s for a directory user to
  resolve, so a switch that restarts sssd no longer fails and makes comin keep
  the old generation #279
- chore(deps): flake inputs updated 2026-12-11

## 0.4.0

DAWO now builds on NixOS 26.11 (Zokor), and `dawo-verify` no longer reports
the SSH rules as failing on hosts that pass them.

New:

- feat: nixpkgs follows the `nixos-26.11` channel instead of `nixos-26.05`.
  Hosts get the 26.11 package set and module defaults on their next update

Other changes:

- fix(hardening): the SSH rules in `dawo-verify` match `sshd -T` output
  case-insensitively. `sshd -T` prints keywords in camel case
  (`PermitRootLogin no`), so the lowercase patterns reported FAIL on correctly
  configured hosts, and `dawo_verify_ok` was 0 on every one of them #251
- fix(boot): no longer set `boot.initrd.systemd.enable` (in `dawo-base` and
  FIDO2 unlock) or `boot.initrd.verbose`, which warn on 26.11. systemd is the
  only stage 1 there, so FIDO2 and TPM2 unlock work as before
- fix(hardening): the `/tmp` tmpfs is mounted before `systemd-tmpfiles-setup`.
  On 26.11 `tmp.mount` came later and hid `/tmp/.X11-unix`: GNOME Shell
  aborted at login ("Wrong ownership for directory /tmp/.X11-unix") and
  Plasma's X11 helpers crashed in a loop
- fix(identity): smart card login works again on 26.11. GNOME's login screen
  is smart-card-only: key in, PIN, and the user comes from the certificate
  (GNOME 51 takes the user from the card only when it is the one mechanism).
  The lock screen and a TTY keep the password. SSSD's
  `pam_p11_allowed_services` names the GDM services, each with a `+`
- fix(version): the release is read from a changelog heading with or without
  a title, so 0.4.0 no longer reports itself as 0.3.0

## 0.3.1

Fixes from the 0.3.0 hardware test, two opt-ins for YubiKey users, and every
flake input now fetched from code.overheid.nl.

Security:

- fix(auto-update): comin's gRPC socket, which has no authentication, is
  limited to `wheel` (mode 0770). Before, any account could suspend updates,
  and the suspend survived a reboot while the device looked healthy. The group
  is `dawo.autoUpdate.socketGroup`. `dawo-update-status` now reads the socket
  comin actually uses #230 #231

New:

- feat(boot): `dawo.diskUnlock.fido2.enable` unlocks the disk with an enrolled
  FIDO2 key (YubiKey) and its PIN at boot, without depending on Secure Boot.
  Off by default; enrol each key with `systemd-cryptenroll`, the passphrase
  stays as break-glass. Can be combined with TPM2 unlock #217 #228
- feat(identity): `dawo.identity.smartcard.authenticator` installs the Yubico
  Authenticator (from nixpkgs, not the Flatpak) so people can manage their own
  key. Off by default, needs `smartcard.enable` #219 #227

Other changes:

- feat: all flake inputs are fetched from mirrors on code.overheid.nl, and
  nixpkgs from channels.nixos.org, instead of GitHub and Codeberg. Flake
  inputs updated 2026-12-07 #91 #257
- fix(gnome): Epiphany is left out (it reads none of the browser policies, so
  no SSO), and Firefox opens web links #211 #225
- fix(firefox): the Plasma Integration add-on is installed on Plasma only,
  not on GNOME #210 #225
- fix(services): `dawo.identity` writes its browser policies for Vivaldi as
  well (`/etc/vivaldi/policies`), so Kerberos SSO works there as in Brave #226
  #233
- fix(hardening): `dawo-verify` has `sysctl`, `sshd`, `usbguard` and `mount`
  on its PATH; kernel and SSH rules failed when run as the unit #240 #241
- fix(update-status): `dawo-update-status` speaks English by default and Dutch
  when `LC_ALL`, `LC_MESSAGES` or `LANG` starts with `nl` #222 #232
- fix(networking): `networking.networkmanager.dns` is a default, so a host can
  set its own (for example `"none"`) without `lib.mkForce` #248 #249
- fix(boot): `boot.initrd.systemd.enable` is no longer set; it restated the
  26.05 default and does not exist on 26.11. No change in behaviour #253 #254

## 0.3.0 - tested on hardware

Tested on an HP EliteBook 835 G8 on 2026-11-29, on KDE Plasma and on GNOME,
against FreeIPA with a YubiKey. What works on which desktop:
`docs/desktop-choice.md`.

Breaking:

- fix(deploy): deploy-rs verifies host keys. A deploy to a device whose key
  is not in the operator's `known_hosts` stops with `Host key verification
  failed`. Add the key deliberately: scan it (`ssh-keyscan -t ed25519
  <host>`), compare its fingerprint with `ssh-keygen -lf
  /etc/ssh/ssh_host_ed25519_key.pub` read off the device itself, and only
  then append it to `known_hosts` (docs/deploy.md) #103 #125
- fix(disko): the install-time LUKS passphrase moves from `/tmp/secret.key`
  to `/run/dawo-luks.key` (option `dawo.disk.luks.passwordFile`). Imaging
  scripts must write it there, for nixos-anywhere with
  `--disk-encryption-keys /run/dawo-luks.key <file>`. The offline stick
  follows the option by itself #112 #148
- fix(boot): TPM2 unlock without Secure Boot is refused at build time. Turn on
  `dawo.secureboot.enable`, or set
  `dawo.diskUnlock.tpm2.allowWithoutSecureBoot` on a bench machine #111 #147
- fix(plasma): KDE Connect is off by default; set
  `dawo.desktop.plasma.kdeconnect.enable` to get it back. Its BlueZ policy no
  longer lets the users group own `org.bluez` #105 #127
- feat(flatpak): Flatpak no longer updates its applications by itself. A
  deployment that declares Flatpak applications in `services.flatpak.packages`
  sets `dawo.flatpak.autoUpdate`, or they stay at their installed version.
  `dawo.flatpak.enable` turns the block off #116 #144
- feat(hardening): flashing firmware asks for an administrator (rule
  `polkit-firmware-needs-admin`). Mounting removable media stays with the
  active local user #115 #146
- feat(localization): `dawo.localization` replaces `localization-nl_nl` and
  `localization-en_nl`; import `localization-languages`. The defaults
  reproduce the Dutch behaviour; the legacy `nl_NL/ISO-8859-1` locale is no
  longer generated. `time.timeZone` is now null: the user sets the zone
  (`userTimeZone = false` pins it as before) #56 #131

Security:

- fix(hardening): the lockout applies the policy in
  /etc/security/faillock.conf. pam_faillock looked for it in the Nix store,
  so devices locked after three failures whatever
  `dawo.pam.lockout.attempts` said #178 #179
- fix(hardening): the lockout covers polkit and the Plasma screen locker, no
  longer counts a good SDDM or GDM login as a failure, places its rules
  relative to the stack (SSSD), and su's own faillock no longer bypasses it.
  Overlays that list `sddm` or `gdm-password` in `dawo.pam.lockout.services`
  should drop them #178 #179
- fix(deploy): magic rollback is on; a device that cannot be reached after
  activation rolls back by itself #103 #125
- fix(hardening): auditd runs with real rules (`audit-privileged-actions` at
  the hardened level): account changes, commands run as root by a user,
  kernel module loads #109 #165

New:

- feat(services): `dawo.identity`, opt-in directory login through SSSD, with
  Kerberos SSO in the browser, smart-card (YubiKey PIV) login with the PIN on
  both desktops, and FreeIPA support (FAST, PKINIT). Recipe:
  `docs/freeipa.md` #201 #202
- feat(localization): users change the desktop language and the time zone in
  Settings, by hand or automatically; on GNOME the chosen language now applies.
  Both are on by default; `userLanguage = false` or `userTimeZone = false` pins
  them #56 #131
- feat(services): `dawo.tailscale`, an opt-in Tailscale client for a named
  coordination server (usually Headscale), upstream logging off #205 #206
- feat(services): `dawo.sextant`, an opt-in Sextant agent: join a Core laptop
  to a Sextant console with a code and have it taken over in place. Adds the
  `sextant` flake input; fleets should set
  `inputs.dawo.inputs.sextant.follows = "sextant"` #203 #204

Other changes:

- fix(users): the deploy account has a shell again (nologin since 0.1.1) #125
- fix(disko): the offline installer's umask no longer leaks into the
  installed system (`/nix` was 0700, black screen after LUKS) #148
- docs: choosing a desktop, FreeIPA recipe, provisioning (Sextant or the
  offline stick; the inspoelstraat runbook moved to the wiki), FIDO2 disk
  unlock, comparison with RHEL image mode, pitfalls, roadmap #207 #208 #221

## 0.2.0

Breaking:

Due to #175, all downsteams should change their dawo inputs from `inputs` to `inputs.<dawo-input-name>.inputs`. (Example [here](https://forge.realiz-it.nl/Realiz-IT/DAWO-Realiz-IT/commit/cd3bb2cdca92db100e238fbd1ab6c3cd6e48b9db)). And only import DAWO-Core as input in their `flake.nix` file.

Other changes:

- fix(firefox): pin Plasma Integration XPI #166 #168
- docs(contributing): how to run in a QEMU VM #176 #184

## 0.1.3 - security scan, first round

The first half of the security scan of 3 September, plus what it took to make
main evaluate again. Issues #95 to #158. Everything that changes what a
consumer has to do waits for 0.2.0.

Security:

- fix(users): the deploy credential is out of the repository, sudo for the
  deploy account is scoped to deploy-rs's activation command, and the reason
  it stays a trusted user is written down (#102, #124)
- fix(users): `dawo.bootstrapUser.initialHashedPassword` takes a hash the
  deployment owns; the documented default still works and warns at every
  build (#104, #126)
- feat(hardening): account lockout (five attempts, ten minutes) and password
  quality (twelve characters, two classes) on every host. FIDO2 is wired but
  off (#108, #141)
- feat(hardening): the screen locks after five minutes on both desktops (#106,
  #145), and USB device control is opt-in at the hardened level rather than
  claimed as mandatory (#149)
- feat(hardening): `dawo.hardening` selects security controls per rule instead
  of per block: an ordered level (baseline, hardened, strict), a compliance
  selection that cuts across it, and a switch per rule that wins over both. The
  register also produces `dawo-verify`, which says on the device whether each
  enabled rule holds and why each disabled one is off (#110, #137). The first seven
  rules carry checks only; configuration moves over one subject at a time.
- fix(systemd): the two units this repository defines run with a read-only
  system and only the capabilities they use (#113, #139)
- docs: the mandatory tier lists the three blocks it delivers, not five (#109,
  #150)

Fixes:

- fix(maid): kconfig-declarative is pinned in our own lock; main did not
  evaluate while its upstream URL returned 404 (#97, #98)
- fix(flake): the flake declares its systems, so `nix develop` works (#134,
  #156)
- feat(auto-update): comin takes a credential, so a private overlay updates
  (#95, #99)
- fix(hardware): DisplayLink starts its manager and loads evdi under Wayland,
  not only under X11 (#96, #100)
- feat(update): `dawo-update-status` on every device - service state, last
  poll, last generation and whether a reboot is pending, without sudo. Reads
  comin's own socket where it answers and systemd plus the system profile
  where it does not, so it still reports on a device whose update loop is
  what broke. Desktop notifications are available opt-in through
  `dawo.autoUpdate.desktopNotifications.enable` (#133, #135).
- fix(plasma): the wallet unlocks at the graphical login (#107, #143)
- refactor(maid): the Plasma panel is generated, and GNOME hosts no longer carry
  it (#154)
- fix(version): the release a device reports is read from the newest heading
  in this file. It was a literal, and 0.1.3 shipped saying 0.1.2
- fix(meta): `flake.meta.uri` points at this repository, not a personal fork
  (#152)

CI and upkeep:

- feat(ci): `nix flake check` and an eval of every host on every push (#101,
  #128), and an SBOM per host with a vulnerability report on main (#151, #158).
  The report step itself ran with a flag vulnxscan does not have and failed on
  every run until the fix in this release
- chore(ci): the tree is formatted and linted with treefmt, statix and deadnix
  (#140)
- chore(deps): all inputs updated, nix-maid followed to Codeberg, and two more
  inputs follow our nixpkgs (#63, #129, #138)
- docs: a handbook (#130), three ADRs (#132), and the traps that cost hours
  this round (#155)
- chore(git): union merges for CHANGELOG.md and architecture.md (#157)

## 0.1.2 - the move, and the vulnerability backlog

First release from Codeberg. Issues #55 to #80.

- chore(migration): the fleet and the docs point at Codeberg (#80). Devices
  imaged before the move, with no explicit repoUrl, must be repointed by hand
  once - the fix cannot reach them from the address it replaces.
- feat(printing): `drivers` names a set (`open` / `broad`) instead of taking a
  package list, discovery is separable, and the printer GUI is installed only
  where the desktop lacks one (#76)
- chore(deps): all fifteen flake inputs updated; openssl 3.6.3, expat 2.8.2,
  python 3.13.14, and 7.1.7 on the hosts that follow the latest kernel
  (#62, #71, #72, #74)
- feat(firefox): hunspell spell check dictionaries, and `dawo.firefox.dictionaries`
  to choose which of the eleven a device carries - 26 MB for all of them, 3.0 MB
  for two (#55)

Three vulnerability findings were closed as not applicable rather than fixed,
each with the evidence on the issue: ejs (#67) and simple-git (#69) are not in
the closure at all, and the ffmpeg finding (#73) matched an NVD range of the
form *before 8.1* against `ffmpeg_7` 7.1.5, which already carries the fix
backported to 7.1.4. That shape of finding over-reports against maintained
stable branches and needs a check against the distribution trackers before it
becomes an issue.

## 0.1.1 - audit fixes

Fixes from the first real use of 0.1.0. Issues #35 to #44.

- feat(audio): PipeWire in the core baseline - GNOME hosts had no sound (#35)
- feat(fonts): Noto Color Emoji - tofu boxes in chat and on the web (#36)
- feat(scanning): SANE in the core baseline (#37)
- feat(printing): opt-in CUPS + mDNS printing block (#38)
- fix(update): system.autoUpgrade off; comin is the single update source (#39)
- feat(hardware): NTFS support and zram swap in the base (#40)
- fix(ssh): key-only auth fleet-wide, password login disabled (#41)
- chore(deps): drop 10 dead flake inputs, 25 -> 15 (#42)
- test(checks): coverage gate on the workplace baseline (#43)
- feat(plasma): Tokodon behind dawo.desktop.plasma.socialClient (#44)

Also: a zero-external-dependencies sovereignty plan, an imaging runbook in
docs/, and two flake.lock bumps.

## 0.1.0 - pilot baseline

First tagged DAWO release: the baseline image for the first pilot.

- Lean core with opt-in apps, shell and browser; pilot hosts enable office,
  comms, creative and media so they are productive out of the box.
- Reproducible network install proven on real hardware (ThinkPad T495s and HP
  EliteBook 850 G7).
- Per-model hardware support: a generic baseline plus per-model modules, or
  nixos-facter for unknown models (see modules/hardware/hardware.md).
- Disk encryption (LUKS via disko); GNOME or KDE Plasma, one per host.
- On-device proof: dawo-proof reports the release (0.1.0) next to the exact
  flake revision, so support can read off both per device.

Earlier 0.1.x numbers were never tagged, so the first real release starts at
0.1.0.
