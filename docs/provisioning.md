# Provisioning

How a laptop gets DAWO-Core. Pick by whether you manage the laptops as a fleet.

| | With Sextant (fleet) | Without a console |
|---|---|---|
| How | a join code from the console and Sextant's installation USB | the offline stick from this repository, `sudo dawo-install` |
| After install | checks in, follows its group's ring, disk phrase escrowed in the console | follows your overlay with comin, or deploy-rs |
| Batches | Sextant's imaging station | one stick per laptop |
| Good for | more than a handful of laptops | a few laptops, a test, a lab |

## With Sextant

Make a code in the console (**Add a laptop**), download the installation USB
from the same page, boot the laptop from it and give the code. One stick
serves every laptop and holds no credential. See Sextant's handbook, *Add a
laptop* and *The imaging station*.

A laptop already installed with DAWO-Core joins later without a reinstall:
`dawo.sextant.enable`, rebuild, then "Connect to Sextant" or
`sudo dawo-sextant-join <url> <code>`.

## Without a console: the offline stick

The stick carries the full closure of one host, so it installs without a
network and without a binary cache.

```sh
# a host listed in offlineTargets (modules/flake-parts/offline-iso.nix;
# in an overlay: your own host)
nix build .#installer-iso-<host>
# check the device name first; this wipes the stick
sudo dd if=result/iso/*.iso of=/dev/sdX bs=4M status=progress conv=fsync
```

On the laptop: boot from the stick, run `sudo dawo-install`, choose the disk
and give the disk passphrase. After the restart the laptop boots into the
installed system. A laptop without a wired port (the EliteBook 835 G8 has
none) installs the same way.

The wiki has the checklist per laptop and what to tell users about recovery:
https://codeberg.org/DAWO/DAWO-Core/wiki/Provisioning
