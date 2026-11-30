# Choosing a desktop: KDE Plasma or GNOME

DAWO-Core ships both (`dawo.desktop.plasma.enable`, `dawo.desktop.gnome.enable`;
the generic hosts are `dawo-generic-x86` and `dawo-generic-x86-gnome`). Both
are fully supported. This page helps an organisation pick one, for its users
and for its own management needs.

It is based on the hardware test of 0.3.0: an HP EliteBook 835 G8, one day on
Plasma and one on GNOME, against FreeIPA with a YubiKey as the only login
(an account that allows PKINIT only), on 2026-11-29.

## Short answer

- Users coming from Windows, who want a taskbar, a start menu and many
  settings: **Plasma**.
- An organisation that wants the desktop itself to be managed (smart card as
  the login, lock on card removal, enforced settings): **GNOME**. It has these
  built in; on Plasma, DAWO-Core has to add them, and some it cannot.
- Both log in with a smart card, get a Kerberos ticket, unlock with the PIN,
  sign in to the browser without a password and work offline.

## What both do

| | Plasma | GNOME |
|---|---|---|
| Smart-card login, ticket via PKINIT | yes | yes |
| sudo and the lock screen with the PIN | yes | yes |
| Browser SSO (Firefox, native Brave, Chromium or Vivaldi) | yes | yes |
| Offline login with cached credentials | yes | yes (slower: it waits for the KDC and OCSP time-outs first) |
| Users change language and time zone themselves | language yes (round 1); time zone not yet tested on hardware | yes |
| Account lockout after failures (`dawo.pam.lockout`) | yes, also on the lock screen | yes |

## Where they differ

| | Plasma | GNOME |
|---|---|---|
| Login screen with a card | type the user name, then the PIN | insert the card: GDM picks the user from the certificate, asks only the PIN |
| Lock when the card is removed | not built in; a udev rule (`loginctl lock-sessions`) works, not yet in DAWO-Core | built in (`removal-action`), optional |
| Enforced settings | KDE's `[$i]` markers in `/etc/xdg` | dconf locks, per key |
| Shows "managed by your organisation" | no | no (a locked switch is greyed out, without saying why) |
| Wallet/keyring opens at a smart-card login | no (KWallet needs the password) | no (GNOME Keyring needs the password) |
| Switching users | broken in our test (black screen) | works |
| Network control on the login screen | no (SDDM) | yes (GDM) |
| Default browser | Firefox | Epiphany is left out; Firefox is the default, since Epiphany reads no policies and does no SSO |

## For the organisation

**Smart card.** `dawo.identity.smartcard.enable` sets both desktops up (see
[directory login](freeipa.md)). GNOME's card detection needs its own PAM
service and an NSS database; Plasma needs SDDM allowed to use the card.
Both are in the module.

**Lock on removal.** People who carry the key on a key ring pull it out
when they sit down, and the session locks every time. Make it an
organisation choice, not a default; the test device ended up with it off
and Super+L instead.

**Enforced settings.** Both can enforce, neither explains it to the user.
On GNOME the Power panel still offers "Never" for the screen blank and
silently does not save it. A setting that is an organisational maximum
(lock after at most 5 minutes, shorter allowed) is on the
[roadmap](ROADMAP.md).

**Keyring.** With a smart card there is no password to open the keyring at
login. Options today: an empty keyring password (no second prompt, secrets
protected only by disk encryption), or a separate keyring password (a
second prompt). Unlocking it with the YubiKey or the TPM is on the roadmap.

**Flatpak.** Do not install as Flatpak what has to see the identity: a
Flatpak browser has its own `/tmp` (no Kerberos ticket), reads no policies
from `/etc` and does not trust the system CA, so SSO fails. The Yubico
Authenticator Flatpak bundles its own pcsc client, held on to the card and
hung the Plasma lock screen; use the nixpkgs package.

**One account, both desktops.** Plasma writes its cursor theme and title
bar layout into the GTK and GNOME settings. Logging in to GNOME afterwards
with the same account gave a white square cursor and an empty title-bar
slot until those keys were reset. Pick one desktop per device.

## Resources

On the test laptop (Ryzen 3 5450U, 14 GB) GNOME used about 2 GB of memory
after login and booted in 38 seconds to the login screen. Both desktops
were fast on this hardware.
