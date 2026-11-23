# dawo-sextant-adopt: switch this laptop from its DAWO-Core configuration to
# the one its Sextant fleet built for it (Sextant design 0022). Runs as a
# systemd unit, started by dawo-sextant-join once the laptop has joined.
#
# Steps, each safe to repeat:
#   1. read joined.json: tag, console, branch and the revision that contains
#      this device;
#   2. clone the fleet repository at that revision, authenticating with the
#      tag and the device credential through a credential helper (the
#      credential never appears in an argument list);
#   3. build the fleet's host for this tag; a failure here changes nothing;
#   4. make it the system profile and the default boot entry. It becomes the
#      running system at the next restart, with the new host name.
#
# $state/resume-at-head, left by dawo-sextant-join --resume, builds the
# branch head instead of the joined revision (for when that one no longer
# builds). It is used once and removed.

state=${DAWO_SEXTANT_STATE:-/var/lib/dawo-sextant}
joined=${DAWO_SEXTANT_JOINED:-/var/lib/sextant-agent/joined.json}
credential=${DAWO_SEXTANT_CREDENTIAL:-/var/lib/sextant-agent/credential}
work=${RUNTIME_DIRECTORY:-/run/dawo-sextant}/fleet

say() { printf '%s\n' "$*"; }

if [ ! -s "$joined" ]; then
  say "This laptop has not joined a Sextant console; nothing to do."
  exit 0
fi
if [ ! -s "$credential" ]; then
  say "This laptop joined, but its device credential ($credential) is missing; the console cannot be asked for its configuration."
  exit 1
fi

tag=$(jq -er .tag "$joined")
url=$(jq -er .url "$joined")
branch=$(jq -r '.branch // "main"' "$joined")
rev=$(jq -r '.rev // ""' "$joined")
if [ -e "$state/resume-at-head" ]; then
  rm -f "$state/resume-at-head"
  rev=""
fi
repo="${url%/}/fleet.git"

case "$tag" in
  *[!a-z0-9-]* | "") say "joined.json names an unusable tag: $tag"; exit 1 ;;
esac
case "$url" in
  https://*) ;;
  *) say "joined.json names a console that is not https://: $url"; exit 1 ;;
esac
case "$branch" in
  -* | "") say "joined.json names an unusable branch: $branch"; exit 1 ;;
esac
if [ -n "$rev" ] && ! [[ "$rev" =~ ^[0-9a-f]{40}$ ]]; then
  say "Not a full commit hash: $rev"
  exit 1
fi

say "Fetching the configuration for $tag from $url (branch $branch${rev:+, revision ${rev:0:12}})."
rm -rf "$work"
umask 077
# The helper reads the credential from its file when git asks; git keeps it
# in memory only.
export GIT_TERMINAL_PROMPT=0
helper="!f() { test \"\$1\" = get || exit 0; echo username=$tag; printf 'password=%s\n' \"\$(cat $credential)\"; }; f"
git -c protocol.allow=never -c protocol.https.allow=always \
  -c credential.helper= -c "credential.helper=$helper" clone --quiet --no-checkout --branch "$branch" "$repo" "$work"
if [ -n "$rev" ]; then
  git -C "$work" checkout --quiet --detach "$rev"
else
  git -C "$work" checkout --quiet --detach "origin/$branch"
fi
head=$(git -C "$work" rev-parse HEAD)

say "Building the fleet configuration (this downloads a full system and can take a while)."
out=$(nix --extra-experimental-features 'nix-command flakes' build --no-link --print-out-paths \
  "git+file://$work?rev=$head#nixosConfigurations.\"$tag\".config.system.build.toplevel")

# Upstream comin may still be running in this generation (its unit only
# refuses to START once the laptop has joined). Stop it, or its next poll
# could make an upstream Core generation the boot default again.
systemctl stop comin.service 2>/dev/null || true

say "Making it the system for the next start."
nix-env --profile /nix/var/nix/profiles/system --set "$out"
"$out/bin/switch-to-configuration" boot

mkdir -p "$state"
jq -n --arg tag "$tag" --arg rev "$head" --arg system "$out" --arg at "$(date -u +%FT%TZ)" \
  '{tag: $tag, rev: $rev, system: $system, at: $at}' >"$state/adopted.json"
rm -rf "$work"
say "Done. Restart this laptop to finish: it starts as $tag, managed by your organisation."
