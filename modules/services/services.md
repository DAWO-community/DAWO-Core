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

To connect a laptop:

1. Set `dawo.sextant.enable = true;` (and, if wanted, the console address) and
   rebuild.
2. Open "Connect to Sextant" in the application menu and enter the code, or run
   `sudo dawo-sextant-join [<console-url>] <code>` (the address is only asked
   for when `dawo.sextant.options.url` is not set).
3. Restart the laptop when it says so.

If the switch fails after the laptop joined (offline, build error), the laptop
keeps running DAWO-Core and shows up in the console; fix the cause and run
`sudo dawo-sextant-join --resume`. A wrong or used code, or a console that
refuses the laptop, is reported with the console's reason and changes nothing.

- The laptop sends `/etc/dawo/sextant-adopt.json` (disk layout, file systems,
  LUKS, boot loader, Core version and host, the switches this host sets) and
  its SSH host key. The console refuses when its fleet does not fit that disk.
- `dawo-sextant-adopt.service` builds the fleet's configuration for the
  laptop and makes it the boot default; it runs at the next restart. Once
  joined, upstream auto-update stays off in every generation built with this
  block. A generation from before it, picked in the boot menu, follows
  upstream Core again.
- For a laptop that runs upstream DAWO-Core only. Do not enable it in a
  fleet's own hosts: after the join it keeps comin off for good, the fleet's
  comin included.
- A host declares what it was installed with in
  `dawo.sextant.options.hardware` and `.layout`; the shipped hosts do.
