{ inputs, ... }:
{
  # Secrets via agenix, decrypted with the SSH host keys.
  flake.modules.nixos.nixos-secrets =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    {
      imports = [ inputs.agenix.nixosModules.default ];

      environment.systemPackages = [
        inputs.agenix.packages.${pkgs.stdenv.hostPlatform.system}.default
      ];

      # Host keys, also without sshd.
      services.openssh.generateHostKeys = lib.mkDefault true;
      age.identityPaths = lib.mkDefault (
        map (e: e.path) (
          lib.filter (e: e.type == "rsa" || e.type == "ed25519") config.services.openssh.hostKeys
        )
      );
    };
}
