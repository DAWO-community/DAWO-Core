{ inputs, ... }:
{
  # Build provenance + on-device proof. Bakes the flake revision into the system
  # (system.configurationRevision, shown by `nixos-version --configuration-revision`)
  # and ships `dawo-proof`: a fastfetch panel (flake rev + desktop) plus a short
  # verification log. Run it on an installed machine and screenshot it to prove,
  # per device, exactly which flake commit + package set is running. neofetch is
  # archived upstream; fastfetch is its maintained successor.
  flake.modules.nixos.environment-dawo-version =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      # Human-readable release name, cut as a git tag on the release commit. The
      # flake rev below is the exact provenance; this is the friendly version a
      # user or support desk reads off the device.
      #
      # Read from the newest release heading in CHANGELOG.md rather than typed
      # here. It used to be a literal, and 0.1.3 shipped saying 0.1.2: cutting
      # the changelog section is the step nobody skips, this one was.
      releaseVersion =
        let
          headings = lib.filter (l: builtins.match "## [0-9]+\\.[0-9]+\\.[0-9]+( .*)?" l != null) (
            lib.splitString "\n" (builtins.readFile ../../CHANGELOG.md)
          );
        in
        if headings == [ ] then
          throw "CHANGELOG.md has no release heading (## X.Y.Z, optionally followed by a title)"
        else
          builtins.head (builtins.match "## ([0-9]+\\.[0-9]+\\.[0-9]+)( .*)?" (builtins.head headings));
      # Provenance pin for offline installs: when the flake source carries a
      # .dawo-flake-rev file (the offline ISO's baked config does), read the rev
      # from there instead of inputs.self. A git flake has rev/dirtyRev at
      # eval time, but the baked config on the stick is re-evaluated as a
      # PATH flake (no rev -> "dirty"), which would otherwise change
      # system.configurationRevision and /etc/dawo/release, drift the toplevel
      # derivation away from the baked one, and make the offline install try
      # to rebuild the world from source. The file holds exactly the value the
      # ISO-build-time eval saw, so both evals agree. Normal (non-ISO) builds
      # have no such file and keep using self rev as before.
      flakeRev =
        let
          revFile = inputs.self + "/.dawo-flake-rev";
        in
        if builtins.pathExists revFile then
          lib.removeSuffix "\n" (builtins.readFile revFile)
        else
          inputs.self.rev or inputs.self.dirtyRev or "dirty";
      nixpkgsRev = inputs.nixpkgs.rev or inputs.nixpkgs.shortRev or "unknown";
      desktop =
        if config.dawo.desktop.plasma.enable or false then
          "KDE Plasma 6"
        else if config.dawo.desktop.gnome.enable or false then
          "GNOME"
        else
          "none";

      ffConfig = pkgs.writeText "dawo-fastfetch.jsonc" (
        builtins.toJSON {
          logo.source = "nixos";
          modules = [
            "title"
            "separator"
            "os"
            "kernel"
            "uptime"
            {
              type = "de";
              key = "Desktop";
            }
            {
              type = "custom";
              format = "------------ DAWO ------------";
            }
            {
              type = "custom";
              key = "Release";
              format = releaseVersion;
            }
            {
              type = "custom";
              key = "Flake rev";
              format = flakeRev;
            }
            {
              type = "custom";
              key = "nixpkgs";
              format = nixpkgsRev;
            }
            {
              type = "custom";
              key = "Desktop block";
              format = desktop;
            }
          ];
        }
      );

      dawo-proof = pkgs.writeShellApplication {
        name = "dawo-proof";
        runtimeInputs = [ pkgs.fastfetch ];
        text = ''
          fastfetch -c ${ffConfig}
          echo
          echo "------------ verification ------------"
          echo "build:     $(readlink -f /run/current-system)"
          echo "host:      $(hostname)"
          echo "-- local accounts in wheel --"
          getent group wheel | cut -d: -f4 | tr ',' '\n' | sed 's/^/  /' || echo "  (none)"
          echo "-- agenix secrets decrypted --"
          find /run/agenix -mindepth 1 -maxdepth 1 -printf '  %f\n' 2>/dev/null || echo "  (none)"
          echo "-- hardening rules --"
          # The rules this device actually carries, from the register, rather
          # than a hand-kept list of service names. The previous version looked
          # for usbguard and auditd, which no host runs, and for a user that
          # exists in no module: it proved a configuration this repository does
          # not build.
          dawo-verify || true
          echo "-- secure boot --"
          bootctl status 2>/dev/null | grep -i 'secure boot' | sed 's/^ */  /' || true
        '';
      };
    in
    {
      system.configurationRevision = lib.mkDefault flakeRev;

      environment.etc."dawo/release".text = ''
        release=${releaseVersion}
        flake-rev=${flakeRev}
        nixpkgs-rev=${nixpkgsRev}
        nixos=${config.system.nixos.version}
        desktop=${desktop}
      '';

      environment.systemPackages = [
        pkgs.fastfetch
        dawo-proof
      ];
    };
}
