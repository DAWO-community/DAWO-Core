{
  inputs = {
    # NOTE (sovereignty roadmap): all inputs below should be fetched from either
    # channels.nixos.org for nixpkgs and code.overheid.nl for the rest.
    # We can mirror any remote repo on code.overheid.nl.
    nixpkgs.url = "https://channels.nixos.org/nixos-26.05/nixexprs.tar.zst";
    nixpkgs-unstable.url = "https://channels.nixos.org/nixpkgs-unstable/nixexprs.tar.zst";
    nix-flatpak.url = "git+https://code.overheid.nl/DAWO/mirror-nix-flatpak";
    nix-maid.url = "git+https://code.overheid.nl/DAWO/mirror-nix-maid";
    # nix-maid resolves maid.kconfig.package through npins rather than a flake
    # input, so that fetch sits outside our lock and reaches the live network on
    # every eval. When viperML moved kconfig-declarative from GitHub to Codeberg
    # the old URL began to 404 and every device configuration here stopped
    # evaluating, with nothing in this repository having changed. Pin it here so
    # it is in flake.lock like everything else and an upstream move is a lock
    # bump rather than a fleet that cannot build.
    kconfig-declarative = {
      url = "git+https://code.overheid.nl/DAWO/mirror-kconfig-declarative";
      flake = false;
    };
    nixos-hardware = {
      url = "git+https://code.overheid.nl/DAWO/mirror-nixos-hardware";
      # Without this it locks its own nixpkgs, which is where the release
      # tarball in our lock comes from: a second full nixpkgs nobody asked for.
      inputs.nixpkgs.follows = "nixpkgs";
    };
    import-tree.url = "git+https://code.overheid.nl/DAWO/mirror-import-tree";
    treefmt-nix = {
      # Formatting and linting as a flake check, so style is settled by a tool
      # rather than in review. Already in the lock as a dependency of comin.
      url = "git+https://code.overheid.nl/DAWO/mirror-treefmt-nix";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    make-shell.url = "git+https://code.overheid.nl/DAWO/mirror-make-shell";
    comin = {
      url = "git+https://code.overheid.nl/DAWO/mirror-comin";
      inputs.nixpkgs.follows = "nixpkgs";
      # comin follows ours, but its own treefmt-nix does not, and that drags in
      # a third nixpkgs behind it.
      inputs.treefmt-nix.inputs.nixpkgs.follows = "nixpkgs";
    };
    flake-parts = {
      url = "git+https://code.overheid.nl/DAWO/mirror-flake-parts";
      inputs.nixpkgs-lib.follows = "nixpkgs";
    };
    deploy-rs = {
      url = "git+https://code.overheid.nl/DAWO/mirror-deploy-rs";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    disko = {
      url = "git+https://code.overheid.nl/DAWO/mirror-disko";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    home-manager = {
      url = "git+https://code.overheid.nl/DAWO/mirror-home-manager";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    lanzaboote = {
      # master: v1.0.0 still sets boot.bootspec.enable, removed in nixpkgs 26.05.
      url = "git+https://code.overheid.nl/DAWO/mirror-lanzaboote";
      # Optional but recommended to limit the size of your system closure.
      inputs.nixpkgs.follows = "nixpkgs";
      inputs.rust-overlay.follows = "rust-overlay";
    };
    rust-overlay = {
      url = "git+https://code.overheid.nl/DAWO/mirror-rust-overlay";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    agenix = {
      url = "git+https://code.overheid.nl/DAWO/mirror-agenix";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    # Offline install stick builder (modules/flake-parts/offline-iso.nix). We
    # consume its nix/lib.nix as source and assemble the ISO inside our own
    # flake, so the packages keep the installer-iso-<host> names and the live
    # installer is evaluated against OUR nixpkgs pin. flake = false: we need
    # only the source tree, not their flake outputs (which would drag their
    # determinate/target inputs into our lock). Pinned by flake.lock like any
    # other input.
    nix-offline-iso = {
      url = "git+https://code.overheid.nl/DAWO/mirror-nix-offline-iso";
      flake = false;
    };
    # The Sextant agent, for the opt-in dawo.sextant block: a laptop can be
    # connected to a Sextant console later and taken over in place. A fleet
    # repository that consumes the core points this at its own Sextant
    # (dawo.inputs.sextant.follows = "sextant"), so one agent module exists.
    sextant = {
      # Sextant main on Codeberg: adoption (design 0022) is merged there but
      # not yet in a release tag. Move to ?ref=refs/tags/<release> once one
      # contains it; the lock pins the exact revision either way.
      url = "git+https://code.overheid.nl/DAWO/mirror-DAWO-Sextant";
      # Follows Core's nixpkgs: Core only uses the agent (Rust), which builds
      # against it, so the laptop gets no second nixpkgs. Sextant's console
      # and installer need their own Go patch on Sextant's nixpkgs; Core
      # never builds those.
      inputs.nixpkgs.follows = "nixpkgs";
      inputs.disko.follows = "disko";
    };
  };
  outputs = inputs: inputs.flake-parts.lib.mkFlake { inherit inputs; } (inputs.import-tree ./modules);
}
