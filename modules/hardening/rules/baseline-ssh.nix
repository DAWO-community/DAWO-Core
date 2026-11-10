{
  # The SSH floor, as rules. Configuration still comes from hardening/ssh.nix;
  # these carry the checks, so the device can say whether the floor actually
  # holds rather than whether an option was set. The configuration moves here
  # one subject at a time, and each move is done when the built configuration
  # does not change.
  #
  # Every check reads. None of them writes, restarts, or asks anything of the
  # network. Without sshd there is no sshd_config, and nothing to refuse.
  #
  # The greps are case-insensitive on purpose: `sshd -T` prints each keyword in
  # its canonical camel case ("PermitRootLogin no"), not in the lowercase form
  # these checks were written against. Measured on OpenSSH 10.6p2:
  #
  #   sshd -T | grep -cx  "permitrootlogin no"   -> 0
  #   sshd -T | grep -cx  "PermitRootLogin no"   -> 1
  #   sshd -T | grep -cix "permitrootlogin no"   -> 1
  flake.dawo.rules = {
    "ssh-no-root-login" = {
      title = "SSH refuses a root login";
      severity = "baseline";
      tags = [ "remote-access" ];
      compliance = [
        "bio"
        "ncsc"
      ];
      why = ''
        A shared root account over the network leaves no trace of who was there,
        and it is the first thing an untargeted scan tries.
      '';
      config = _: { };
      # grep -i: sshd -T prints the canonical spelling of each keyword, and
      # that is camel case -- "PermitRootLogin no", not "permitrootlogin no".
      # Measured with OpenSSH 10.6p2 (see the header of this file).
      verify = ''test ! -e /etc/ssh/sshd_config || sshd -T 2>/dev/null | grep -qix "permitrootlogin no"'';
    };

    "ssh-key-only-auth" = {
      title = "SSH accepts keys, not passwords";
      severity = "baseline";
      tags = [ "remote-access" ];
      compliance = [
        "bio"
        "ncsc"
      ];
      why = ''
        Password login on a roaming laptop is a brute force surface that costs
        nothing to remove, because the fleet authenticates with keys anyway.
        Console login is unaffected and still takes a password.
      '';
      config = _: { };
      verify = ''
        test ! -e /etc/ssh/sshd_config || {
          sshd -T 2>/dev/null | grep -qix "passwordauthentication no" \
            && sshd -T 2>/dev/null | grep -qix "kbdinteractiveauthentication no"
        }
      '';
    };

    "ssh-crypto-floor" = {
      title = "SSH negotiates only current ciphers, key exchange and MACs";
      severity = "baseline";
      tags = [
        "remote-access"
        "crypto"
      ];
      compliance = [ "ncsc" ];
      why = ''
        The default set carries algorithms kept for compatibility with things
        this fleet does not talk to. Naming the floor means an upgrade cannot
        quietly widen it again.
      '';
      config = _: { };
      verify = ''
        test ! -e /etc/ssh/sshd_config || {
          sshd -T 2>/dev/null | grep -qi "^ciphers .*chacha20-poly1305@openssh.com" \
            && sshd -T 2>/dev/null | grep -qi "^kexalgorithms .*curve25519-sha256" \
            && sshd -T 2>/dev/null | grep -qi "^macs .*hmac-sha2-512-etm@openssh.com"
        }
      '';
    };
  };
}
