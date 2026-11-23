# dawo-sextant-join-gui: the desktop dialog for dawo-sextant-join. Asks for
# the console (unless the image names it) and the code, says what will
# happen, and runs the command with administrator rights through polkit.

title="Connect to Sextant"

url=${DAWO_SEXTANT_URL:-}
if [ -z "$url" ]; then
  url=$(zenity --entry --title="$title" --text="Your organisation's Sextant address:" --entry-text="https://") || exit 0
fi
code=$(zenity --entry --title="$title" --text="The code you were given (XXXX-XXXX):") || exit 0
[ -n "$code" ] || exit 0

zenity --question --title="$title" --width=420 --ok-label="Connect" --cancel-label="Cancel" \
  --text="Your organisation will manage this laptop from now on.

- It keeps your files and its disk.
- Its name changes, and its updates come from your organisation.
- You restart it once at the end.

Connect to $url?" || exit 0

log=$(mktemp)
trap 'rm -f "$log"' EXIT
status=0
# pkexec is the setuid wrapper polkit installs, never a store path.
PATH="/run/wrappers/bin:$PATH" pkexec "$DAWO_SEXTANT_JOIN" --progress "$url" "$code" 2>"$log" |
  zenity --progress --title="$title" --width=480 --auto-close --no-cancel --text="Starting..." ||
  status=$?
if [ "$status" -eq 0 ]; then
  zenity --info --title="$title" --text="Connected. Restart this laptop to finish." || true
else
  zenity --error --title="$title" --width=480 --text="This laptop was not connected:

$(tail -n 5 "$log")" || true
fi
