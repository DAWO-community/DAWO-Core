{ config, ... }:
let
  inherit (config.flake.modules) nixos;
in
{
  perSystem =
    { pkgs, ... }:
    {
      # dawo.identity with a realm, against a real KDC: whether the login gets
      # a ticket through FAST (armoured with the host keytab) and whether the
      # ssh client can use it. On
      # hardware a missing FAST armour failed every FreeIPA login and
      # nixpkgs' default ssh ignored the ticket (2026-11-29). Not here: smart
      # cards need a card, and this KDC issues forwardable tickets either way,
      # so `forwardable` (FreeIPA's web UI) was proven on hardware only.
      checks.identity-kerberos-vm = pkgs.testers.runNixOSTest {
        name = "identity-kerberos";
        nodes.krb =
          { pkgs, ... }:
          let
            suffix = "dc=example,dc=org";
            certs = "${pkgs.path}/nixos/tests/common/acme/server";
          in
          {
            imports = [
              nixos.hardening-pam
              nixos.services-identity
            ];
            virtualisation.memorySize = 2048;
            networking.hostName = "krb";
            networking.domain = "example.org";

            # A KDC on the same machine, as the directory's Kerberos half.
            services.kerberos_server = {
              enable = true;
              settings.realms."EXAMPLE.ORG".acl = [ ];
            };
            environment.systemPackages = [ pkgs.pamtester ];
            users.users.erin = {
              isNormalUser = true;
              password = "erin-pass";
            };

            # The test certificate is for acme.test; SSSD checks the name.
            networking.hosts."127.0.0.1" = [ "acme.test" ];
            environment.etc."ldap-test/cert.pem".source = "${certs}/acme.test.cert.pem";
            environment.etc."ldap-test/key.pem".source = "${certs}/acme.test.key.pem";

            # The bind password outside the store, as on a real device.
            systemd.tmpfiles.rules = [ "f /run/ldap-bind 0600 root root - LDAP_BIND_PW=rootpw" ];

            dawo.identity = {
              enable = true;
              domain = "example.org";
              ldapUri = "ldaps://acme.test";
              searchBase = suffix;
              bindDN = "cn=admin,${suffix}";
              bindPasswordFile = "/run/ldap-bind";
              tlsCaCertFile = "${certs}/ca.cert.pem";
              allowGroups = [ "laptop-users" ];
              kerberos = {
                realm = "EXAMPLE.ORG";
                kdc = "acme.test";
                keytabFile = "/var/lib/host.keytab";
                spnegoHosts = [ "acme.test" ];
              };
            };

            services.openldap = {
              enable = true;
              urlList = [ "ldaps:///" ];
              settings = {
                attrs = {
                  olcTLSCACertificateFile = "/etc/ldap-test/cert.pem";
                  olcTLSCertificateFile = "/etc/ldap-test/cert.pem";
                  olcTLSCertificateKeyFile = "/etc/ldap-test/key.pem";
                  olcTLSVerifyClient = "never";
                };
                children = {
                  "cn=schema".includes = [
                    "${pkgs.openldap}/etc/schema/core.ldif"
                    "${pkgs.openldap}/etc/schema/cosine.ldif"
                    "${pkgs.openldap}/etc/schema/inetorgperson.ldif"
                    "${pkgs.openldap}/etc/schema/nis.ldif"
                  ];
                  "olcDatabase={1}mdb".attrs = {
                    objectClass = [
                      "olcDatabaseConfig"
                      "olcMdbConfig"
                    ];
                    olcDatabase = "{1}mdb";
                    olcDbDirectory = "/var/lib/openldap/db";
                    olcSuffix = suffix;
                    olcRootDN = "cn=admin,${suffix}";
                    olcRootPW = "rootpw";
                    olcAccess = [
                      "{0}to attrs=userPassword by self write by anonymous auth by * none"
                      "{1}to * by dn.exact=cn=admin,${suffix} read by * none"
                    ];
                  };
                };
              };
              declarativeContents.${suffix} =
                let
                  account = name: uid: shell: ''
                    dn: uid=${name},ou=accounts,${suffix}
                    objectClass: person
                    objectClass: posixAccount
                    userPassword: ${name}-pass
                    homeDirectory: /home/${name}
                    loginShell: ${shell}
                    uidNumber: ${toString uid}
                    gidNumber: ${toString uid}
                    cn: ${name}
                    sn: ${name}

                  '';
                in
                ''
                  dn: ${suffix}
                  objectClass: top
                  objectClass: dcObject
                  objectClass: organization
                  o: example.org

                  dn: ou=accounts,${suffix}
                  objectClass: top
                  objectClass: organizationalUnit

                  dn: cn=laptop-users,ou=accounts,${suffix}
                  objectClass: posixGroup
                  cn: laptop-users
                  gidNumber: 5000
                  memberUid: alice
                  memberUid: dave
                  memberUid: carol

                ''
                # alice and dave may log in; bob is in the directory but not
                # in the group. dave has the /bin/bash a directory usually
                # names, which NixOS does not have; carol is locked.
                + account "alice" 1201 "/run/current-system/sw/bin/bash"
                + account "bob" 1202 "/run/current-system/sw/bin/bash"
                + account "dave" 1203 "/bin/bash"
                + account "carol" 1204 "/sbin/nologin";
            };
          };

        testScript = ''
          def login(user, pw):
              return krb.execute(f"echo {pw} | pamtester login {user} authenticate acct_mgmt")[0] == 0

          krb.wait_for_unit("openldap.service")
          # The KDC database is created by hand, as in nixpkgs' own test.
          krb.succeed("kdb5_util create -s -r EXAMPLE.ORG -P master_key")
          krb.succeed("systemctl restart kdc kadmind")
          krb.wait_for_unit("kdc.service")
          # Principals as the directory would have them: a user with the
          # directory password, and this host with a keytab.
          krb.succeed("kadmin.local -q 'addprinc -pw alice-pass alice@EXAMPLE.ORG'")
          krb.succeed("kadmin.local -q 'addprinc -randkey host/krb.example.org@EXAMPLE.ORG'")
          krb.succeed("kadmin.local -q 'ktadd -k /var/lib/host.keytab host/krb.example.org@EXAMPLE.ORG'")
          krb.succeed("chmod 600 /var/lib/host.keytab")
          krb.succeed("systemctl restart sssd")
          krb.wait_until_succeeds("getent passwd alice", timeout=60)

          with subtest("login gets a Kerberos ticket, through FAST armoured with the host keytab"):
              # krb5_use_fast = demand: without a working FAST armour from the
              # host keytab the login fails outright.
              assert login("alice", "alice-pass")
              krb.succeed("test -s /tmp/krb5cc_1201")

          with subtest("a wrong password is refused by the KDC"):
              assert not login("alice", "wrong")
              krb.succeed("faillock --user alice --reset")

          with subtest("the ssh client speaks GSSAPI"):
              krb.succeed("ssh -G localhost | grep -qx 'gssapiauthentication no'")
              krb.succeed("ssh -o GSSAPIAuthentication=yes -G localhost | grep -qx 'gssapiauthentication yes'")

          with subtest("the login screen waits for the KDC"):
              script = krb.succeed("systemctl show -P ExecStart dawo-wait-for-identity-provider.service | grep -o '/nix/store/[^ ;]*'").strip()
              krb.succeed(f"grep -q 'acme.test/88' {script}")
        '';
      };
    };
}
