#!/bin/sh
# Tests lid-guard without root: the decision table, then whole runs against
# fake pmset and ioreg. Usage: sh test.sh

set -u
HERE=$(cd "$(dirname "$0")" && pwd)
GUARD=$HERE/lid-guard
LID_GUARD_LIB=1 . "$GUARD"
unset LID_GUARD_LIB

failed=0
pass() { echo "ok    $*"; }
fail() { echo "FAIL  $*"; failed=1; }

echo "decision table:"
check() { # desired power percent tripped expected
    got=$(decide "$1" "$2" "$3" "$4" 20)
    if [ "$got" = "$5" ]; then pass "$1 $2 '$3' tripped=$4 -> $got"
    else fail "$1 $2 '$3' tripped=$4 -> '$got', want '$5'"; fi
}
check off ac      80 0 "0 0"
check off battery 80 1 "0 0"   # off resets the trip
check on  ac      80 0 "1 0"
check on  ac      10 1 "1 0"   # the charger clears the trip
check on  ac      '' 0 "1 0"   # desktop or unreadable charge on AC
check on  battery 80 0 "1 0"
check on  battery 21 0 "1 0"
check on  battery 20 0 "0 1"   # threshold reached
check on  battery 3  0 "0 1"
check on  battery 90 1 "0 1"   # stays tripped until AC
check on  battery '' 0 "0 1"   # unreadable charge: give sleep back
check on  battery 9x 0 "0 1"

echo "whole runs with fake pmset/ioreg:"
T=$(mktemp -d)
trap 'rm -rf "$T"' EXIT
mkdir -p "$T/bin" "$T/fake"
echo 0 > "$T/fake/disabled"

cat > "$T/bin/pmset" <<EOF
#!/bin/sh
F=$T/fake
case "\$*" in
    "-g batt")
        if [ "\$(cat \$F/power)" = ac ]; then echo "Now drawing from 'AC Power'"
        else echo "Now drawing from 'Battery Power'"; fi
        printf ' -InternalBattery-0 (id=1)\t%s%%; discharging; present: true\n' "\$(cat \$F/percent)" ;;
    "-g")
        printf 'System-wide power settings:\n SleepDisabled\t\t%s\nCurrently in use:\n sleep 1\n' "\$(cat \$F/disabled)" ;;
    "-a disablesleep 0" | "-a disablesleep 1")
        echo "\$3" > \$F/disabled; echo "disablesleep \$3" >> \$F/calls ;;
    sleepnow | displaysleepnow) echo "\$1" >> \$F/calls ;;
    *) echo "unexpected: pmset \$*" >&2; exit 1 ;;
esac
EOF
cat > "$T/bin/ioreg" <<EOF
#!/bin/sh
printf '+-o IOPMrootDomain\n    {\n      "AppleClamshellCausesSleep" = %s\n      "AppleClamshellState" = %s\n    }\n' \
    "\$(cat $T/fake/causes)" "\$(cat $T/fake/lid)"
EOF
chmod +x "$T/bin/pmset" "$T/bin/ioreg"

run() { # desired power percent lid-closed causes-sleep expected("disabled calls,")
    echo "$1" > "$T/desired"
    echo "$2" > "$T/fake/power"
    echo "$3" > "$T/fake/percent"
    echo "$4" > "$T/fake/lid"
    echo "$5" > "$T/fake/causes"
    : > "$T/fake/calls"
    LID_GUARD_BIN=$T/bin LID_GUARD_STATE_DIR=$T/state LID_GUARD_LOG=$T/guard.log \
        sh "$GUARD" "$T/desired" 20
    got="$(cat "$T/fake/disabled") $(tr '\n' ',' < "$T/fake/calls")"
    if [ "$got" = "$6" ]; then pass "$1 $2 '$3' lid=$4 builtin-only=$5 -> $got"
    else fail "$1 $2 '$3' lid=$4 builtin-only=$5 -> '$got', want '$6'"; fi
}
run on  ac      50 No  Yes "1 disablesleep 1,"
run on  battery 50 Yes Yes "1 displaysleepnow,"           # lid closed: screen off once
grep -qx 'lid=closed' "$T/state/status" && grep -qx 'power=battery' "$T/state/status" \
    && pass "status file" || fail "status file: $(tr '\n' ' ' < "$T/state/status")"
run on  battery 40 Yes Yes "1 "                           # no repeat while closed
run on  battery 20 Yes Yes "0 disablesleep 0,sleepnow,"   # threshold under a closed lid
run on  battery 90 Yes Yes "0 "                           # stays off until the charger
run on  ac      25 Yes Yes "1 disablesleep 1,displaysleepnow,"
run on  ac      30 No  Yes "1 "                           # lid opened
run on  battery 60 Yes No  "1 "                           # external display: screen left alone
run off battery 60 Yes No  "0 disablesleep 0,"            # external display: no forced sleep
run on  ac      60 No  Yes "1 disablesleep 1,"
run off ac      60 Yes Yes "0 disablesleep 0,sleepnow,"   # off under a closed lid sleeps
run on  ac      50 No  Yes "1 disablesleep 1,"
run on  battery '' No  Yes "0 disablesleep 0,"            # unreadable charge, lid open
grep -q 'sleep is back until the charger' "$T/guard.log" && pass "trip logged" || fail "trip not logged"

echo "launchd plist, built the way install.sh does it:"
sed -n '/^built=/,/^plutil -lint/p' "$HERE/install.sh" | grep -v '^trap' > "$T/build.sh"
(
    SRC=$HERE LABEL=com.artemiithefrog.lid-guard desired="$T/a & b/desired"
    . "$T/build.sh"
    cp "$built" "$T/built.plist"
    rm -f "$built"
)
args=$(plutil -extract ProgramArguments json -o - "$T/built.plist" | tr -d '\\')
want="[\"/usr/local/libexec/lid-guard\",\"$T/a & b/desired\",\"20\"]"
[ "$args" = "$want" ] && pass "arguments" || fail "arguments: $args, want $want"
watch=$(plutil -extract WatchPaths json -o - "$T/built.plist" | tr -d '\\')
[ "$watch" = "[\"$T/a & b/desired\"]" ] && pass "watched file" || fail "watched file: $watch"

exit "$failed"
