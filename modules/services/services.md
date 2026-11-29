# Services
Daemon and system service definitions for the entire infrastructure.

## Key Files
- `services/` contains configurations for web servers, databases, metrics, etc.

## Responsibilities
- Systemd unit management.
- Container orchestrators (Docker / Podman).
- Deployment automation services.
- Monitoring stacks (Prometheus / Grafana).

## Tailscale (`dawo.tailscale`, opt-in)

Joins the device to the organisation's tailnet, usually on a self-hosted
Headscale:

    dawo.tailscale = {
      enable = true;
      options.loginServer = "https://headscale.example.org";
      options.authKeyFile = "/run/agenix/tailscale-authkey"; # optional
    };

- `loginServer` is required. To use Tailscale's own service, name it:
  `https://controlplane.tailscale.com`.
- With `authKeyFile`, the device joins on its own at boot. Use a reusable,
  pre-authorised key, and provide the file through agenix or another runtime
  secret; it is never copied into the Nix store. Without it, an administrator
  joins the device once with `sudo tailscale up --login-server <loginServer>`.
- Upstream logging to Tailscale Inc is off. The client can still reach
  Tailscale Inc's servers in one case: while it cannot resolve the coordination
  server, it asks Tailscale's DERP servers for bootstrap DNS. Make sure the
  coordination server resolves on every network the device uses.
- The firewall does not trust the mesh interface and opens no port for it.
  Direct connections are set up by NAT traversal; when that fails, traffic goes
  through the coordination server's relays.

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

## Sextant agent (opt-in)
`sextant.nix` declares `dawo.sextant`, off by default. With it on, the laptop
can be connected to a Sextant console later and is then managed by that
fleet without a reinstall:

```nix
dawo.sextant.enable = true;
dawo.sextant.options.url = "https://sextant.example.org"; # optional
```

To connect a laptop:

1. Set `dawo.sextant.enable = true;` (and, if wanted, the console address) and
   rebuild.
2. Open "Connect to Sextant" in the application menu and enter the code, or run
   `sudo dawo-sextant-join [<console-url>] <code>` (the address is only asked
   for when `dawo.sextant.options.url` is not set).
3. Restart the laptop when it says so.

If the switch fails after the laptop joined (offline, build error), the laptop
keeps running DAWO-Core and shows up in the console; fix the cause and run
`sudo dawo-sextant-join --resume`. A wrong or used code, or a console that
refuses the laptop, is reported with the console's reason and changes nothing.

- The laptop sends `/etc/dawo/sextant-adopt.json` (disk layout, file systems,
  LUKS, boot loader, Core version and host, the switches this host sets) and
  its SSH host key. The console refuses when its fleet does not fit that disk.
- `dawo-sextant-adopt.service` builds the fleet's configuration for the
  laptop and makes it the boot default; it runs at the next restart. Once
  joined, upstream auto-update stays off in every generation built with this
  block. A generation from before it, picked in the boot menu, follows
  upstream Core again.
- For a laptop that runs upstream DAWO-Core only. Do not enable it in a
  fleet's own hosts: after the join it keeps comin off for good, the fleet's
  comin included.
- A host declares what it was installed with in
  `dawo.sextant.options.hardware` and `.layout`; the shipped hosts do.
