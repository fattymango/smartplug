#!/system/bin/sh
# smartplug: keeps an Android phone's battery between LOW and HIGH percent without root.
# Runs on the phone as the adb shell user (started by smartplug.sh). Commands: run | stop | test | calibrate [N] | cycle N
#
# How: `dumpsys usb set-port-roles <port> source host` makes the phone stop taking power from the charger and
# reattach a few seconds later, like pulling the cable. One switch from charging leaves it attached but not charging.
# Getting full power back can need a second switch right after the phone reattaches, before it has finished
# identifying the charger (SWITCHES_ON=2; `calibrate` finds what your phone needs). The real charging limit is read
# after every switch and the switch is repeated until it is right, because "USB powered: true" can mean 100 mA.
D=/data/local/tmp/smartplug; L=$D/log
[ -f $D/config ] && . $D/config
MODE=${MODE:-auto}          # auto: decide by LOW/HIGH. plug: only follow the want file (set by an outside controller)
LOW=${LOW:-40}              # start charging at or below this %
HIGH=${HIGH:-80}            # stop charging at or above this %
SWITCHES_ON=${SWITCHES_ON:-2}  # switches needed to come back at full power (1 or 2, see calibrate)
FULL=${FULL:-1000000}       # µA limit that counts as real charging (weaker = "weak")
TRIES=${TRIES:-10}          # attempts before waiting 10 minutes
INTERVAL=${INTERVAL:-60}    # seconds between battery checks
KEEP_APP=${KEEP_APP:-}      # optional: package to start again if Android kills it
KEEP_SERVICE=${KEEP_SERVICE:-}  # optional: only if this service of KEEP_APP was running (lets you stop it by hand)
KEEP_REINSTALL=${KEEP_REINSTALL:-0}  # 1: also reinstall KEEP_APP's own APK, which fires MY_PACKAGE_REPLACED
PORT=${PORT:-$(dumpsys usb 2>/dev/null | sed -n 's/.*id=\(port[^ ,}]*\).*/\1/p' | head -1)}
PORT=${PORT:-port0}

say() { echo "$(date '+%m-%d %T') $*" >> $L; [ "$(wc -l < $L)" -gt 500 ] && { tail -300 $L > $L.n; mv $L.n $L; }; }
# next state: level, current want -> on|off
decide() { if [ "$1" -le $LOW ]; then echo on; elif [ "$1" -ge $HIGH ]; then echo off; else echo "$2"; fi; }
# sets lvl, max (µA) and chg = off | weak | on
read_bat() { b=$(dumpsys battery); lvl=$(echo "$b" | grep '  level:' | tr -dc 0-9); max=$(echo "$b" | grep 'Max charging current' | tr -dc 0-9)
  if ! echo "$b" | grep -qE '(USB|AC) powered: true'; then chg=off; elif [ "${max:-0}" -ge $FULL ]; then chg=on; else chg=weak; fi; }
cabled() { dumpsys usb 2>/dev/null | grep -qiE 'current_?mode=ufp'; }
# drop the charger and return the moment the port is attached again; fails if the cable is out or the command is refused
detach() { e=$(dumpsys usb set-port-roles $PORT source host 2>&1)  # success is silent or "Setting USB port mode ..."
  case $e in ""|*Setting*) ;; *) say "set-port-roles: $e"; return 1 ;; esac
  j=0; until cabled; do j=$((j+1)); [ $j -gt 200 ] && return 1; sleep 0.1; done; }
# one attempt: off = 1 switch, on = SWITCHES_ON switches back to back
attempt() { sw=1; [ "$1" = on ] && sw=$SWITCHES_ON; si=0; while [ $si -lt $sw ]; do si=$((si+1)); detach || return 1; done; sleep 6; read_bat; }
# switch_to on|off: sets i to the number of tries
switch_to() { i=0; while [ $i -lt $TRIES ]; do i=$((i+1)); attempt $1 || return 1; [ "$chg" = "$1" ] && return 0; done; return 1; }
alive() { p=$(cat $D/pid 2>/dev/null) && [ "$p" != $$ ] && grep -q guard.sh /proc/$p/cmdline 2>/dev/null; }
pmode() { dumpsys usb 2>/dev/null | grep -m1 -iE 'current_?mode=' | sed 's/.*=//; s/[ ,].*//'; }
# Port left detached after a refused switch (seen when two switches overlap): try to bring it back.
# Run only when charging should be on, nothing is powered and the port has no partner.
unstick() { dumpsys usb set-port-roles $PORT sink device >/dev/null 2>&1
  j=0; until cabled; do j=$((j+1)); [ $j -gt 200 ] && break; sleep 0.1; done
  cabled || detach; cabled; }
busy() { alive && { echo "the guard is running (pid $p); stop it first: smartplug.sh stop"; exit 1; }; }

case ${1:-run} in
test)
  for c in "40 off on" "10 off on" "41 off off" "79 on on" "80 on off" "100 on off" "60 on on" "60 off off"; do set -- $c
    [ "$(decide $1 $2)" = "$3" ] || { echo "FAIL decide $c"; exit 1; }; done
  [ "$(echo 'UsbPort{id=port0, supportedModes=dual}' | sed -n 's/.*id=\(port[^ ,}]*\).*/\1/p')" = port0 ] || { echo "FAIL port"; exit 1; }
  [ "$(printf '  connected=true\n        current_mode=none\n  current_mode=ufp\n' | grep -m1 -iE 'current_?mode=' | sed 's/.*=//; s/[ ,].*//')" = none ] || { echo "FAIL pmode"; exit 1; }
  echo "selftest ok (port $PORT, limits $LOW-$HIGH%, $SWITCHES_ON switch(es) for on)"; exit 0 ;;
stop)
  alive && kill -9 $p && echo "stopped guard $p"; rm -f $D/pid
  read_bat; [ "$chg" = on ] || { echo "turning charging back on"; switch_to on && echo "charging on" || echo "could not turn charging on ($chg): unplug the cable for a minute"; }
  exit 0 ;;
calibrate)  # calibrate [N]: N tries each with 1 and 2 switches; prints what reaches full power
  busy; cabled || { echo "plug the phone into a charger first"; exit 1; }
  for s in 1 2; do ok=0; t=0; while [ $t -lt ${2:-3} ]; do t=$((t+1))
      switch_to off || { echo "could not stop charging ($chg)"; exit 1; }
      SWITCHES_ON=$s; attempt on; echo "switches=$s try $t: $chg, limit ${max:-0} uA"; [ "$chg" = on ] && ok=$((ok+1)); done
    echo "switches=$s: full power $ok of $t"; eval "ok$s=$ok"; done
  SWITCHES_ON=2; [ $ok1 -ge $ok2 ] && [ $ok1 -gt 0 ] && SWITCHES_ON=1
  echo "recommended: SWITCHES_ON=$SWITCHES_ON"; switch_to on; echo "left charging $chg"; exit 0 ;;
cycle)  # cycle N: N times off and on, checking that each state also holds for 25 s
  busy; n=0; while [ $n -lt ${2:-1} ]; do n=$((n+1)); for w in off on; do
    switch_to $w && k=ok || k=FAILED; t=$i; sleep 25; input keyevent KEYCODE_WAKEUP; sleep 1; read_bat; [ "$chg" = $w ] || k=LOST
    echo "$(date +%T) $n $w $k tries=$t limit=$max level=$lvl current=$(echo "$b" | grep -m1 'current now' | tr -dc '0-9-')"; done; done; echo END; exit 0 ;;
run) busy ;;
*) echo "usage: guard.sh run | stop | test | calibrate [N] | cycle N"; exit 1 ;;
esac

echo $$ > $D/pid
# Some apps (e.g. a server app) are killed by Android when a dependency like the WebView updates, and not started again.
keep_app() {
  [ -n "$KEEP_APP" ] || return
  if pidof $KEEP_APP >/dev/null; then
    if [ -z "$KEEP_SERVICE" ] || dumpsys activity services $KEEP_APP | grep -q "ServiceRecord.*$KEEP_SERVICE"; then up=1; else up=0; fi; return
  fi
  [ $up = 1 ] || return; sleep 15; pidof $KEEP_APP >/dev/null && return
  am start -n "$(cmd package resolve-activity --brief $KEEP_APP | tail -1)" >/dev/null 2>&1; sleep 2  # clears the "stopped" state
  r=started; [ "$KEEP_REINSTALL" = 1 ] && r=$(pm install -r "$(pm path $KEEP_APP | head -1 | cut -d: -f2)" 2>&1 | tail -1)
  say "$KEEP_APP was killed, starting it: $r"; sleep 20
}
up=0; read_bat; want=$(cat $D/want 2>/dev/null); [ "$want" = off ] || want=on
[ "$MODE" = plug ] && lim="plug mode" || lim="limits $LOW-$HIGH%"
say "started at $lvl%, charging $chg, $lim, port $PORT"; bad=0; wait=0; gone=0
while :; do
  keep_app; read_bat
  if [ -n "$lvl" ]; then
    if [ "$MODE" = plug ]; then n=$(cat $D/want 2>/dev/null); [ "$n" = off ] || n=on; else n=$(decide $lvl $want); fi
    [ "$n" = "$want" ] || { want=$n; wait=0; say "$lvl%: turning charging $want"; }; echo $want > $D/want
    # Powered but no USB-C partner on the port: a USB-A to C cable (or a charger without USB-C signalling) can't be switched.
    if [ "$chg" != "$want" ] && [ "$chg" != off ] && ! cabled; then
      [ "$nousbc" = 1 ] || { say "charging is $chg but the port sees no USB-C partner (USB-A to C cable?): can't switch it, use a USB-C to C cable"; nousbc=1; }
    else nousbc=0; fi
    # Wanted on, no power and no partner: a real unplug looks the same, so only log and retry every 10 minutes.
    if [ "$want" = on ] && [ "$chg" = off ] && ! cabled; then
      gone=$((gone+1))
      if [ $gone -ge 2 ] && [ $(date +%s) -ge ${unwait:-0} ]; then
        m=$(pmode); unwait=$(( $(date +%s) + 600 ))
        if unstick; then say "port was detached ($m) with charging wanted on: reset it, trying to charge again"; wait=0
        else say "port still detached ($m) at $lvl% with charging wanted on: cable unplugged or loose? trying again in 10 minutes"; fi
      fi
    else gone=0; unwait=0; fi
    if [ "$chg" != "$want" ] && cabled && [ $(date +%s) -ge $wait ]; then
      if switch_to $want; then bad=0; say "charging $want at $lvl% after $i tries, limit $max"
      else bad=$((bad+1)); wait=$(( $(date +%s) + 600 )); say "could not turn charging $want at $lvl% after $i tries ($chg), trying again in 10 minutes"; fi
    fi
    echo "$(date +%s) $lvl $chg $want $bad" > $D/state
  fi
  w=0; while [ $w -lt $INTERVAL ]; do sleep 5; w=$((w+5)); [ "$(cat $D/want 2>/dev/null)" = "$want" ] || break; done  # react to a new request within 5 s
done
