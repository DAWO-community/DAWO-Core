# Services
Daemon and system service definitions for the entire infrastructure.

## Key Files
- `services/` contains configurations for web servers, databases, metrics, etc.

## Responsibilities
- Systemd unit management.
- Container orchestrators (Docker / Podman).
- Deployment automation services.
- Monitoring stacks (Prometheus / Grafana).
## Directory login (opt-in)
`identity.nix` declares `dawo.identity`, off by default. With it on, people
sign in to the laptop with their directory account through SSSD; with a
Kerberos realm they also get a ticket at login, and the browsers sign in to
the identity provider with it (no password prompt in Keycloak or the apps
behind it).

```nix
dawo.identity = {
  enable = true;
  ldapUri = "ldaps://ldap.example.org:636";
  searchBase = "dc=example,dc=org";
  bindDN = "cn=sssd,ou=services,dc=example,dc=org";
  bindPasswordFile = "/run/agenix/ldap-bind-sssd"; # LDAP_BIND_PW=<password>
  tlsCaCertFile = ./certs/ldap-ca.pem;             # public; null = system trust
  adminUsers = [ "jdoe" ];                         # sudo + polkit admin
  allowGroups = [ "laptop-users" ];                # empty = every account
  kerberos = {
    realm = "EXAMPLE.ORG";
    kdc = "kdc.example.org";
    keytabFile = "/run/agenix/host-keytab";        # host/<fqdn>, required
    spnegoHosts = [ "id.example.org" ];            # the identity provider
  };
};
```

- Who may log in: with `allowGroups` empty, every POSIX account in the search
  base can log in to the laptop. Name the directory groups that may. SSSD's
  refusal is final on every PAM service (`sssdStrictAccess`); nixpkgs'
  default would let `pam_unix` admit a refused directory user anyway.
- A realm needs a host keytab (`host/<fqdn>@REALM`) in `keytabFile`. SSSD uses
  it to check that a ticket really comes from the KDC; without that check,
  anyone who can answer for the KDC on the laptop's network could log in as
  any directory user.
- While the laptop is offline, SSSD keeps the password in the kernel keyring
  to get a ticket once it is back online (`krb5_store_password_if_offline`).
- Directory accounts with `/bin/bash` or `/bin/sh` (paths NixOS does not
  have) get the laptop's bash. Any other shell the laptop lacks, nologin
  included, gives nologin, so a locked account stays locked.
- The Kerberos password has to match the directory password: SSSD checks it
  at the KDC, and the identity provider's own login checks the directory.
- The identity provider needs its side too: a service principal
  (`HTTP/<host>`) with a keytab, and Kerberos turned on in its directory
  federation.
- `adminUsers` adds the users to the local wheel group by name, so the
  hardening's "sudo only for wheel" stays on. They need to log in again after
  the switch to get the group.
- `listUsersAtLogin` shows the directory's users on the login screen. Only for
  small directories: SSSD enumerates all of it.
- `smartcard.enable` logs in with the certificate on a smart card or YubiKey
  (PIV) and the PIN; `smartcard.authenticator` adds the Yubico Authenticator,
  with which users manage their own key. Off by default: not every
  organisation wants that. Recipe: `docs/freeipa.md`.
- Logins keep working offline from SSSD's cache for `offlineLoginDays`.
