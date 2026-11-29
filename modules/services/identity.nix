{
  # Directory login (dawo.identity), opt-in: people sign in to the laptop with
  # their account from an LDAP directory through SSSD, and with a Kerberos
  # realm set they get a ticket at login that signs them in to the identity
  # provider in the browser without a password (SPNEGO).
  #
  # Off by default; a workplace overlay turns it on with its own directory.
  # Everything below was found on a real device (the fieldlab demo laptop,
  # November 2026), and the comments say what broke without it.
  #
  # Secrets stay out of the store: the bind password is read from a file at
  # runtime (agenix or similar), the CA certificate is public material.
  flake.modules.nixos.services-identity =
    {
      config,
      lib,
      ...
    }:
    let
      id = config.dawo.identity;
      kb = id.kerberos;
      krbOn = kb.realm != "";
    in
    {
      # SSSD's account check must be able to say no. nixpkgs puts pam_sss in
      # the account phase as "sufficient", so a refusal (access_provider,
      # allowGroups, an expired account) is skipped and pam_unix lets the
      # user in anyway. Strict access makes a refusal final; local users are
      # unknown to SSSD and pass through as before.
      options.security.pam.services = lib.mkOption {
        type = lib.types.attrsOf (
          lib.types.submodule {
            config.sssdStrictAccess = lib.mkIf id.enable (lib.mkDefault true);
          }
        );
      };

      options.dawo.identity = {
        enable = lib.mkEnableOption "directory login through SSSD (LDAP, optionally Kerberos)";

        domain = lib.mkOption {
          type = lib.types.str;
          default = "ldap";
          description = "SSSD domain name (the [domain/<name>] section).";
        };

        ldapUri = lib.mkOption {
          type = lib.types.str;
          default = "";
          example = "ldaps://ldap.example.org:636";
          description = ''
            LDAP URI of the directory. ldaps:// only: without Kerberos, login
            sends the user's password to the directory in a simple bind.
          '';
        };

        searchBase = lib.mkOption {
          type = lib.types.str;
          default = "";
          example = "dc=example,dc=org";
          description = "LDAP search base.";
        };

        userSearchBase = lib.mkOption {
          type = lib.types.str;
          default = "";
          example = "ou=people,dc=example,dc=org";
          description = "Where people live in the directory. Empty searches the whole base.";
        };

        groupSearchBase = lib.mkOption {
          type = lib.types.str;
          default = "";
          example = "ou=groups,dc=example,dc=org";
          description = "Where POSIX groups live in the directory. Empty searches the whole base.";
        };

        schema = lib.mkOption {
          type = lib.types.enum [
            "rfc2307"
            "rfc2307bis"
          ];
          default = "rfc2307";
          example = "rfc2307bis";
          description = ''
            How the directory records group members. rfc2307 lists member
            names (memberUid), as OpenLDAP's nis schema does; rfc2307bis lists
            member DNs (member), as FreeIPA and 389 Directory Server do. With
            the wrong one, nobody is in any group, and allowGroups lets nobody
            in.
          '';
        };

        bindDN = lib.mkOption {
          type = lib.types.str;
          default = "";
          description = "Read-only service account SSSD binds as. Empty means an anonymous bind.";
        };

        bindPasswordFile = lib.mkOption {
          type = lib.types.nullOr lib.types.path;
          default = null;
          example = "/run/agenix/ldap-bind-sssd";
          description = ''
            File holding exactly one line, `LDAP_BIND_PW=<password>`, read as
            SSSD's environment file at start. A runtime path (agenix), so the
            password never enters the Nix store. Required with bindDN.
          '';
        };

        tlsCaCertFile = lib.mkOption {
          type = lib.types.nullOr lib.types.path;
          default = null;
          description = ''
            CA certificate of the directory (PEM). Public material, copied to
            /etc/dawo/ldap-ca.pem. Null uses the system trust store, which only
            works for a directory with a publicly trusted certificate.
          '';
        };

        cacheCredentials = lib.mkOption {
          type = lib.types.bool;
          default = true;
          description = "Keep hashed credentials on the device so people can sign in while the directory is unreachable.";
        };

        offlineLoginDays = lib.mkOption {
          type = lib.types.ints.positive;
          default = 14;
          description = "How many days a cached login stays valid without reaching the directory.";
        };

        listUsersAtLogin = lib.mkOption {
          type = lib.types.bool;
          default = false;
          description = ''
            Show the directory's users on the login screen (SSSD enumerates the
            directory). For small directories only, such as demo devices.
          '';
        };

        adminUsers = lib.mkOption {
          type = lib.types.listOf lib.types.str;
          default = [ ];
          example = [ "jdoe" ];
          description = ''
            Directory users who administer this device: they are added to the
            local wheel group, so they may use sudo with their own password and
            count as administrators for polkit. They resolve through SSSD, so
            this works while the device can look them up (online, or from the
            cache after an earlier login).
          '';
        };

        allowGroups = lib.mkOption {
          type = lib.types.listOf lib.types.str;
          default = [ ];
          example = [ "laptop-users" ];
          description = ''
            Directory groups whose members may log in to this device. Empty
            lets every POSIX account under the search base log in, which is
            SSSD's LDAP default; set it when the directory holds more people
            than should use this laptop. Local accounts are not affected.
          '';
        };

        kerberos = {
          realm = lib.mkOption {
            type = lib.types.str;
            default = "";
            example = "EXAMPLE.ORG";
            description = ''
              Kerberos realm. Set, SSSD checks the password at the KDC instead
              of with an LDAP bind and keeps the ticket, and the browsers sign
              in to the hosts in spnegoHosts with it. The Kerberos password
              has to match the directory password. Empty turns Kerberos off.
            '';
          };

          kdc = lib.mkOption {
            type = lib.types.str;
            default = "";
            example = "kdc.example.org";
            description = "Address of the KDC (host or IP, optional :port).";
          };

          spnegoHosts = lib.mkOption {
            type = lib.types.listOf lib.types.str;
            default = [ ];
            example = [ "id.example.org" ];
            description = "Hosts the browsers may sign in to with the Kerberos ticket (the identity provider).";
          };

          keytabFile = lib.mkOption {
            type = lib.types.nullOr lib.types.externalPath;
            default = null;
            example = "/run/agenix/host.keytab";
            description = ''
              This device's host keytab, read at runtime and never copied into
              the Nix store. Required with a realm: SSSD uses it to check that
              the ticket it got really comes from the KDC (krb5_validate).
              Without that check, anyone who can answer for the KDC on the
              laptop's network can hand it a reply made from a password of
              their own choosing, and log in as any directory user, at the
              login screen, the screen locker and sudo.
            '';
          };
        };
      };

      config = lib.mkIf id.enable (
        lib.mkMerge [
          {
            assertions = [
              {
                assertion = id.ldapUri != "" && id.searchBase != "";
                message = "dawo.identity: ldapUri and searchBase are required.";
              }
              {
                assertion = lib.hasPrefix "ldaps://" id.ldapUri;
                message = "dawo.identity: ldapUri must be ldaps:// (got '${id.ldapUri}').";
              }
              {
                assertion = id.bindDN == "" || id.bindPasswordFile != null;
                message = "dawo.identity: bindDN is set but bindPasswordFile is not.";
              }
            ];

            environment.etc."dawo/ldap-ca.pem" = lib.mkIf (id.tlsCaCertFile != null) {
              source = id.tlsCaCertFile;
            };

            services.sssd = {
              enable = true;
              environmentFile = id.bindPasswordFile;
              settings = {
                sssd = {
                  config_file_version = 2;
                  services = "nss, pam";
                  domains = id.domain;
                };
                # A PAM option, not a domain option: SSSD refuses it in the
                # domain section. Days since the last online login.
                pam = lib.optionalAttrs id.cacheCredentials {
                  offline_credentials_expiration = id.offlineLoginDays;
                };
                # A directory entry's loginShell is written for other systems
                # (/bin/bash). NixOS has no /bin/bash, so the session ended the
                # moment it started (sddm-helper exit 127). Those shells map to
                # bash; anything else not in /etc/shells, nologin included,
                # becomes nologin, so an account the directory disabled stays
                # disabled.
                nss = {
                  allowed_shells = "/bin/bash, /usr/bin/bash, /bin/sh";
                  shell_fallback = "/run/current-system/sw/bin/bash";
                };
                "domain/${id.domain}" = {
                  id_provider = "ldap";
                  auth_provider = "ldap";
                  cache_credentials = id.cacheCredentials;
                  ldap_uri = id.ldapUri;
                  ldap_search_base = id.searchBase;
                  # POSIX groups by memberUid.
                  ldap_schema = id.schema;
                  ldap_tls_reqcert = "demand";
                  # SSSD's offline back-off doubles up to an hour, which
                  # assumes a server on a fixed network. A laptop suspends and
                  # changes networks; retry quickly instead.
                  offline_timeout = 15;
                  offline_timeout_max = 120;
                }
                // lib.optionalAttrs (id.allowGroups != [ ]) {
                  access_provider = "simple";
                  simple_allow_groups = lib.concatStringsSep ", " id.allowGroups;
                }
                // lib.optionalAttrs id.listUsersAtLogin { enumerate = true; }
                // lib.optionalAttrs (id.userSearchBase != "") { ldap_user_search_base = id.userSearchBase; }
                // lib.optionalAttrs (id.groupSearchBase != "") { ldap_group_search_base = id.groupSearchBase; }
                // lib.optionalAttrs (id.tlsCaCertFile != null) { ldap_tls_cacert = "/etc/dawo/ldap-ca.pem"; }
                // lib.optionalAttrs (id.bindDN != "") {
                  ldap_default_bind_dn = id.bindDN;
                  ldap_default_authtok_type = "password";
                  # Substituted from the environment file at start; the
                  # password is never in the generated sssd.conf.
                  ldap_default_authtok = "$LDAP_BIND_PW";
                };
              };
            };

            security.pam.services = {
              login.makeHomeDir = true;
              systemd-user.makeHomeDir = true;
            };

          }

          (lib.mkIf (id.adminUsers != [ ]) {
            # Local wheel membership by name: glibc adds it from /etc/group at
            # login, next to the directory's own groups. That keeps the
            # hardening's execWheelOnly (only wheel may run the sudo wrapper)
            # and the stock "%wheel" sudo rule and polkit admin identity.
            users.groups.wheel.members = id.adminUsers;
          })

          (lib.mkIf krbOn {
            assertions = [
              {
                assertion = kb.kdc != "";
                message = "dawo.identity.kerberos: realm is set but kdc is empty.";
              }
              {
                assertion = kb.keytabFile != null;
                message = ''
                  dawo.identity.kerberos: realm is set but keytabFile is not.
                  Without a host keytab SSSD cannot check that a ticket comes
                  from the KDC, and anyone who can answer for the KDC on the
                  device's network can log in as any directory user. Provision
                  a host keytab, or leave the realm empty for LDAP login.
                '';
              }
            ];

            security.krb5 = {
              enable = true;
              settings.libdefaults = {
                default_realm = kb.realm;
                dns_lookup_kdc = false;
                dns_lookup_realm = false;
                rdns = false;
                default_ccache_name = "FILE:/tmp/krb5cc_%{uid}";
              };
              settings.realms.${kb.realm}.kdc = [ kb.kdc ];
            };

            # SSSD does the Kerberos login (pam_sss). NixOS would add pam_krb5
            # as well with krb5 on: a second password check.
            security.pam.krb5.enable = false;

            services.sssd.settings."domain/${id.domain}" = {
              auth_provider = lib.mkForce "krb5";
              chpass_provider = "krb5";
              krb5_server = kb.kdc;
              krb5_realm = kb.realm;
              krb5_ccname_template = "FILE:/tmp/krb5cc_%U";
              krb5_store_password_if_offline = true;
              # Check the ticket against the host keytab, so a reply from
              # something that only claims to be the KDC is refused.
              krb5_validate = true;
              krb5_keytab = kb.keytabFile;
            };

            programs.firefox.policies.Authentication = {
              SPNEGO = kb.spnegoHosts;
              Locked = true;
            };
            programs.chromium.extraOpts.AuthServerAllowlist = lib.concatStringsSep "," kb.spnegoHosts;
          })
        ]
      );
    };
}
