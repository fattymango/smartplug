#!/bin/bash
# Homedroid module entry point: keeps the smartplug guard running and serves a read-only status page.
# Homedroid restarts this script if it exits and starts it with the server, so the watchdog is supervised.
S=/usr/local/lib/smartplug; V=/var/lib/smartplug; W=$V/www; PORT=${SMARTPLUG_PORT:-8790}
export HOME=$V SMARTPLUG_CONFIG=$V/config ANDROID_SERIAL=${ANDROID_SERIAL:-127.0.0.1:5555}
mkdir -p $W/cgi-bin
# Software plug for Homedroid's Battery guard (MODE=plug): on/off addresses http://127.0.0.1:$PORT/cgi-bin/on and .../off.
cat > $W/cgi-bin/on <<CGI
#!/bin/bash
# Only this phone may switch charging. busybox httpd writes IPv6 addresses in brackets.
reply() { printf 'Status: %s\r\nContent-Type: text/plain\r\n\r\n%s\n' "\$1" "\$2"; exit; }
case \$REMOTE_ADDR in 127.0.0.1|::1|::ffff:127.0.0.1|"[::1]"|"[::ffff:127.0.0.1]") ;; *) reply "403 Forbidden" "only from this phone" ;; esac
a=\${SCRIPT_NAME##*/}; export HOME=$V PATH=/usr/sbin:/usr/bin:/sbin:/bin
timeout 6 adb -s $ANDROID_SERIAL shell "echo \$a > /data/local/tmp/smartplug/want" </dev/null >/dev/null 2>&1 &&
  reply "200 OK" "charging \$a requested" || reply "503 Service Unavailable" "no adb connection to the phone"
CGI
chmod 755 $W/cgi-bin/on; ln -sf on $W/cgi-bin/off
busybox-extras httpd -f -p $PORT -h $W & web=$!
trap 'kill $web 2>/dev/null; adb kill-server 2>/dev/null' EXIT
esc() { sed 's/&/\&amp;/g; s/</\&lt;/g; s/>/\&gt;/g'; }
last=""
while :; do
  $S/smartplug.sh watch >/dev/null 2>&1
  if [ "$(timeout 15 adb get-state 2>/dev/null)" = device ]; then
    st=$($S/smartplug.sh status 2>&1); line=$(echo "$st" | sed -n 2p)
    [ -n "$line" ] || line=$(echo "$st" | head -1)
  else
    st="No adb connection to this phone on $ANDROID_SERIAL.

One-time setup, and again after every phone restart:
  1. Default USB configuration: No data transfer (Developer options).
  2. From a computer over USB: adb tcpip 5555
  3. Accept the \"Allow debugging\" prompt on this phone's screen (first time only)."
    line="waiting for adb: run 'adb tcpip 5555' from a computer"
  fi
  [ "$line" = "$last" ] || { echo "SmartPlug: $line"; last=$line; }
  { echo "<!doctype html><meta charset=utf-8><meta http-equiv=refresh content=60><meta name=viewport content='width=device-width'>"
    echo "<title>SmartPlug</title><style>body{font:15px system-ui;margin:1.5em;max-width:46em}pre{background:#8881;padding:1em;overflow:auto}</style>"
    echo "<h1>SmartPlug</h1><p>Settings: <code>$V/config</code> (restart the module after editing). Refreshes every minute.</p>"
    echo "<p>To let Homedroid's <b>Battery guard</b> decide instead, set <code>MODE=plug</code> and use the on address <code>http://127.0.0.1:$PORT/cgi-bin/on</code> and off address <code>http://127.0.0.1:$PORT/cgi-bin/off</code> (method GET).</p>"
    echo "<pre>$(echo "$st" | esc)</pre>"; } > $W/index.html.n && mv $W/index.html.n $W/index.html
  sleep 60
done
