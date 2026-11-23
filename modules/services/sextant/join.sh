# dawo-sextant-join: connect this DAWO-Core laptop to a Sextant console with
# a join code, and switch it to the fleet's configuration (Sextant design
# 0022).
#
#   dawo-sextant-join [--name NAME] [<console-url>] <code>
#   dawo-sextant-join --resume       retry the switch, at the branch head
#
# --progress prints zenity progress lines, for the desktop dialog.

usage() {
  echo "usage: dawo-sextant-join [--name NAME] ${DAWO_SEXTANT_URL:+[}<console-url>${DAWO_SEXTANT_URL:+]} <code>" >&2
  echo "       dawo-sextant-join --resume" >&2
  exit 2
}

name="" progress="" resume=""
args=()
while [ $# -gt 0 ]; do
  case "$1" in
    --name) [ $# -ge 2 ] || usage; name=$2; shift 2 ;;
    --name=*) name=${1#--name=}; shift ;;
    --progress) progress=1; shift ;;
    --resume) resume=1; shift ;;
    -h | --help) usage ;;
    --*) echo "unknown option $1" >&2; usage ;;
    *) args+=("$1"); shift ;;
  esac
done

if [ "$(id -u)" -ne 0 ]; then
  echo "Connecting this laptop needs an administrator: run it with sudo." >&2
  exit 1
fi

step() {
  if [ -n "$progress" ]; then printf '%s\n# %s\n' "$1" "$2"; else printf '%s\n' "$2"; fi
}

# In the dialog every line of output is a progress text; in a terminal it
# is shown as it is.
show() {
  if [ -n "$progress" ]; then sed -u 's/^/# /'; else cat; fi
}

if [ -z "$resume" ]; then
  case ${#args[@]} in
    1) [ -n "${DAWO_SEXTANT_URL:-}" ] || usage; url=$DAWO_SEXTANT_URL; code=${args[0]} ;;
    2) url=${args[0]}; code=${args[1]} ;;
    *) usage ;;
  esac
  step 10 "Checking this laptop's disk and asking the console (it checks your fleet's configuration first; this can take a few minutes)."
  join_args=(join --adopt "$DAWO_SEXTANT_REPORT")
  [ -n "$name" ] && join_args+=(--name "$name")
  if ! sextant-agent "${join_args[@]}" "$url" "$code" | show; then
    echo "The laptop did not join; nothing on it has changed." >&2
    exit 1
  fi
  tag=$(jq -r .tag /var/lib/sextant-agent/joined.json)
  step 40 "Joined as $tag. Switching to your organisation's configuration."
else
  [ ${#args[@]} -eq 0 ] || usage
  [ -s /var/lib/sextant-agent/joined.json ] || { echo "This laptop has not joined yet." >&2; exit 1; }
  step 40 "Retrying the switch at the newest configuration."
  systemctl set-environment DAWO_SEXTANT_REV=
fi

# The switch runs as a unit, so a restarting service cannot cut it off.
# Its output is followed here until it ends.
journalctl --follow --output=cat --since=now --unit=dawo-sextant-adopt.service | show &
follow=$!
trap 'kill $follow 2>/dev/null || true' EXIT
status=0
systemctl start dawo-sextant-adopt.service || status=$?
[ -n "$resume" ] && systemctl unset-environment DAWO_SEXTANT_REV
sleep 1
if [ "$status" -ne 0 ]; then
  echo "The switch did not finish; the laptop keeps running DAWO-Core and is visible in the console." >&2
  echo "Fix what the console or the log above says, then run: sudo dawo-sextant-join --resume" >&2
  exit 1
fi
step 100 "Done. Restart this laptop to finish."
