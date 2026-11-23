# Services
Daemon and system service definitions for the entire infrastructure.

## Key Files
- `services/` contains configurations for web servers, databases, metrics, etc.

## Responsibilities
- Systemd unit management.
- Container orchestrators (Docker / Podman).
- Deployment automation services.
- Monitoring stacks (Prometheus / Grafana).

## Sextant agent (opt-in)
`sextant.nix` declares `dawo.sextant`, off by default. With it on, the laptop
can be connected to a Sextant console later and is then managed by that
fleet without a reinstall:

```nix
dawo.sextant.enable = true;
dawo.sextant.options.url = "https://sextant.example.org"; # optional
```

- `dawo-sextant-join [<console-url>] <code>` as root, or "Connect to Sextant"
  in the application menu (asks for an administrator through polkit).
- The laptop sends `/etc/dawo/sextant-adopt.json` (disk layout, file systems,
  LUKS, boot loader, Core version and host, the switches this host sets) and
  its SSH host key. The console refuses when its fleet does not fit that disk.
- `dawo-sextant-adopt.service` builds the fleet's configuration for the
  laptop and makes it the boot default; it runs at the next restart. Once
  joined, upstream auto-update stays off.
- A host declares what it was installed with in
  `dawo.sextant.options.hardware` and `.layout`; the shipped hosts do.
