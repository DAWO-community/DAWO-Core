# Two ways to provision a laptop

DAWO-Core installs in one of two ways. Both end in the same system; they
differ in setup effort and in how well they scale.

| | USB stick | Inspoelstraat (PXE) |
|---|---|---|
| Setup | build one ISO, write it to a stick | a station with its own switch, PXE, a binary cache |
| Per laptop | boot the stick, run `sudo dawo-install`, type the disk passphrase | boot from the network; the station installs, many at once |
| Network | none needed: the ISO carries the whole system | only the station needs the internet |
| Good for | a few laptops, a laptop without a wired port, and setting up the inspoelstraat station itself | batches: a dozen laptops or more |
| Runbook | below | [Provisioning on the wiki](https://codeberg.org/DAWO/DAWO-Core/wiki/Provisioning) |

## USB stick

The offline ISO contains the full closure of one host, so it installs
without a network and without a binary cache.

```sh
# build the stick for a host listed in offlineTargets
# (modules/flake-parts/offline-iso.nix; in an overlay: your own host)
nix build .#installer-iso-<host>
# write it to the stick (check the device name first; this wipes it)
sudo dd if=result/iso/*.iso of=/dev/sdX bs=4M status=progress conv=fsync
```

On the laptop: boot from the stick, run `sudo dawo-install`, choose the
disk and give the disk passphrase. After the restart the laptop boots
into the installed system.

A laptop without a wired port (the EliteBook 835 G8 has none) installs
the same way; for later deployments over the network, a USB-C dongle or
wifi is enough.

## Inspoelstraat

The station images laptops over PXE on its own switch, so the location's
network (which often isolates clients) does not matter, and it serves the
system from its local cache, so each laptop after the first is quick.
The station itself is installed from a USB stick.

What the station runs and the steps per batch are on the
[wiki](https://codeberg.org/DAWO/DAWO-Core/wiki/Provisioning), where they can
change with the tooling without a core release.
