{ config, ... }:
let
  inherit (config.flake.modules) nixos;
in
{
  perSystem =
    { pkgs, ... }:
    {
      # Directory login (dawo.identity) against a real LDAPS server: the
      # generated sssd.conf reads as intended, but whether SSSD then lets the
      # right people in, keeps the others out, and gives which shell, only
      # shows when it runs. Kerberos is not here; the keytab requirement is
      # an assertion, read at evaluation.
      checks.identity-vm = pkgs.testers.runNixOSTest {
        name = "identity";
        nodes.machine =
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
              adminUsers = [ "alice" ];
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
              return machine.execute(f"echo {pw} | pamtester login {user} authenticate acct_mgmt")[0] == 0

          def shell(user):
              return machine.succeed(f"getent passwd {user}").strip().split(":")[6]

          machine.wait_for_unit("openldap.service")
          machine.wait_for_unit("sssd.service")
          machine.wait_until_succeeds("getent passwd alice", timeout=60)

          with subtest("the bind password stays out of sssd.conf"):
              machine.fail("grep -r rootpw /etc/sssd")

          with subtest("a member of allowGroups logs in"):
              assert login("alice", "alice-pass")

          with subtest("a directory account outside allowGroups is refused"):
              assert not login("bob", "bob-pass")

          with subtest("a local account still logs in"):
              assert login("erin", "erin-pass")

          with subtest("a wrong password is refused"):
              assert not login("alice", "wrong")
              machine.succeed("faillock --user alice --reset")

          with subtest("/bin/bash from the directory becomes the laptop's bash"):
              assert shell("dave") == "/run/current-system/sw/bin/bash", shell("dave")
              assert login("dave", "dave-pass")

          with subtest("a nologin account stays nologin"):
              assert shell("carol").endswith("nologin"), shell("carol")

          with subtest("adminUsers are in the local wheel group"):
              # What a login gets: initgroups, as pam/login resolve it.
              wheel = machine.succeed("getent group wheel").strip().split(":")[2]
              assert wheel in machine.succeed("getent initgroups alice").split()[1:]
              assert wheel not in machine.succeed("getent initgroups dave").split()[1:]
        '';
      };
    };
}
