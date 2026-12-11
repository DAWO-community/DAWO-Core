{ inputs, ... }:
{
  # Flatpak, for the applications that exist nowhere else. Off the beaten path
  # by design: everything that can come from nixpkgs comes from nixpkgs, because
  # that is what flake.lock covers.
  #
  # The block used to be unconditional, and it updated itself weekly and on every
  # activation. That is a second software supply chain on a device whose whole
  # argument rests on pinning, so both are now decisions a deployment makes
  # rather than things it inherits.
  flake.modules.nixos.services-flatpak =
    {
      config,
      lib,
      ...
    }:
    let
      cfg = config.dawo.flatpak;
    in
    {
      imports = [
        inputs.nix-flatpak.nixosModules.nix-flatpak
      ];

      options.dawo.flatpak = {
        enable = lib.mkEnableOption "Flatpak, for applications that are not in nixpkgs" // {
          default = true;
        };

        autoUpdate = lib.mkOption {
          type = lib.types.bool;
          default = false;
          description = ''
            Let Flatpak update its own applications, weekly and on every
            activation.

            Off by default. What arrives this way is not in `flake.lock`, is not
            reviewed, and does not roll back with the generation, so a
            deployment that turns it on is choosing a second update path
            alongside comin. A deployment that ships Flatpak applications
            probably wants exactly that; one that ships none gains nothing.
          '';
        };

        userInstalls = lib.mkOption {
          type = lib.types.bool;
          default = false;
          description = ''
            Let users install Flatpak applications themselves, from Flathub,
            in Discover or with `flatpak install --user`, without an
            administrator.

            They go into the user's own installation
            (`~/.local/share/flatpak`). nix-flatpak manages only the system
            installation, so these survive reboots and updates; the system
            installation stays exactly what `services.flatpak.packages` says.
            Every account gets a user-level Flathub remote, and the system
            Flathub remote is dropped unless the deployment sets
            `services.flatpak.remotes` itself, so Discover offers the user
            installation only and never asks for an administrator. The
            Wayland-only override is applied to the user installation too.

            Off by default, for the reason `autoUpdate` is: what users install
            this way is outside `flake.lock`, not reviewed, and does not roll
            back with the generation. Flatpak updates it on its own schedule
            through Discover.
          '';
        };
      };

      config = lib.mkIf cfg.enable {
        services.flatpak = {
          enable = true;
          uninstallUnmanaged = true;
          update.onActivation = cfg.autoUpdate;
          update.auto = {
            enable = cfg.autoUpdate;
            onCalendar = "weekly";
          };
          overrides = {
            global = {
              # Wayland only. An X11 socket lets an application read every other
              # window's input, which takes the sandbox apart from the inside.
              Context.sockets = [
                "wayland"
                "!x11"
                "!fallback-x11"
              ];
            };
          };
          # Prefer packages from NixOS; this is for what has no other source.
          packages = [
          ];
          # With user installs, the system installation offers nothing unless
          # the deployment adds remotes itself (a plain definition replaces
          # this default).
          remotes = lib.mkIf cfg.userInstalls (lib.mkDefault [ ]);
        };

        # A Flathub remote and the Wayland-only override in each user's own
        # installation, at every login, before the session starts. The remote
        # comes from the repository file in this tree, so it needs no network.
        systemd.user.services.dawo-flatpak-user = lib.mkIf cfg.userInstalls {
          description = "Flathub and the Wayland-only override for user installs";
          wantedBy = [ "default.target" ];
          serviceConfig = {
            Type = "oneshot";
            RemainAfterExit = true;
          };
          path = [ config.services.flatpak.package ];
          script = ''
            set -eu
            flatpak remote-add --user --if-not-exists flathub ${./flathub.flatpakrepo}
            flatpak override --user --socket=wayland --nosocket=x11 --nosocket=fallback-x11
          '';
        };
      };
    };
}
