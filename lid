#!/bin/sh
# lid: keep the Mac awake with the lid closed so agents keep running.
#
#   lid on          stay awake with the lid closed (AC or battery above 20%)
#   lid off         sleep on lid close as usual
#   lid [status]    show the mode and what the guard did last
#   lid log [N]     last N guard log lines (default 20)
#   lid install     (re)install the root guard; asks for the sudo password
#   lid uninstall   remove the guard and turn sleep back on
#
# The root guard (lid-guard, run by launchd) applies the mode. See README.md.

set -eu

# Where this script really lives, so it can be symlinked into PATH.
SELF=$0
while [ -L "$SELF" ]; do
    target=$(readlink "$SELF")
    case $target in
        /*) SELF=$target ;;
        *) SELF=$(dirname "$SELF")/$target ;;
    esac
done
SRC=$(cd "$(dirname "$SELF")" && pwd)

DESIRED=$HOME/.config/lid/desired
LABEL=com.artemiithefrog.lid-guard
PLIST=/Library/LaunchDaemons/$LABEL.plist
STATUS=/var/run/lid-guard/status
LOG=/var/log/lid-guard.log

field() {
    sed -n "s/^$1=//p" "$STATUS" 2>/dev/null || true
}

sleep_disabled() {
    value=$(pmset -g | awk '$1 == "SleepDisabled" { print $2 }')
    echo "${value:-0}"
}

desired() {
    value=$(head -n 1 "$DESIRED" 2>/dev/null | tr -d '[:space:]' || true)
    [ "$value" = on ] && echo on || echo off
}

show_status() {
    mode=$(desired)
    disabled=$(sleep_disabled)
    threshold=$(field threshold)
    tripped=$(field tripped)

    if [ "$mode" = on ] && [ "$tripped" = 1 ]; then
        echo "mode: on, paused: battery at ${threshold:-20}% or lower, sleep is back until the charger is connected"
    elif [ "$mode" = on ]; then
        echo "mode: on, the Mac stays awake with the lid closed"
    else
        echo "mode: off, the Mac sleeps when the lid closes"
    fi

    [ "$disabled" = 1 ] && echo "sleep disabled: yes" || echo "sleep disabled: no"

    batt=$(pmset -g batt)
    case $batt in
        *"'Battery Power'"*) power=battery ;;
        *) power=AC ;;
    esac
    percent=$(printf '%s\n' "$batt" | grep -Eo '[0-9]+%' | head -n 1 || true)
    lid=$(ioreg -r -k AppleClamshellState -d 1 | grep -q '"AppleClamshellState" = Yes' && echo closed || echo open)
    echo "power: $power${percent:+, battery $percent}, lid $lid"

    if [ ! -f "$PLIST" ]; then
        echo "guard: not installed, run 'lid install'"
    elif [ -n "$(field checked_at)" ]; then
        ago=$(( $(date +%s) - $(field checked_at) ))
        echo "guard: checked ${ago} s ago, on battery sleep comes back at ${threshold:-20}%"
    else
        echo "guard: installed, no check yet"
    fi

    want=$(field want)
    if [ -n "$want" ] && [ "$want" != "$disabled" ]; then
        echo "warning: the guard wants disablesleep $want but it is $disabled; see 'lid log'"
    fi
}

set_mode() {
    if [ ! -f "$PLIST" ]; then
        echo "guard not installed, run 'lid install'" >&2
        exit 1
    fi
    mkdir -p "$(dirname "$DESIRED")"
    before=$(date +%s)
    echo "$1" > "$DESIRED"
    # launchd starts the guard when the file changes; wait for that check.
    tries=0
    while [ "$tries" -lt 30 ]; do
        at=$(field checked_at)
        if [ -n "$at" ] && [ "$at" -ge "$before" ] && [ "$(field desired)" = "$1" ]; then
            break
        fi
        sleep 0.5
        tries=$((tries + 1))
    done
    if [ "$tries" -ge 30 ]; then
        echo "warning: the guard has not picked this up in 15 s; it retries every minute, see 'lid log'" >&2
    fi
    show_status
}

case ${1:-status} in
    on | off) set_mode "$1" ;;
    status) show_status ;;
    log) tail -n "${2:-20}" "$LOG" ;;
    install) sudo /bin/sh "$SRC/install.sh" "$DESIRED" ;;
    uninstall) sudo /bin/sh "$SRC/install.sh" --uninstall ;;
    *)
        echo "usage:" >&2
        sed -n '4,9s/^#//p' "$0" >&2
        exit 2
        ;;
esac
