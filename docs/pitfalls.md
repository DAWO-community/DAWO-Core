# Pitfalls

Things that cost somebody hours, written down so they cost the next person
minutes. Each one is here because it actually happened, not because it might.

The pattern is the same in most of them: something reports success while being
wrong, and the wrongness is invisible until a machine somewhere behaves
differently from the machine you tested on.

## CI can be green over a core that does not evaluate

A fixed-output derivation is content addressed. Once a path exists in the
runner's store, Nix trusts it and never fetches it again, whatever happened to
the URL it came from.

So when `nix-maid` resolved a package through a tarball that later returned 404,
`main` stopped evaluating on every fresh machine while CI stayed green on the
runner that still had the tarball. Same commit, different answer, decided by the
runner's store rather than by the code.

**How to recognise it.** A failure that comes and goes across runs of code that
did not change. Compare durations: a job dying in three seconds is hitting a
missing path, one dying at thirty is getting further in.

**What to do.** Anything an evaluation reaches for is a flake input, pinned in
`flake.lock`. Where an upstream resolves something through its own mechanism,
take that dependency into our lock and pass it in. See ADR-0007.

## A dirty working tree changes every relative path

`builtins.getFlake` on a dirty git tree copies the working tree to the store, so
every relative path inside the flake resolves to a new store path. A wallpaper
that nobody touched gets a new hash because an unrelated file changed.

**How to recognise it.** A comparison that says everything changed when you
changed one thing.

**What to do.** When comparing built configurations before and after a refactor,
normalise store paths out of the comparison, or commit both sides first. And
compare the rendered data, not the hash of the toplevel: `dawo-version.nix`
stamps the flake revision into the system, so that hash moves on every commit by
design.

## comin does not advance the system profile

comin sets its own profile under `/nix/var/nix/profiles/system-profiles/comin`,
a directory that is mode 0000. `/nix/var/nix/profiles/system` keeps pointing at
the last manual `nixos-rebuild`.

So on a device that comin manages, `nixos-rebuild list-generations` names a stale
generation "Current", and `nixos-rebuild switch --rollback` rolls back to the
wrong thing.

**What to do.** Read `/run/current-system`, which is world readable and is the
truth about this boot. Roll back through the boot menu.

## The pull and the rebuild authenticate separately

A netrc gives *nix* a credential, which is what nix needs to fetch a private
flake input during a rebuild. comin does not fetch through nix: it clones the
repository itself, with its own git client and its own credential.

A deployment with a private overlay therefore authenticates for the rebuild and
not for the pull that triggers it. comin logs the failed poll at error level and
goes back to sleep, so the only symptom is a device that quietly stops moving.
A fleet sat six weeks on an old generation this way.

**Second trap behind the first.** comin hands `auth.username` to go-git as the
SSH user, where it *replaces* the user named in the URL. Its default is `comin`,
an account on no forge, so a correct deploy key still fails with

    ssh: handshake failed: ... no supported methods remain

and the error points at the key.

## Never deploy the core's own host configuration onto an overlay device

`deploy .#dawo-t495s` works, and on a device that belongs to an organisation
overlay it takes away everything the overlay added: the mesh network, the
operator's SSH keys, the open port 22, the users, the agenix secrets, comin
itself and the printers. The device is then reachable only from its own keyboard.

**What to do.** Test a core branch through the overlay, with the core input
overridden:

    nixos-rebuild test --flake "<overlay>#<host>" \
      --override-input dawo "git+https://codeberg.org/DAWO/DAWO-Core.git?ref=<branch>"

That also tests the combination that actually ships, rather than the core alone.

## An option rename can break the evaluation it is meant to protect

`lib.mkRenamedOptionModule` fails the whole evaluation when its *new* option does
not exist in that configuration. Putting all the renames in one module therefore
breaks every host that does not import every renamed block, which is most of
them, because half the blocks are opt-in.

**What to do.** Put a rename in the module that declares its target.

## Formatting caches lie about how much is unformatted

treefmt caches per file, so a first local `nix fmt` can report fewer changes than
the sandboxed `nix flake check` finds, and the check then fails on a tree you
just formatted.

**What to do.** `nix fmt -- --no-cache` before pushing.

## Plasma numbers its panels arithmetically

The desktop containment is `screen + 1`, the panel is `(screen + 1) * 100`, an
applet is that panel number plus its position, and a nested applet takes the
applet id and adds two more digits.

Worth knowing because it means a per-screen layout is one definition and a list,
not one copy per screen. It used to be five copies of about 180 lines, which is
five chances to change one and forget the rest.

**What to do when changing it.** Compare the rendered
`plasma-org.kde.plasma.desktop-appletsrc` before and after as parsed data. Two
mistakes were caught that way in one afternoon: applet ids concatenated instead
of added, and an `installPhase` mangled to `stallPhase`, which an evaluation
accepts and a build does not.

## Two branches in flight always collide in the same files

Not a trap so much as arithmetic: a changelog entry, an ADR, a module import and
a coverage claim are each added at one specific line, so any two branches that
both have one will conflict there, every time.

Three of those are handled rather than endured:

- `CHANGELOG.md` and `architecture.md` are marked `merge=union` in
  `.gitattributes`, so git keeps both sides. Safe because nothing in those files
  depends on anything else in them, and deliberately not applied to `.nix`,
  where union merge produces something that parses and means the wrong thing.
- Hardening controls arrive as rules in the register rather than as imports in
  `modules/hosts/profiles/dawo-core.nix`, so they land in a file of their own.
  That is what ADR-0010 is for; the collisions in that import list are what it
  reads like before it is finished.

`flake.lock` is the one left. Union merge cannot help with JSON, so branches that
move inputs are landed one at a time and the lock is regenerated rather than
merged by hand.

## GitHub's actions are not all portable to Forgejo

`actions/upload-artifact@v4` and `download-artifact@v4` want the v4 artifact
API. This forge does not advertise it, so the action stops with

    @actions/artifact v2.0.0+, upload-artifact@v4+ and download-artifact@v4+
    are not currently supported on GHES

which reads like a server outage and is not one. The job runs, does its work,
and throws it away at the last step.

**What to do.** Use Forgejo's own forks, by full URL so nothing depends on how
the runner resolves a bare name:

    uses: https://code.forgejo.org/forgejo/upload-artifact@v4

**How to recognise the general case.** A workflow step that fails only at the
point where it talks to the forge, with an error naming GitHub Enterprise. The
action assumed a server it is not running against.

## deploy-rs says "confirmed" after the device rolled back

A generation that cut off its own ssh (sshd only on port 2222) was deployed
to a laptop. The laptop did what it should: no confirmation arrived within
the timeout, so it rolled back and port 22 came back. The deploy-rs client
on the operator's side then printed "Deployment confirmed" anyway: its
canary confirmation reached the device after the rollback.

**What to do.** After a deploy that touches the network, ssh or
NetworkManager, check the generation on the device
(`readlink /run/current-system`) rather than trusting the client's last
line. Over wifi, deploy with `--boot` and restart: a NetworkManager
restart during activation drops the connection, and magic rollback then
undoes a good generation.

## A host profile for the wrong CPU boots to a black screen

A laptop was installed with the host of a similar-looking model (an Intel
ProBook profile, i915 only) while it was an AMD EliteBook. LUKS asked for
the passphrase, then the screen stayed black: no amdgpu, no console, not
even Ctrl+Alt+F2. The hostname said ProBook; the hardware did not.

**What to do.** Check the model before choosing a host
(`cat /sys/class/dmi/id/product_name`, or the sticker). For an unknown
model, start from `dawo-generic-x86` (generic Intel and AMD) and add a
profile later.

## The installer's umask leaked into the installed system

`dawo-install` set `umask 077` to write the key file and kept it for
disko and `nixos-install`. The new system had `/nix` at 0700: after LUKS,
nothing but root could read the store and the display manager never came
up, another black screen. Fixed in #148 (umask only around the key
file); worth knowing for any script that wraps an installer.

## fwupd does not update on battery

`fwupdmgr update` on a laptop on battery refuses quietly, so the expected
administrator prompt never appears. Plug in the power, then update.

## The first directory login needs the network for everyone

A wifi connection saved in a user's keyring is not there before that user
logs in, so the very first directory login, the one that needs the KDC,
has no network. Save the connection for all users. Also: a radio turned
off in a session stays off after a reboot, and SDDM has no control to
turn it back on; GDM does.
