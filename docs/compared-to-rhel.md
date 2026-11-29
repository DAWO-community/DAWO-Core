# DAWO-Core compared with RHEL image mode

Organisations weighing DAWO-Core often ask how it compares with Red Hat
Enterprise Linux in image mode (bootc), managed with Flight Control. In
November 2026 we built the same workplace both ways, against the same
FreeIPA and Keycloak, and tested both on hardware:

- **RHEL**: RHEL 10.3 with `rhel-bootc`, GNOME, Flight Control 1.4.0,
  on a ThinkPad T495s and an X1 Yoga Gen 8 (two weeks of work).
- **DAWO-Core**: the 0.3.0 bundle on NixOS 26.05, Plasma and GNOME, on
  an HP EliteBook 835 G8 (one day, on top of the existing core).

This page records what each delivered. It is not a verdict: the right
choice depends on what an organisation needs to buy and to maintain.

## What both do

Both reached the same user experience on GNOME:

- smart-card (YubiKey PIV) login at GDM with the PIN only, and a
  Kerberos ticket through PKINIT;
- SSO to the IPA web UI, Keycloak and the apps behind it, without a
  prompt;
- `ssh` to servers with the ticket (GSSAPI);
- Secure Boot, and disk unlock with the TPM (PCR 7) or a FIDO2 key;
- offline login with cached credentials;
- atomic updates with a way back.

The GNOME keyring cannot be unlocked by a smart card on either.

## Where they differ

| | RHEL image mode + Flight Control | DAWO-Core |
|---|---|---|
| Desktops | GNOME (KDE not in RHEL) | Plasma and GNOME |
| Joining the directory | `ipa-client-install` and authselect: ready-made, quick | `dawo.identity`: declarative, but the host keytab is placed by hand today |
| Device configuration | baked into the image; Flight Control manages images, not settings | the whole device is code (`dawo.*` options), rebuilt and checked in CI |
| Desktop lockdown | dconf files in the image | dconf and KDE files from options, with checks |
| Fleet management | Flight Control: made for edge devices; applies an update at once, without checking for a user session or battery | comin pulling from Git; Sextant (opt-in) for fleet takeover |
| Rollback | bootc rollback; the first test failed (GRUB did not count down), worked after a reinstall | every generation stays in the boot menu; deploy-rs rolls back a generation that cuts itself off |
| Update size | full image pulls (5.4 GB in the test, no layer reuse) | only the store paths that changed |
| Support and lifecycle | a product with a contract and long-term support; certified hardware | community NixOS releases every six months; support arranged by the organisation or within the DAWO community |
| Licence | per device, per year | none |

## How long it takes

RHEL is quicker to a first working laptop: FreeIPA enrolment and smart
card are configured by tools that already exist for it. DAWO-Core needed
those pieces written once (`dawo.identity`, about a day of fixes found on
hardware). Now that they are in the core, the next laptop is a host
definition and a keytab, and once Sextant provisions the keytab (on the
[roadmap](ROADMAP.md)), a new laptop needs no hand work at all.

So: for one organisation starting from nothing, RHEL is faster to set up.
For organisations that share and maintain a core, DAWO-Core can be faster
per laptop, and every fix reaches every organisation.

## What neither has yet

- Settings that the organisation sets as a maximum (lock after at most 5
  minutes, shorter allowed), shown to the user as managed.
- A keyring that opens with the smart card or the TPM.
- Remote lock or wipe.
