# Directory login with FreeIPA

A recipe for `dawo.identity` against FreeIPA: people log in to the laptop
with their directory account, preferably with a smart card or YubiKey,
get a Kerberos ticket, and are signed in to the identity provider
(Keycloak) and the apps behind it without a password.

Tested on an HP EliteBook 835 G8 with Plasma and with GNOME (2026-11-29),
against FreeIPA with a user whose account allows PKINIT only, and a
YubiKey 5 with the user's certificate in PIV slot 9a. The option
reference is in [services.md](../modules/services/services.md).

## 1. On the FreeIPA server

Per laptop:

```sh
kinit admin
# the host, and its keytab (keep it secret: it proves the laptop is the laptop)
ipa host-add laptop01.example.org --desc "DAWO laptop"
ipa-getkeytab -s ipa.example.org -p host/laptop01.example.org -k laptop01.keytab
# who may log in on it
ipa group-add laptop-users
ipa group-add-member laptop-users --users=jdoe
```

Once per organisation:

- **A read-only bind account** for SSSD, under
  `cn=sysaccounts,cn=etc,<base>`, with a long random password. SSSD
  needs it to read users, groups and certificates.
- **Users with a smart card:** issue the certificate from the IPA CA,
  put it on the card (PIV slot 9a), and add it to the user entry
  (`ipa user-add-cert`). Set `ipauserauthtype` to `pkinit` to allow the
  card only, or leave the password allowed as well.
- **Keycloak:** a service principal `HTTP/<keycloak host>` with a
  keytab, and Kerberos turned on in its LDAP federation.

## 2. On the laptop

Place the keytab and the bind password at runtime (agenix, sops, or
Sextant); they must never be in the Nix store. Then:

```nix
dawo.identity = {
  enable = true;
  domain = "example.org";
  ldapUri = "ldaps://ipa.example.org";
  searchBase = "dc=example,dc=org";
  userSearchBase = "cn=users,cn=accounts,dc=example,dc=org";
  groupSearchBase = "cn=groups,cn=accounts,dc=example,dc=org";
  schema = "rfc2307bis";                 # FreeIPA: member DN, not memberUid
  bindDN = "uid=sssd,cn=sysaccounts,cn=etc,dc=example,dc=org";
  bindPasswordFile = "/run/agenix/ldap-bind";   # LDAP_BIND_PW=<password>
  tlsCaCertFile = ./ipa-ca.crt;
  allowGroups = [ "laptop-users" ];
  adminUsers = [ "jdoe" ];
  kerberos = {
    realm = "EXAMPLE.ORG";
    kdc = "ipa.example.org";
    keytabFile = "/run/agenix/host-keytab";
    spnegoHosts = [ "ipa.example.org" "id.example.org" ];
  };
  smartcard.enable = true;
};
```

The host principal defaults to `host/<networking.fqdn>`; set
`kerberos.hostPrincipal` if the keytab was made for another name.

## 3. Check it

```sh
getent passwd jdoe          # the directory user is visible
klist                       # after logging in: a ticket for jdoe@EXAMPLE.ORG
ssh ipa.example.org         # no password: GSSAPI with the ticket
```

In Firefox, the IPA web UI and Keycloak should open without a login
form.

## What the module sets, and why

Each of these was needed on the test laptop; without it, the symptom on
the right is what we saw.

| Setting | Without it |
|---|---|
| FAST with the host keytab (`krb5_use_fast = demand`) | every login of a passkey or PKINIT user fails: "No pkinit_anchors supplied" |
| `schema = rfc2307bis` | nobody is in any group; with `allowGroups`, nobody logs in |
| `forwardable = true` | the IPA web UI refuses the ticket (it uses S4U2Proxy) |
| `dns_canonicalize_hostname = false` | two services on one address get tickets for the wrong name; Keycloak SPNEGO fails |
| Chromium/Brave/Vivaldi: `DisableAuthNegotiateCnameLookup` | same, in Chromium-based browsers |
| `opensshWithKerberos` | ssh ignores the ticket (nixpkgs' default ssh has no GSSAPI) |
| `local_auth_policy = enable:smartcard` | SSSD's LDAP provider offers only the password |
| `try_cert_auth` before `pam_unix` | the PIN is never asked for |
| `certificate_verification = soft_ocsp` | offline, the card is refused: the OCSP responder is out of reach |
| GNOME: `gdm-smartcard` and `/etc/pki/nssdb` | GDM does not notice the card |
| `pam_p11_allowed_services` with `+gdm-password`, `+gdm-smartcard`, `+sddm`, `+kde`, ... | sssd 2.13.2: "Smartcard authentication for service [gdm-password] not supported", the PIN goes to Kerberos as a password. Every entry needs a `+` or `-`; a plain name makes SSSD allow the card nowhere |
| GNOME greeter: smart card the only mechanism (password, fingerprint and switchable auth off) | GNOME 51 asks for a user name before the card |
| GNOME: no `pam_fprintd` in `gdm-smartcard` | the greeter asks "Username" before the PIN |
| `waitForProvider` | the first login after boot comes before wifi and VPN, and has no ticket |
| sshd not under SSSD's strict access | once SSSD is online, the local deploy account is locked out |

## The login screen with a smart card

With `smartcard.enable` on GNOME, the login screen is smart-card-only:
insert the key, type the PIN, and GDM takes the user from the
certificate. There is no user list and no password field there. This is
deliberate: GNOME 51 (nixos-26.11) only takes the user from the card
when the smart card is the one mechanism at the login screen.

- The lock screen keeps the password.
- Without the key, log in on a TTY (Ctrl+Alt+F2) with the directory
  password, or as the local administrator.
- Smart card *and* password at the login screen (the user picks one) is
  not an option yet; it would need the user to choose their name first.
- Plasma/SDDM is not re-measured on nixos-26.11 yet.

## Traps outside the laptop

- **Stale IPA ccaches.** After the IPA server had been restarted, its
  web UI kept refusing valid tickets until `/run/ipa/ccaches` on the
  server was emptied.
- **Wifi per user.** The first directory login needs a network before
  anyone has logged in. Store the wifi connection system-wide (for all
  users), not in the user's keyring.
- **Native browsers.** A Flatpak browser cannot do SSO: no ticket in its
  private `/tmp`, no policies from `/etc`, no system CA.
- **Keyring.** A smart-card login has no password to unlock GNOME Keyring
  or KWallet. See [choosing a desktop](desktop-choice.md).
- **A second YubiKey** needs its own certificate in the user entry.
