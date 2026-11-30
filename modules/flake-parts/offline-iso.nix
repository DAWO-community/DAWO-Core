# modules/flake-parts/offline-iso.nix
#
# The offline install stick, v4. Builds on pete3n/nix-offline-iso
# (flake input `nix-offline-iso`, pinned by flake.lock). This REPLACES the
# BerriJ/nixos-installer-based v3 module in full and keeps the file path and
# the package names, so the run book and CI (.forgejo/workflows/generate-iso.yaml)
# are unchanged:
#
#   nix build .#installer-iso-dawo-generic-x86
#
# How we consume it: nix-offline-iso is a self-contained installer flake meant
# to be built with --override-input target-... path:<your flake>. We do not
# build their flake; we import their nix/lib.nix as source and assemble the
# installer system inside OUR flake via nixosSystem, so the live ISO is
# evaluated against OUR nixpkgs (26.05) and stays in our store world, exactly
# like the baked host closure. Their lib is internal API (same bet v3 made on
# BerriJ's iso/), survivable via the flake.lock pin; re-check on every bump.
#
# What the stick carries (all of it upstream's bake, none of it hand-rolled):
#   - the host's pre-built config.system.build.toplevel and .diskoScript,
#     staged into the live store (mkFlakeTargetBake.extraStoreContents),
#   - the host flake's whole source tree at /iso/nix-cfg with its flake.lock
#     repinned so every input resolves to a store path that is also baked
#     (inputSources) — this is upstream's fix for the provenance drift that
#     killed our v2 design: re-evaluating the baked config offline reproduces
#     the baked store paths exactly, because the lock pins them,
#   - the stock installation-cd-minimal console base, empty substituters on
#     the live daemon (a missing path fails loudly, never hangs on a fetch),
#     root console + ssh with a known live password, and the `offline-install`
#     CLI (upstream's cli/offline-install.sh).
#
# What OUR front end is: dawo-install, the one-command installer. It asks
# exactly ONE question — the fleet LUKS passphrase, written mode 600 to the
# host's dawo.disk.luks.passwordFile (/run/dawo-luks.key by default; the
# layout disko-single-nvme-luks reads it from there; upstream's script knows
# nothing about LUKS keys) — checks every declared disk is present, then execs
# `offline-install --host <host>`. From there upstream drives the install
# unattended except its own "Type YES" wipe confirmation: re-evaluate the baked
# flake offline, run the baked diskoScript, nixos-install --system with the
# baked toplevel (--no-root-passwd --no-channel-copy), seed /etc/nixos with
# the baked config and the input sources into the target store, and verify
# the installed store by read-back. No network at any step.
#
# Run book (per stick, e.g. host dawo-generic-x86):
#
#   Build (online machine):
#     nix build .#installer-iso-dawo-generic-x86
#     dd the result to a USB stick
#
#   Boot the stick, log in at the console (root / "nixos", or ssh in).
#
#   Install, one command:
#     sudo dawo-install
#   It asks exactly one question: the LUKS passphrase (install-time unlock
#   key, NO trailing newline, written mode 600 to /run/dawo-luks.key; a
#   pre-created non-empty file is used as-is, so scripted installs skip the
#   prompt). Everything after is delegated to offline-install, whose only
#   brake is its "Type YES to continue" wipe confirmation.
#
#   Post-install: unlike v3, the stick DOES seed /etc/nixos with the baked
#   flake (store-pinned lock + input sources in the target store), so the
#   machine can re-evaluate and rebuild its own config offline, and it joins
#   the fleet through the normal deploy-rs/comin flow (docs/deploy.md) for
#   anything networked. Secure Boot stays off at install time as before
#   (sbctl ceremony after).
#
# Trade-offs, stated plainly:
#   - The live ISO base is evaluated against OUR nixpkgs (26.05), not the
#     installer repo's own pin — same deliberate choice as v3: we consume
#     nix/lib.nix as a library, not their flake outputs.
#   - bakeBuildDependencies = false: the repinned lock makes the offline
#     re-eval reproduce the baked drvs, so nothing rebuilds on the client and
#     the ISO only carries runtime closures. Baking targetToplevel.drvPath
#     instead would realize every build-time output of the whole graph
#     (huge, and fragile to unrealizable outputs) — upstream documents the
#     same switch for verbatim-install targets.
#   - One ISO still carries one host (the one-host `view` below). Upstream's
#     builder bakes exactly one nixosConfiguration per ISO; pass the whole
#     self as the target instead to get a fleet-wide stick whose
#     offline-install --host menu does the picking.
#   - The live keyboard layout is forced to "us" below; the passphrase is the
#     one thing typed into this stick, so layout accuracy here is LUKS
#     accuracy.
#   - The console stays the interface: this is upstream's CLI variant
#     (installation-cd-minimal + offline-install). If a graphical installer
#     is ever wanted, that is their nixos-graphical-offline variant
#     (GNOME + Calamares), a different module wiring — note Calamares does
#     its own partitioning and would not drive our disko LUKS layout.
{
  config,
  inputs,
  lib,
  self,
  ...
}:
let
  # The stick is x86_64 only, like the fleet.
  system = "x86_64-linux";

  # Every name here gets its own stick (package installer-iso-<host>).
  # A host must declare a non-empty disko layout: the baked diskoScript is
  # the entire partition/format step, and offline-install refuses at the
  # client if a declared disk device is not present on the machine.
  offlineTargets = [
    "dawo-generic-x86"
    "dawo-generic-x86-gnome"
  ];

  pkgs = inputs.nixpkgs.legacyPackages.${system};

  # pete3n/nix-offline-iso's shared library, evaluated against our nixpkgs.
  # The input is flake = false, so inputs.nix-offline-iso is the bare source
  # path; we never evaluate their flake outputs.
  shared = import "${inputs.nix-offline-iso}/nix/lib.nix" {
    nixpkgs = inputs.nixpkgs;
    builderSource = inputs.nix-offline-iso;
  };

  # Eval-time guards: fail the ISO build, not the client.
  checkTarget =
    name:
    if !(config.flake.nixosConfigurations ? ${name}) then
      throw "offline-iso: host ${name} (offlineTargets) is not in flake.nixosConfigurations"
    else if !(config.flake.nixosConfigurations.${name}.options ? disko.devices) then
      throw "offline-iso: host ${name} does not import disko; the stick cannot partition it"
    else if config.flake.nixosConfigurations.${name}.config.disko.devices == { } then
      throw "offline-iso: host ${name} declares an empty disko.devices"
    else
      name;
  targets = map checkTarget offlineTargets;

  # The one-command installer: ONE prompt (the fleet LUKS key), a fail-fast
  # check that every disk the host's layout declares is present, then exec
  # upstream's offline-install --host <host>, which re-evaluates the baked
  # flake offline (store-pinned lock -> identical store paths), runs the
  # baked diskoScript, nixos-installs the baked toplevel, seeds /etc/nixos,
  # and verifies the installed store. The disk name->device lines are baked
  # in at ISO build time; this stick installs exactly one host, so the
  # passphrase is the only runtime choice left.
  dawoInstall =
    hostName:
    let
      host = config.flake.nixosConfigurations.${hostName};
      # Where the host's disko layout reads its install-time LUKS key
      # (dawo.disk.luks.passwordFile, root-only tmpfs by default).
      keyFile = lib.attrByPath [ "dawo" "disk" "luks" "passwordFile" ] "/run/dawo-luks.key" host.config;
      keyArg = lib.escapeShellArg keyFile;
      diskLines = lib.concatStringsSep "\n" (
        lib.mapAttrsToList (name: d: "${name} ${d.device}") host.config.disko.devices.disk
      );
    in
    pkgs.writeShellApplication {
      name = "dawo-install";
      runtimeInputs = [
        pkgs.util-linux # lsblk
        # offline-install itself is on PATH via the installer module's
        # environment.systemPackages; it brings nix, nixos-install-tools,
        # cryptsetup etc. as its own runtimeInputs.
      ];
      text = ''
                die() {
                  echo "dawo-install: $*" >&2
                  exit 1
                }

                [ "$(id -u)" -eq 0 ] || die "must run as root (try: sudo dawo-install)"

                echo "DAWO offline installer for ${hostName}"
                echo
                lsblk --nodeps --output NAME,SIZE,TYPE,MODEL 2>/dev/null || true
                echo

                # The layout reads its install-time key from ${keyFile}; NO
                # trailing newline (printf '%s'). An existing non-empty file is
                # used as-is, so scripted installs can pre-create it instead of
                # answering prompts.
                if [ -s ${keyArg} ]; then
                  echo "Using the existing key file:" ${keyArg}
                else
                  while true; do
                    read -r -s -p "LUKS passphrase (install-time unlock key): " pw1
                    echo >&2
                    read -r -s -p "Repeat passphrase: " pw2
                    echo >&2
                    if [ -z "$pw1" ]; then
                      echo "Empty passphrase; try again." >&2
                    elif [ "$pw1" = "$pw2" ]; then
                      break
                    else
                      echo "Passphrases differ; try again." >&2
                    fi
                  done
                  # umask 077 for the key file only, in a subshell: left set,
                  # it also applied to the disko script below, which created
                  # the btrfs subvolumes 0700. /nix was then closed to every
                  # user but root, and dbus, networkd and the display
                  # manager's greeter could not start (black screen after
                  # the LUKS prompt, found on an HP EliteBook 835 G8).
                  (
                    umask 077
                    printf '%s' "$pw1" > ${keyArg}
                  )
                  unset pw1 pw2
                fi
                echo

                # Every disk this host's disko layout declares, checked BEFORE
                # anything wipes. A missing device dies here with the layout
                # name, not mid-partition (and before offline-install's
                # multi-minute offline re-evaluation).
                echo "Disk(s) declared by ${hostName}'s layout:"
                missing=0
                while read -r name dev; do
                  [ -n "$name" ] || continue
                  echo "  $name: $dev"
                  if [ ! -b "$dev" ]; then
                    echo "    not a block device on this machine" >&2
                    missing=1
                  fi
                done <<'EOF'
        ${diskLines}
        EOF
                [ "$missing" -eq 0 ] || die "a declared disk is missing; fix the host or the machine"

                echo
                echo "Delegating to offline-install --host ${hostName} (offline re-eval of"
                echo "the baked flake, baked diskoScript, nixos-install of the baked"
                echo "toplevel). Its 'Type YES' prompt is the wipe confirmation."
                echo
                exec offline-install --host ${hostName}
      '';
    };

  isoFor =
    hostName:
    let
      host = config.flake.nixosConfigurations.${hostName};

      # One-host view of this flake. mkFlakeTargetBake bakes exactly one
      # nixosConfiguration's closure into the ISO, and the baked /iso/nix-cfg
      # (a copy of this view's source with the store-pinned lock) exposes
      # exactly this host to offline-install --host. Hand the unfiltered
      # self in instead for a fleet-wide stick.
      view = self // {
        nixosConfigurations = {
          ${hostName} = host;
        };
      };

      bake = shared.mkFlakeTargetBake {
        inherit system;
        targetFlake = view;
        variantName = "dawo-offline-${hostName}";
        # Verbatim install: the repinned lock reproduces the baked drvs, so
        # nothing rebuilds on the client. The input SOURCES are always baked
        # (inputSources) so the offline re-eval resolves; the build closure
        # is not (see header trade-offs).
        bakeBuildDependencies = false;
      };

      # Provenance pin: the baked config is re-evaluated at install time as a
      # PATH flake, where self has no rev — but the ISO-build-time eval ran as
      # a git flake and dawo-version baked self's rev into
      # system.configurationRevision / /etc/dawo/release. That alone drifts
      # the toplevel drv off the baked one, and the offline install then tries
      # to rebuild everything from source (the ftpmirror.gnu.org bash fetch).
      # Write the exact rev the build-time eval saw into the baked source;
      # dawo-version prefers this file, so both evals produce identical drvs.
      cfgDir = pkgs.runCommand "dawo-offline-cfg-${hostName}" { } ''
        cp -rT ${bake.flakeCfgDir} $out
        chmod -R u+w $out
        printf '%s' ${lib.escapeShellArg (self.rev or self.dirtyRev or "dirty")} > $out/.dawo-flake-rev
      '';
    in
    inputs.nixpkgs.lib.nixosSystem {
      inherit system;
      modules = [
        # Live daemon offline: empty substituters/registry, flakes on. A
        # missing store path fails loudly instead of hanging on a fetch.
        shared.offlineNixModule

        # Stock console base (installation-cd-minimal).
        shared.baseCliInstaller

        # Upstream's CLI installer environment: offline-install +
        # partition-help + cryptsetup/lvm2/tmux, root password "nixos",
        # sshd with root login, the seed-nix-cfg boot service (copies
        # /iso/nix-cfg to /tmp/nix-cfg), plus OUR front end.
        (shared.mkOfflineCliInstallerModule {
          extraPackages = _pkgs: [
            (dawoInstall hostName)
          ];
        })

        # The ISO image itself: /iso/nix-cfg = the target flake source with
        # the store-pinned lock (plus .dawo-flake-rev, see cfgDir above); the
        # live store additionally carries the baked toplevel, diskoScript and
        # every flake input source.
        (shared.mkIsoModule {
          cfgDir = cfgDir;
          extraStoreContents = bake.extraStoreContents;
        })

        {
          # Live-session keyboard: force "us" — the passphrase is the one
          # thing typed into this stick, so layout accuracy here is LUKS
          # accuracy.
          console.keyMap = "us";

          # Console login hint: point at OUR front end, not upstream's
          # partition-then-offline-install steps (dawo-install writes the
          # LUKS key and delegates to offline-install --host itself).
          # Upstream sets users.motd with mkForce (priority 50), so this
          # needs a stronger override to win.
          users.motd = lib.mkOverride 10 ''
            DAWO offline installer for ${hostName}

            To install, run:

              sudo dawo-install

            It asks for the LUKS passphrase, checks the disk(s), and then
            hands over to offline-install; type YES there to wipe and install.
          '';
        }
      ];
    };
in
{
  # One stick per offline target:
  #   nix build .#installer-iso-dawo-generic-x86
  flake.packages.${system} = lib.genAttrs (map (host: "installer-iso-${host}") targets) (
    name: (isoFor (lib.removePrefix "installer-iso-" name)).config.system.build.isoImage
  );
}
