_: {
  # SDDM display manager (BZK-themed) for the Plasma desktop. Gated on
  # dawo.desktop.plasma.enable so the display manager is paired to its desktop:
  # Plasma brings SDDM, GNOME brings GDM (see desktop-gnome). Importing this block
  # alone does nothing until Plasma is enabled.
  flake.modules.nixos.desktop-sddm-bzk =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      # Define the custom background package with the correct relative path
      background-package = pkgs.stdenvNoCC.mkDerivation {
        name = "background-image";
        src = ../../artwork/wallpapers/DAWO-achtergrond.png; # Place wallpaper.jpg in the same directory as this config file
        dontUnpack = true;
        installPhase = ''
          cp $src $out
        '';
      };
    in
    {
      config = lib.mkIf config.dawo.desktop.plasma.enable {
        services.displayManager = {
          autoLogin.enable = false;
          defaultSession = lib.mkDefault "plasma";
          sddm = {
            enable = true;
            theme = "breeze";
            extraPackages = [ pkgs.kdePackages.plasma-keyboard ];
            settings = {
              General.InputMethod = "plasma-keyboard";
              Wayland = {
                CompositorCommand = "kwin_wayland --drm --no-lockscreen --no-global-shortcuts --locale1 --inputmethod plasma-keyboard";
              };
              Theme = {
                # Enable avatars for the users displayed in SDDM.
                EnableAvatars = true;
                # set the threshold for the number of users.
                # Avatars are not shown if this threshold is exceeded.
                DisableAvatarsThreshold = 10;
              };
              Users = {
                # See https://kanidm.github.io/kanidm/master/accounts/posix_accounts_and_groups.html#gid-number-generation
                MinimumUid = 1000;
                MaximumUid = 2147483647;
                # SDDM won't display disabled users, nor ID's over 65000,
                # but one can hope for future options.
                RememberLastSession = true;
                RememberLastUser = true;
              }
              # With directory login, the login screen is for directory users.
              # Only local accounts show up in SDDM's list (SSSD does not
              # enumerate), so the break-glass `dawo` was the one account on
              # offer and the default. Hide the declared local accounts: the
              # list is then empty, Breeze shows the user name field with the
              # last user filled in, and `dawo` still logs in by typing it.
              # `dawo` is named even when it is no longer declared: with
              # mutableUsers an account made at install time stays behind.
              // lib.optionalAttrs (config.dawo.identity.enable or false) {
                HideUsers = lib.concatStringsSep "," (
                  lib.unique ([ "dawo" ] ++ lib.attrNames (lib.filterAttrs (_: u: u.isNormalUser) config.users.users))
                );
              };
            };
          };
        };

        environment.systemPackages = [
          (pkgs.writeTextDir "share/sddm/themes/breeze/theme.conf.user" ''
            [General]
            background = "${background-package}"
          '')
        ];
      };
    };
}
