# dawo-sextant-join-gui: the desktop dialog for dawo-sextant-join. Asks for
# the console (unless the image names it) and the code, says what will
# happen, and runs the command with administrator rights through polkit.

title="Connect to Sextant"

url=${DAWO_SEXTANT_URL:-}
if [ -z "$url" ]; then
  url=$(zenity --entry --title="$title" --text="Your organisation's Sextant address:" --entry-text="https://") || exit 0
fi
case $url in https://*) ;; *)
  zenity --error --title="$title" --text="The address must start with https://" || true
  exit 1 ;;
esac
code=$(zenity --entry --title="$title" --text="The code you were given (XXXX-XXXX):") || exit 0
code=$(printf '%s' "$code" | tr -d '[:space:]')
[ -n "$code" ] || exit 0

zenity --question --title="$title" --width=420 --ok-label="Connect" --cancel-label="Cancel" \
  --text="Your organisation will manage this laptop from now on.

- It keeps your files and its disk.
- Its name changes, and its updates come from your organisation.
- You restart it once at the end.

Connect to $url?" || exit 0

log=$(mktemp)
trap 'rm -f "$log"' EXIT
# pkexec is the setuid wrapper polkit installs, never a store path.
# The status that counts is the command's, not the dialog's: join.sh exits
# 3 when the laptop joined but the switch did not finish, and pkexec exits
# 126 when the administrator prompt is dismissed.
set +e
PATH="/run/wrappers/bin:$PATH" pkexec "$DAWO_SEXTANT_JOIN" --progress "$url" "$code" 2>"$log" |
  zenity --progress --title="$title" --width=480 --auto-close --no-cancel --text="Starting..."
status=${PIPESTATUS[0]}
set -e
case $status in
  0)
    zenity --info --title="$title" --text="Connected. Restart this laptop to finish." || true
    ;;
  3)
    zenity --error --title="$title" --width=480 --text="The laptop joined, but the switch to your organisation's configuration did not finish. It keeps running as it is.

$(tail -n 5 "$log")

To try again, open a terminal and run: sudo dawo-sextant-join --resume" || true
    ;;
  126) exit 0 ;;
  *)
    zenity --error --title="$title" --width=480 --text="This laptop was not connected; nothing on it has changed.

$(tail -n 5 "$log")" || true
    ;;
esac
