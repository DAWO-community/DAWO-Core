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
      pkgs,
      ...
    }:
    let
      id = config.dawo.identity;
      kb = id.kerberos;
      krbOn = kb.realm != "";
      # What the login screen waits for: the KDC with a realm, else the LDAP
      # server (host and port from ldapUri, 636 by default).
      ldapHostPort = lib.removePrefix "ldaps://" (
        lib.head (lib.splitString "/" (lib.removePrefix "ldaps://" id.ldapUri + "/"))
      );
      ldapParts = lib.splitString ":" ldapHostPort;
      kdcParts = lib.splitString ":" kb.kdc;
      providerHost = if krbOn then lib.head kdcParts else lib.head ldapParts;
      providerPort =
        if krbOn then
          (if lib.length kdcParts > 1 then lib.toInt (lib.elemAt kdcParts 1) else 88)
        else if lib.length ldapParts > 1 then
          lib.toInt (lib.elemAt ldapParts 1)
        else
          636;
      plasma = config.services.desktopManager.plasma6.enable or false;
      gnome =
        config.services.desktopManager.gnome.enable or config.services.xserver.desktopManager.gnome.enable
          or false;
      chromiumPolicy = {
        AuthServerAllowlist = lib.concatStringsSep "," kb.spnegoHosts;
        # As krb5's dns_canonicalize_hostname = false, for Chromium.
        DisableAuthNegotiateCnameLookup = true;
      }
      // lib.optionalAttrs (id.tlsCaCertFile != null) { CACertificates = [ caDer ]; };
      # The CA as base64 DER, for Chromium's CACertificates policy.
      caDer = lib.concatStrings (
        lib.filter (l: l != "" && !(lib.hasPrefix "-----" l)) (
          lib.splitString "\n" (builtins.readFile id.tlsCaCertFile)
        )
      );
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

          hostPrincipal = lib.mkOption {
            type = lib.types.str;
            default = "host/${config.networking.fqdnOrHostName}";
            defaultText = lib.literalExpression ''"host/''${config.networking.fqdnOrHostName}"'';
            example = "host/laptop-1.example.org";
            description = ''
              The principal in keytabFile. SSSD arms FAST with it: FreeIPA
              offers pre-authentication only inside a FAST tunnel for a user
              who also has a passkey or PKINIT, so without it their logins fail
              ("No pkinit_anchors supplied").
            '';
          };
        };

        smartcard.enable = lib.mkEnableOption ''
          login with the certificate on a smart card or YubiKey (PIV), with a
          Kerberos ticket through PKINIT. On GNOME the login screen is
          smart-card-only: key in, PIN, and GDM takes the user from the
          certificate; there is no password field there (the lock screen and
          a TTY login keep the password). On Plasma the PIN goes in the
          password field. Needs tlsCaCertFile: the directory CA that issued
          the users' certificates'';

        smartcard.authenticator = lib.mkEnableOption ''
          the Yubico Authenticator (from nixpkgs), with which users manage
          their own YubiKey: OATH codes, PINs, FIDO2 credentials. Off by
          default: not every organisation wants people to change their keys
          themselves. Needs smartcard.enable (it talks to the key through
          pcscd)'';

        waitForProvider = lib.mkOption {
          type = lib.types.bool;
          default = true;
          description = ''
            Hold the login screen until the directory (the KDC with a realm,
            otherwise the LDAP server) answers, for at most 20 seconds. The
            first login after boot otherwise came before wifi and the VPN were
            up: SSSD logged in from its cache and there was no Kerberos ticket.
            Offline the login screen opens after the 20 seconds anyway.
          '';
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
                assertion = id.smartcard.authenticator -> id.smartcard.enable;
                message = "dawo.identity.smartcard.authenticator needs smartcard.enable: the Authenticator talks to the key through pcscd.";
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
                #
                # /bin/sh is FreeIPA's default loginShell. It does exist on
                # NixOS, so allowed_shells alone lets it through and the user
                # lands in bash's POSIX mode (an "sh-5.3$" prompt, no bashrc).
                # Vetoed, so it becomes bash as well.
                nss = {
                  allowed_shells = "/bin/bash, /usr/bin/bash";
                  vetoed_shells = "/bin/sh";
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
                  # Go offline sooner when the directory is out of reach, so a
                  # locked laptop offers cached login without a long wait.
                  ldap_network_timeout = 3;
                  ldap_opt_timeout = 3;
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
              su.makeHomeDir = true;
              sshd.makeHomeDir = true;
              # Directory users do not log in over SSH (no passwords there, no
              # keys from the directory), and strict access in sshd's account
              # phase refused the local deploy account once SSSD was online.
              sshd.sssdStrictAccess = lib.mkForce false;
            };

            systemd.services.dawo-wait-for-identity-provider = lib.mkIf id.waitForProvider {
              description = "Wait (at most 20 s) until the directory is reachable";
              wantedBy = [ "display-manager.service" ];
              before = [ "display-manager.service" ];
              after = [ "network.target" ];
              path = [
                pkgs.bash
                pkgs.coreutils
              ];
              serviceConfig = {
                Type = "oneshot";
                TimeoutStartSec = 30;
                ExecStart = pkgs.writeShellScript "dawo-wait-for-identity-provider" ''
                  for _ in $(seq 1 20); do
                    if timeout 1 bash -c '</dev/tcp/${providerHost}/${toString providerPort}' 2>/dev/null; then
                      echo "directory reachable"; exit 0
                    fi
                    sleep 1
                  done
                  echo "directory not reachable after 20 s; login screen opens for cached login"
                '';
              };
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
                # Service tickets for the name the client was given, not the
                # canonical name of a shared address (kc and ipa on one IP:
                # HTTP/kc became HTTP/ipa and SPNEGO failed).
                dns_canonicalize_hostname = false;
                # The IPA web UI's S4U2Proxy needs a forwardable ticket.
                forwardable = true;
                default_ccache_name = "FILE:/tmp/krb5cc_%{uid}";
              };
              settings.realms.${kb.realm} = {
                kdc = [ kb.kdc ];
              }
              // lib.optionalAttrs (id.tlsCaCertFile != null) {
                pkinit_anchors = "FILE:/etc/dawo/ldap-ca.pem";
                pkinit_pool = "FILE:/etc/dawo/ldap-ca.pem";
              };
            };

            # nixpkgs' default ssh client has no GSSAPI: it ignored the ticket.
            programs.ssh.package = pkgs.opensshWithKerberos;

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
              # FAST, armoured with the host keytab.
              krb5_use_fast = "demand";
              krb5_fast_principal = kb.hostPrincipal;
              krb5_auth_timeout = 3;
            };

            programs.firefox.policies = {
              Authentication = {
                SPNEGO = kb.spnegoHosts;
                Locked = true;
              };
            }
            // lib.optionalAttrs (id.tlsCaCertFile != null) {
              Certificates.Install = [ "/etc/dawo/ldap-ca.pem" ];
            };
            programs.chromium.extraOpts = chromiumPolicy;
            # Brave and Vivaldi read the same policies from their own
            # directories, not /etc/chromium. A Flatpak browser sees none of
            # this (private /tmp, no /etc): SSO needs a native one.
            environment.etc."brave/policies/managed/dawo-identity.json".text = builtins.toJSON chromiumPolicy;
            environment.etc."vivaldi/policies/managed/dawo-identity.json".text = builtins.toJSON chromiumPolicy;
          })

          (lib.mkIf id.smartcard.enable {
            assertions = [
              {
                assertion = id.tlsCaCertFile != null;
                message = "dawo.identity.smartcard needs tlsCaCertFile: the CA that issued the users' certificates.";
              }
            ];

            services.pcscd.enable = true;
            # From nixpkgs and not as Flatpak: the Flatpak bundles its own
            # pcsc-lite client, newer than the system pcscd, held the card
            # after it was re-inserted and hung the Plasma lock screen.
            environment.systemPackages = lib.optional id.smartcard.authenticator pkgs.yubioath-flutter;
            # The card's PKCS#11 module, for p11_child (through p11-kit) and
            # for Firefox.
            environment.etc."pkcs11/modules/opensc.module".text = ''
              module: ${pkgs.opensc}/lib/opensc-pkcs11.so
            '';
            environment.etc."sssd/pki/sssd_auth_ca_db.pem".source = id.tlsCaCertFile;

            services.sssd.settings = {
              # Global, not [pam]: offline the CA's OCSP responder is out of
              # reach and the card was refused ("do_ocsp failed").
              sssd.certificate_verification = "soft_ocsp";
              pam = {
                pam_cert_auth = true;
                # SSSD allows smart cards only for a list of services. Every
                # entry must start with + or - (sssd 2.13.2 refuses plain
                # names, and then allows the card nowhere). On 2.13.2 the
                # GDM services are not covered by the default any more
                # ("Smartcard authentication for service [gdm-password] not
                # supported"), so they are named here too.
                pam_p11_allowed_services = lib.concatMapStringsSep ", " (s: "+" + s) [
                  "gdm-password"
                  "gdm-smartcard"
                  "gnome-screensaver"
                  "login"
                  "sudo"
                  "polkit-1"
                  "sddm"
                  "kde"
                ];
              };
              "domain/${id.domain}" = {
                # The ldap provider offers only passwords unless told.
                local_auth_policy = "enable:smartcard";
                ldap_user_certificate = "userCertificate;binary";
              };
            };

            # pam_sss with try_cert_auth before pam_unix, so the card's PIN is
            # asked for (pam_unix first would ask a password and hand it on).
            # Without a card it returns and the password still works; local
            # users are unknown to SSSD and pass.
            security.pam.services = lib.mkMerge [
              (lib.genAttrs
                (
                  [
                    "login"
                    "su"
                    "sudo"
                    "polkit-1"
                  ]
                  ++ lib.optional plasma "kde"
                  ++ lib.optional gnome "gdm-password"
                )
                (_: {
                  rules.auth.sss_cert = {
                    control = "sufficient";
                    modulePath = "${pkgs.sssd}/lib/security/pam_sss.so";
                    args = [ "try_cert_auth" ];
                    order = 11600;
                  };
                })
              )
              (lib.mkIf gnome {
                # GDM's smart card login: the user comes from the certificate.
                gdm-smartcard = {
                  unixAuth = false;
                  # pam_fprintd would sit before pam_sss and ask for a user
                  # name (pam_get_user); the card says who it is.
                  fprintAuth = false;
                  makeHomeDir = true;
                  # pam_systemd: without it gnome-session has no user manager.
                  startSession = true;
                  setLoginUid = true;
                  rules.auth.sss_sc = {
                    control = "sufficient";
                    modulePath = "${pkgs.sssd}/lib/security/pam_sss.so";
                    args = [
                      "allow_missing_name"
                      "require_cert_auth"
                    ];
                    order = 11600;
                  };
                };
              })
            ];

            # GDM greeter: the smart card is its only mechanism, so GNOME 51
            # takes the user from the card (key in, PIN, logged in). GNOME 51
            # skips the user name only when the smart card is the one
            # mechanism (authServicesLegacy.js, _handleNeedsUsername), so
            # password and fingerprint are off. nixos-26.11's gdm module sets
            # enable-smartcard-authentication = false without pam_p11, and
            # leaves enable-switchable-authentication at GDM 51's default
            # true in the greeter: that loads the SSSD "switchable" service,
            # whose PAM service (gdm-switchable-auth) NixOS does not ship and
            # which always wants a user name. dconf takes a key from the
            # first database that has it, hence mkBefore. The lock screen
            # (user profile) keeps the password. Without the key: a TTY
            # login, or the local administrator.
            programs.dconf.profiles.gdm.databases = lib.mkIf gnome (
              lib.mkBefore [
                {
                  settings."org/gnome/login-screen" = {
                    enable-smartcard-authentication = true;
                    enable-password-authentication = false;
                    enable-fingerprint-authentication = false;
                    enable-switchable-authentication = false;
                  };
                }
              ]
            );
            programs.dconf.profiles.user.databases = lib.mkIf gnome (
              lib.mkBefore [
                { settings."org/gnome/login-screen".enable-smartcard-authentication = true; }
              ]
            );

            # gnome-settings-daemon watches for cards through this NSS database.
            environment.etc."pki/nssdb" = lib.mkIf gnome {
              source = pkgs.runCommand "dawo-nssdb" { nativeBuildInputs = [ pkgs.nss.tools ]; } ''
                mkdir -p $out
                certutil -N --empty-password -d sql:$out
                modutil -force -dbdir sql:$out -add p11-kit-proxy -libfile ${pkgs.p11-kit}/lib/p11-kit-proxy.so
              '';
            };

            programs.firefox.policies = {
              SecurityDevices.Add."Smart card (OpenSC)" = "${pkgs.opensc}/lib/opensc-pkcs11.so";
              # IPA asks for the client certificate after the TLS 1.3
              # handshake; Firefox refuses that unless allowed.
              Preferences."security.tls.enable_post_handshake_auth" = {
                Value = true;
                Status = "locked";
              };
            };
          })
        ]
      );
    };
}
