{
  # System language, regional formats and the set of languages a user can switch
  # the desktop to.
  #
  # Two settings that people conflate and this block keeps apart. The language
  # is what the menus are written in; the regional formats are what a date, a
  # currency and a decimal separator look like. A civil servant in Amsterdam
  # reading an English desktop still wants 3 september 2026 and 1.234,56 - so
  # `systemLanguage` and `regionalFormats` are two options, not one.
  #
  # Changing the desktop language afterwards is a user action, not a rebuild: a
  # locale can only be selected in Plasma or GNOME if it was generated on the
  # device, so the block generates every language in `offer` up front. That
  # costs disk, not maintenance, and the alternative is a helpdesk ticket for a
  # thing the user could have done in a menu.
  flake.modules.nixos.localization-languages =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      cfg = config.dawo.localization;

      # The ten most spoken languages in Europe by native speakers, per the
      # list #56 names, plus nothing else: a language belongs here when a
      # deployment is likely to need it, not because the locale exists.
      #
      # `dict` is the hunspell dictionary attribute in nixpkgs. The names are
      # not uniform (fr ships variants by spelling reform rather than by
      # country, en by dialect), which is why this is a table rather than a
      # pattern applied to a locale string.
      catalogue = {
        ru = {
          locale = "ru_RU.UTF-8";
          dict = "ru_RU";
        };
        de = {
          locale = "de_DE.UTF-8";
          dict = "de_DE";
        };
        fr = {
          locale = "fr_FR.UTF-8";
          dict = "fr-moderne";
        };
        en = {
          locale = "en_US.UTF-8";
          dict = "en_US";
        };
        en_gb = {
          locale = "en_GB.UTF-8";
          dict = "en_GB-ise";
        };
        it = {
          locale = "it_IT.UTF-8";
          dict = "it_IT";
        };
        es = {
          locale = "es_ES.UTF-8";
          dict = "es_ES";
        };
        pl = {
          locale = "pl_PL.UTF-8";
          dict = "pl_PL";
        };
        uk = {
          locale = "uk_UA.UTF-8";
          dict = "uk_UA";
        };
        ro = {
          locale = "ro_RO.UTF-8";
          dict = "ro_RO";
        };
        nl = {
          locale = "nl_NL.UTF-8";
          dict = "nl_NL";
        };
      };

      known = lib.attrNames catalogue;
      localeOf = key: catalogue.${key}.locale;
      formats = localeOf cfg.options.regionalFormats;
      customKeyboard = cfg.options.keyboardLayout != "us" || cfg.options.keyboardVariant != "";
      xkbSource =
        cfg.options.keyboardLayout
        + lib.optionalString (cfg.options.keyboardVariant != "") "+${cfg.options.keyboardVariant}";
    in
    {
      options.dawo.localization = {
        enable = lib.mkEnableOption "system language, regional formats and the languages a user can switch to";

        options.systemLanguage = lib.mkOption {
          type = lib.types.enum known;
          default = "nl";
          description = ''
            Language the desktop and system messages are written in. One of
            ${lib.concatStringsSep ", " known}.

            A user can switch to any language in `offer` from the desktop
            settings afterwards; this is what a freshly imaged device starts in.
          '';
        };

        options.regionalFormats = lib.mkOption {
          type = lib.types.enum known;
          default = "nl";
          description = ''
            Country whose conventions are used for dates, times, numbers,
            currency, paper size and addresses, independent of the language.

            Kept separate from `systemLanguage` on purpose: an English-language
            desktop in the Netherlands still writes 3-9-2026 on A4.
          '';
        };

        options.timeZone = lib.mkOption {
          type = lib.types.str;
          default = "Europe/Amsterdam";
          example = "Europe/Brussels";
          description = ''
            IANA time zone. The hardware clock stays on UTC.

            With `userTimeZone` on (the default) this is only the zone a
            device starts in; with it off, the zone is fixed to this value.
          '';
        };

        options.userTimeZone = lib.mkOption {
          type = lib.types.bool;
          default = true;
          description = ''
            Let the user change the time zone, by hand or automatically (GNOME's
            "Automatic Time Zone", which needs location services on; on Plasma
            through `automaticTimeZone`). A laptop crosses time zones; a pinned
            zone made /etc/localtime read-only and the setting fail.

            Off: the zone is fixed to `timeZone` and only a rebuild changes it.
          '';
        };

        options.automaticTimeZone = lib.mkOption {
          type = lib.types.bool;
          default = false;
          description = ''
            Follow the location (geoclue) with automatic-timezoned. For Plasma,
            which has no automatic time zone of its own; GNOME has one in
            Settings. Uses a location service on the network, so off by
            default. Only with `userTimeZone`.
          '';
        };

        options.userLanguage = lib.mkOption {
          type = lib.types.bool;
          default = true;
          description = ''
            Let the user change the desktop language in Settings: every
            language in `offer` is generated, and on GNOME the chosen language
            is applied at login.

            Off: `offer` defaults to none, so only `systemLanguage` and
            `regionalFormats` exist on the device, and only a rebuild changes
            the language.
          '';
        };

        options.offer = lib.mkOption {
          type = lib.types.listOf (lib.types.enum known);
          default = if cfg.options.userLanguage then known else [ ];
          defaultText = lib.literalExpression "if userLanguage then all languages else [ ]";
          example = [
            "nl"
            "en"
          ];
          description = ''
            Languages generated on the device, and therefore selectable by a
            user without a rebuild. Defaults to all of them (none with
            `userLanguage` off).

            Trim it where the disk is tight or a deployment wants a shorter menu.
            `systemLanguage` and `regionalFormats` are always generated whether
            they are listed here or not, because a device that cannot generate
            its own locale has no working locale at all.
          '';
        };

        options.keyboardLayout = lib.mkOption {
          type = lib.types.str;
          default = "us";
          example = "us";
          description = ''
            XKB layout a device starts with, on the login screen and in the
            session. A user can add or switch layouts in the desktop settings
            afterwards, and that choice is kept.
          '';
        };

        options.keyboardVariant = lib.mkOption {
          type = lib.types.str;
          default = "";
          example = "intl";
          description = ''
            XKB variant of `keyboardLayout`. `"intl"` is US international with
            dead keys, what most Dutch users know from Windows: `'` then `e`
            gives é, `"` then `e` gives ë, `'` then a space gives `'`.
            `"altgr-intl"` keeps `'` and `"` as plain keys and puts the
            accents under AltGr.

            Empty by default, so existing devices do not change. With dead
            keys a password containing `'`, `"`, `` ` ``, `~` or `^` is typed
            differently (the key, then a space), so turning this on for
            devices already in use can lock out whoever has such a password.
            The text console and the disk passphrase prompt keep the plain
            layout for the same reason. A smart card PIN is digits and is not
            affected.
          '';
        };

        options.spellCheckers = lib.mkOption {
          type = lib.types.bool;
          default = true;
          description = ''
            Install a hunspell dictionary for every offered language, so
            spell checking follows the language the user picked rather than
            only the one the device was imaged in.
          '';
        };
      };

      config = lib.mkIf cfg.enable {
        assertions = [
          {
            assertion = cfg.options.automaticTimeZone -> cfg.options.userTimeZone;
            message = "dawo.localization.options.automaticTimeZone needs userTimeZone: a fixed zone cannot follow the location.";
          }
        ];

        time = {
          # null: timedated owns /etc/localtime, so the user can change it.
          timeZone = if cfg.options.userTimeZone then null else cfg.options.timeZone;
          hardwareClockInLocalTime = false;
        };

        # With userTimeZone, timeZone is the zone a device starts in: set once,
        # then left to the user. A marker, not /etc/localtime: with
        # time.timeZone = null NixOS already links it to UTC.
        systemd.services.dawo-initial-time-zone = lib.mkIf cfg.options.userTimeZone {
          description = "Set the initial time zone once";
          wantedBy = [ "multi-user.target" ];
          unitConfig.ConditionPathExists = "!/var/lib/dawo-localization/initial-time-zone";
          serviceConfig = {
            Type = "oneshot";
            RemainAfterExit = true;
            StateDirectory = "dawo-localization";
            ExecStart = [
              "${pkgs.systemd}/bin/timedatectl set-timezone ${cfg.options.timeZone}"
              "${pkgs.coreutils}/bin/touch /var/lib/dawo-localization/initial-time-zone"
            ];
          };
        };

        # A local, active user may change the time zone without an
        # administrator; the system clock itself stays administrator-only.
        security.polkit.extraConfig = lib.mkIf cfg.options.userTimeZone ''
          polkit.addRule(function (action, subject) {
            if (action.id == "org.freedesktop.timedate1.set-timezone"
                && subject.local && subject.active) {
              return polkit.Result.YES;
            }
          });
        '';

        services.automatic-timezoned.enable = cfg.options.automaticTimeZone;
        # geoclue may not be ready at boot (no network yet); try again.
        systemd.services.automatic-timezoned.serviceConfig = lib.mkIf cfg.options.automaticTimeZone {
          Restart = "on-failure";
          RestartSec = 30;
        };

        # GNOME stores the language a user picks in Settings in AccountsService
        # and GDM passes it on, but GNOME 50 starts the session through the
        # systemd user manager, whose LANG comes from pam_env (the system
        # language) and wins over an environment generator. This user unit
        # runs before the graphical session and gives the manager the user's
        # own choice. Plasma reads its own plasma-localerc and needs nothing,
        # so the unit is only there with GNOME.
        systemd.user.services.dawo-user-language =
          lib.mkIf (cfg.options.userLanguage && (config.dawo.desktop.gnome.enable or false))
            {
              description = "Use the language the user chose in Settings";
              wantedBy = [ "graphical-session-pre.target" ];
              before = [ "graphical-session-pre.target" ];
              serviceConfig = {
                Type = "oneshot";
                ExecStart = pkgs.writeShellScript "dawo-user-language" ''
                  lang=$(${pkgs.systemd}/bin/busctl --system get-property org.freedesktop.Accounts \
                    "/org/freedesktop/Accounts/User$(${pkgs.coreutils}/bin/id -u)" \
                    org.freedesktop.Accounts.User Language 2>/dev/null \
                    | ${pkgs.gnused}/bin/sed -n 's/^s "\(.\+\)"$/\1/p')
                  if [ -n "$lang" ]; then
                    ${pkgs.systemd}/bin/systemctl --user set-environment LANG="$lang"
                  fi
                '';
              };
            };

        # The keyboard. xkb feeds localed, which the login screens follow
        # (SDDM runs kwin with --locale1, GDM reads it). Plasma and GNOME keep
        # their own per-user setting; these are its defaults, which a user's
        # own choice overrides and keeps.
        services.xserver.xkb = {
          layout = lib.mkDefault cfg.options.keyboardLayout;
          variant = lib.mkDefault cfg.options.keyboardVariant;
        };
        environment.etc."xdg/kxkbrc" = lib.mkIf customKeyboard {
          text = ''
            [Layout]
            LayoutList=${cfg.options.keyboardLayout}
            VariantList=${cfg.options.keyboardVariant}
            Use=true
          '';
        };
        programs.dconf.profiles.user.databases = lib.mkIf customKeyboard [
          {
            settings."org/gnome/desktop/input-sources".sources = [
              (lib.gvariant.mkTuple [
                "xkb"
                xkbSource
              ])
            ];
          }
        ];

        i18n = {
          defaultLocale = localeOf cfg.options.systemLanguage;

          # Every LC_* that describes a convention rather than a language, so
          # the split promised above actually holds.
          extraLocaleSettings = {
            LC_ADDRESS = formats;
            LC_IDENTIFICATION = formats;
            LC_MEASUREMENT = formats;
            LC_MONETARY = formats;
            LC_NAME = formats;
            LC_NUMERIC = formats;
            LC_PAPER = formats;
            LC_TELEPHONE = formats;
            LC_TIME = formats;
          };

          supportedLocales = lib.unique (
            map (key: "${localeOf key}/UTF-8") (
              cfg.options.offer
              ++ [
                cfg.options.systemLanguage
                cfg.options.regionalFormats
              ]
            )
          );
        };

        environment.systemPackages = lib.optionals cfg.options.spellCheckers (
          [ pkgs.hunspell ]
          ++ (map (key: pkgs.hunspellDicts.${catalogue.${key}.dict}) (
            lib.unique (
              cfg.options.offer
              ++ [
                cfg.options.systemLanguage
                cfg.options.regionalFormats
              ]
            )
          ))
        );
      };
    };
}
