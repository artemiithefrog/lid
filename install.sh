#!/bin/sh
# Installs (or, with --uninstall, removes) the lid guard LaunchDaemon.
# Run it through `lid install` / `lid uninstall`, or as root:
#   sudo sh install.sh <desired-file>
#   sudo sh install.sh --uninstall

set -eu
PATH=/usr/bin:/bin:/usr/sbin:/sbin

LABEL=com.artemiithefrog.lid-guard
SRC=$(cd "$(dirname "$0")" && pwd)
GUARD=/usr/local/libexec/lid-guard
PLIST=/Library/LaunchDaemons/$LABEL.plist
LOG=/var/log/lid-guard.log

if [ "$(id -u)" != 0 ]; then
    echo "run as root: sudo sh $0 <desired-file> | --uninstall" >&2
    exit 1
fi

if [ "${1:-}" = --uninstall ]; then
    launchctl bootout "system/$LABEL" 2>/dev/null || true
    rm -f "$PLIST" "$GUARD"
    rm -rf /var/run/lid-guard
    pmset -a disablesleep 0
    echo "lid guard removed, sleep works as usual"
    exit 0
fi

desired=${1:-}
case $desired in
    /*) ;;
    *) echo "usage: sudo sh $0 <absolute path to the desired-state file>" >&2; exit 2 ;;
esac

# Check everything before touching the running guard.
sh -n "$SRC/lid-guard"
built=$(mktemp)
trap 'rm -f "$built"' EXIT
cp "$SRC/$LABEL.plist" "$built"
plutil -insert ProgramArguments.1 -string "$desired" "$built"
plutil -insert WatchPaths.0 -string "$desired" "$built"
plutil -lint "$built" >/dev/null

launchctl bootout "system/$LABEL" 2>/dev/null || true

install -d -o root -g wheel -m 755 /usr/local/libexec
install -o root -g wheel -m 755 "$SRC/lid-guard" "$GUARD"
install -o root -g wheel -m 644 "$built" "$PLIST"
touch "$LOG"
chown root:wheel "$LOG"
chmod 644 "$LOG"

# A bootout can still be finishing; retry the bootstrap briefly.
tries=0
while ! launchctl bootstrap system "$PLIST" 2>/dev/null; do
    tries=$((tries + 1))
    if [ "$tries" -ge 5 ]; then
        launchctl bootstrap system "$PLIST" # last try, with the error shown
        break
    fi
    sleep 1
done
echo "lid guard installed: $LABEL"
