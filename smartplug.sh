#!/usr/bin/env bash
# smartplug helper. Runs wherever adb runs: a computer, or the phone itself (Termux) over adb-over-Wi-Fi.
# Picks the phone from ANDROID_SERIAL like adb does. Usage: smartplug.sh install|restart|stop|status|log|test|calibrate [N]|cycle N|watch|loop
set -u
H=$(dirname "$(readlink -f "$0")"); D=/data/local/tmp/smartplug
CONFIG=${SMARTPLUG_CONFIG:-$H/config}; ALERT_BELOW=${ALERT_BELOW:-35}
a() { timeout 60 adb "$@"; }
sh_() { a shell "$@" </dev/null; }
running() { sh_ "p=\$(cat $D/pid 2>/dev/null) && grep -q guard.sh /proc/\$p/cmdline 2>/dev/null"; }
push() {
  sh_ "mkdir -p $D" && a push "$H/guard.sh" $D/guard.sh >/dev/null || return 1
  if [ -f "$CONFIG" ]; then a push "$CONFIG" $D/config >/dev/null; else sh_ "rm -f $D/config"; fi
}
start() { sh_ "nohup setsid sh $D/guard.sh run >/dev/null 2>&1 & sleep 2"; running && echo "guard started"; }
# Runs guard.sh on the phone detached from adb: switching the port drops USB, which would kill an `adb shell` child.
phone() {
  sh_ "rm -f $D/out; nohup setsid sh -c 'sh $D/guard.sh $*; echo __END__' > $D/out 2>&1 < /dev/null & sleep 1" || return 1
  n=0; while :; do sleep 5; n=$((n+1)); [ $n -gt 360 ] && { echo "no result after 30 minutes"; return 1; }
    a wait-for-device >/dev/null 2>&1; o=$(sh_ "cat $D/out 2>/dev/null")
    case $o in *__END__*) echo "${o%__END__*}" | sed '/^$/d'; return 0 ;; esac; done
}
alert() {
  if command -v notify-send >/dev/null; then notify-send -u critical "$1" "$2"
  elif command -v termux-notification >/dev/null; then termux-notification --title "$1" --content "$2"
  else echo "ALERT: $1. $2"; fi
}

case ${1:-} in
install) push || exit 1; if running; then echo "already running (use restart to load changes)"; else start; fi ;;
restart) push || exit 1; phone stop; start ;;
stop)    phone stop ;;
status)  running && echo "guard running" || echo "guard NOT running"
         sh_ "cat $D/state 2>/dev/null" | { read -r t lvl chg want bad && echo "battery $lvl%, charging $chg (want $want), failures $bad, at $(date -d @$t +%T 2>/dev/null || echo $t)"; }
         sh_ "tail -n 5 $D/log 2>/dev/null" ;;
log)     sh_ "cat $D/log" ;;
test|calibrate|cycle) push || exit 1; phone "$@" ;;
watch)   # one check, for a timer: start the guard if it is not running, warn if the battery is low and not charging
  case ${ANDROID_SERIAL:-} in *:*) a connect "$ANDROID_SERIAL" >/dev/null 2>&1 ;; esac  # adb over Wi-Fi drops after sleep
  [ "$(a get-state 2>/dev/null)" = device ] || exit 0
  running || { push && start; }
  read -r t lvl chg want bad < <(sh_ "cat $D/state 2>/dev/null")
  [ -n "${lvl:-}" ] && [ "$lvl" -lt "$ALERT_BELOW" ] && [ "$chg" != on ] &&
    alert "Phone battery at $lvl% and not charging properly" "Unplug the cable for a minute and plug it back in, or use another charger."
  exit 0 ;;
loop) while :; do "$0" watch; sleep 120; done ;;
*) echo "usage: smartplug.sh install|restart|stop|status|log|test|calibrate [N]|cycle N|watch|loop"; exit 1 ;;
esac
