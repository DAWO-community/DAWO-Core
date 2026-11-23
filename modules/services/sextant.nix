{ inputs, ... }:
{
  # Sextant agent, opt-in (dawo.sextant). A DAWO-Core laptop runs on its own
  # and follows upstream Core; with this block on it can later be connected
  # to a Sextant console with a join code and is then taken over in place:
  # it keeps its disk and becomes a managed device of that fleet (Sextant
  # design 0022).
  #
  # What it adds:
  #   - the agent, idle until the laptop joins (it starts when join's answer
  #     lands in /var/lib/sextant-agent/joined.json);
  #   - /etc/dawo/sextant-adopt.json, written from this configuration: the
  #     disk layout, file systems, LUKS containers, boot loader, the Core
  #     version and host, and the settings this host makes. The agent checks
  #     it against the mounted disk and sends it with the code;
  #   - `dawo-sextant-join`, the command, and a desktop entry that asks for
  #     the code (administrator rights through polkit);
  #   - the switch to the fleet's configuration (dawo-sextant-adopt.service),
  #     run as a unit so restarting services cannot cut it off;
  #   - once joined, upstream comin stays off in every generation built
  #     with this block: the fleet's own comin takes over after the switch.
  #     A generation from before the block knows nothing of the join; picked
  #     in the boot menu, it follows upstream Core again.
  flake.modules.nixos.services-sextant =
    {
      config,
      lib,
      options,
      pkgs,
      hostConfig,
      ...
    }:
    let
      cfg = config.dawo.sextant;
      agent = config.services.sextant-agent.package;

      stateDir = "/var/lib/dawo-sextant";
      joined = "/var/lib/sextant-agent/joined.json";
      reportFile = "/etc/dawo/sextant-adopt.json";

      diskTypes = [
        "btrfs"
        "ext4"
        "xfs"
        "vfat"
      ];
      mounts = lib.filter (
        fs: lib.elem fs.fsType diskTypes && (fs.device or null) != null && lib.hasPrefix "/dev/" fs.device
      ) (lib.attrValues config.fileSystems);
      lanzaboote = config.boot.lanzaboote.enable or false;

      # The settings this host makes, as the console's catalog names them
      # (the dawo.* path without "dawo."): every switch that differs from its
      # default. The console keeps only the names its catalog knows and never
      # takes a secret from a laptop.
      settings =
        let
          # Collect every option first and pick the switches after: collect
          # descends into whatever its predicate rejects, and an option that
          # is not a switch is a deep structure.
          switches = lib.filter (o: (o.type.name or "") == "bool") (
            lib.collect lib.isOption (
              removeAttrs options.dawo [
                "sextant"
                "autoUpdate"
              ]
            )
          );
          entry =
            o:
            let
              value = builtins.tryEval o.value;
              default = o.default or false;
            in
            lib.optional (value.success && o.isDefined && value.value != default) {
              name = lib.removePrefix "dawo." (lib.showOption o.loc);
              inherit (value) value;
            };
        in
        lib.listToAttrs (lib.concatMap entry switches);

      release = lib.splitString "\n" config.environment.etc."dawo/release".text;
      releaseField =
        key:
        let
          line = lib.findFirst (l: lib.hasPrefix "${key}=" l) "" release;
        in
        lib.removePrefix "${key}=" line;

      report = {
        os = "dawo-core";
        coreVersion = releaseField "release";
        coreRev = releaseField "flake-rev";
        coreHost = hostConfig.name;
        coreHardware = cfg.options.hardware;
        layout = cfg.options.layout;
        fileSystems = map (fs: {
          inherit (fs) mountPoint device fsType;
          options = fs.options or [ ];
        }) mounts;
        luks = lib.mapAttrsToList (name: l: {
          inherit name;
          inherit (l) device;
        }) config.boot.initrd.luks.devices;
        swap = map (s: s.device) config.swapDevices;
        boot = {
          loader = if lanzaboote then "lanzaboote" else "systemd-boot";
          esp = config.boot.loader.efi.efiSysMountPoint;
        };
        secureBoot = lanzaboote;
        inherit settings;
      };

      adopt = pkgs.writeShellApplication {
        name = "dawo-sextant-adopt";
        runtimeInputs = [
          pkgs.coreutils
          pkgs.git
          pkgs.jq
          pkgs.systemd
          config.nix.package
        ];
        text = builtins.readFile ./sextant/adopt.sh;
      };

      join = pkgs.writeShellApplication {
        name = "dawo-sextant-join";
        runtimeInputs = [
          pkgs.coreutils
          pkgs.gnused
          pkgs.jq
          pkgs.systemd
          agent
        ];
        runtimeEnv = {
          DAWO_SEXTANT_REPORT = reportFile;
          DAWO_SEXTANT_STATE = stateDir;
          DAWO_SEXTANT_URL = lib.optionalString (cfg.options.url != null) cfg.options.url;
        };
        text = builtins.readFile ./sextant/join.sh;
      };

      gui = pkgs.writeShellApplication {
        name = "dawo-sextant-join-gui";
        runtimeInputs = [
          pkgs.coreutils
          pkgs.zenity
        ];
        runtimeEnv = {
          DAWO_SEXTANT_URL = lib.optionalString (cfg.options.url != null) cfg.options.url;
          DAWO_SEXTANT_JOIN = lib.getExe join;
        };
        # pkexec comes from the wrapper polkit installs (setuid), never the store.
        text = builtins.readFile ./sextant/join-gui.sh;
      };

      # The polkit action names the command, so the password prompt says what
      # it is for, and only an administrator (wheel) can answer it.
      polkitAction = pkgs.writeTextDir "share/polkit-1/actions/nl.dawo.sextant.join.policy" ''
        <?xml version="1.0" encoding="UTF-8"?>
        <!DOCTYPE policyconfig PUBLIC "-//freedesktop//DTD PolicyKit Policy Configuration 1.0//EN"
          "http://www.freedesktop.org/standards/PolicyKit/1/policyconfig.dtd">
        <policyconfig>
          <vendor>DAWO</vendor>
          <action id="nl.dawo.sextant.join">
            <description>Connect this laptop to Sextant</description>
            <message>Connecting this laptop to your organisation's Sextant needs an administrator.</message>
            <defaults>
              <allow_any>no</allow_any>
              <allow_inactive>no</allow_inactive>
              <allow_active>auth_admin</allow_active>
            </defaults>
            <annotate key="org.freedesktop.policykit.exec.path">${lib.getExe join}</annotate>
          </action>
        </policyconfig>
      '';

      desktopItem = pkgs.makeDesktopItem {
        name = "dawo-sextant-join";
        desktopName = "Connect to Sextant";
        comment = "Let your organisation manage this laptop";
        exec = lib.getExe gui;
        icon = "preferences-system";
        categories = [
          "System"
          "Settings"
        ];
      };
    in
    {
      imports = [ inputs.sextant.nixosModules.agent ];

      options.dawo.sextant = {
        enable = lib.mkOption {
          type = lib.types.bool;
          default = false;
          description = ''
            Whether to enable the Sextant agent, so this laptop can later be
            connected to a Sextant console with a join code.

            This is for a laptop that runs upstream DAWO-Core. Do not enable
            it in a fleet's own host configuration: once the laptop has
            joined, this block keeps comin off for good, so the fleet's own
            updates would stop too.
          '';
        };
        options.url = lib.mkOption {
          type = lib.types.nullOr lib.types.str;
          default = null;
          example = "https://sextant.example.org";
          description = ''
            The organisation's Sextant console. Set, the join asks only for the
            code; null, it asks for the address too.
          '';
        };
        options.hardware = lib.mkOption {
          type = lib.types.str;
          default = "";
          example = "hardware-lenovo-t495s";
          description = ''
            The Core hardware block this host was installed with. The console
            picks the hardware profile that names it.
          '';
        };
        options.layout = lib.mkOption {
          type = lib.types.str;
          default = "";
          example = "disko-single-nvme-luks";
          description = ''
            The disk layout this host was installed with. The fleet that takes
            the laptop over must use the same one; its console checks.
          '';
        };
        options.desktopEntry = lib.mkOption {
          type = lib.types.bool;
          default = true;
          description = "Offer \"Connect to Sextant\" in the desktop's application menu.";
        };
      };

      config = lib.mkIf cfg.enable {
        assertions = [
          {
            assertion = cfg.options.layout != "";
            message = "dawo.sextant: set dawo.sextant.options.layout to the disk layout this host was installed with (e.g. disko-single-nvme-luks); a console cannot take the laptop over without it.";
          }
          {
            assertion = cfg.options.url == null || lib.hasPrefix "https://" cfg.options.url;
            message = "dawo.sextant.options.url must start with https://.";
          }
          {
            assertion = lib.any (fs: fs.mountPoint == "/") mounts;
            message = "dawo.sextant: the root file system is not on a disk device this block can describe.";
          }
        ];

        # Idle until the laptop joins: tag and url come from joined.json.
        services.sextant-agent.enable = true;

        environment.etc."dawo/sextant-adopt.json".text = builtins.toJSON report;

        environment.systemPackages = [
          join
          polkitAction
        ]
        ++ lib.optionals cfg.options.desktopEntry [
          gui
          desktopItem
        ];

        systemd.services.dawo-sextant-adopt = {
          description = "Switch this laptop to its Sextant fleet configuration";
          unitConfig.ConditionPathExists = joined;
          after = [ "network-online.target" ];
          wants = [ "network-online.target" ];
          path = [ "/run/current-system/sw" ];
          environment = {
            DAWO_SEXTANT_STATE = stateDir;
            DAWO_SEXTANT_JOINED = joined;
            DAWO_SEXTANT_CREDENTIAL = config.services.sextant-agent.credentialFile;
          };
          serviceConfig = {
            Type = "oneshot";
            ExecStart = lib.getExe adopt;
            StateDirectory = "dawo-sextant";
            StateDirectoryMode = "0700";
            RuntimeDirectory = "dawo-sextant";
            RuntimeDirectoryMode = "0700";
            # A fleet build downloads and builds a system; give it the time.
            TimeoutStartSec = "2h";
          };
        };

        # Once joined, every generation built with this block stops following
        # upstream Core; a generation from before it does not know to. The
        # fleet configuration brings its own comin (and leaves this block off).
        systemd.services.comin = lib.mkIf (config.services.comin.enable or false) {
          unitConfig.ConditionPathExists = "!${joined}";
        };
      };
    };
}
