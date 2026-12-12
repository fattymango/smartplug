# usbc-charge-limit

Keep an Android phone's battery between two levels (40–80% by default) while it stays plugged in, **without root and without a smart plug**. Made for old phones used as always-on servers, where sitting at 100% day and night wears the battery out and can make it swell.

## How it works

Android has a debug command, `dumpsys usb set-port-roles`, that switches the phone's USB-C port between taking power (sink) and giving power (source). It's the same mechanism behind the "charge connected device" setting. A small script, `guard.sh`, runs on the phone with adb shell rights and checks the battery once a minute:

- **At or above HIGH (80%):** one switch to source. The phone drops the charger, reattaches a few seconds later and stays connected without charging.
- **At or below LOW (40%):** switches back so the phone charges again. On some phones one switch is enough. On others the phone reattaches with almost no current (for example 100 mA) while still saying "charging". The fix is a second switch the moment it reattaches, before it finishes identifying the charger (`SWITCHES_ON=2`).
- **After every switch** it reads the real charging limit from `dumpsys battery`, because "USB powered: true" alone can mean 100 mA. It repeats the switch until it's right, and if 10 tries fail it waits 10 minutes before trying again.

`ucl.sh` is the helper that installs, starts, checks and stops the guard over adb. The phone only takes those commands from adb, so something with adb has to start it: a computer over USB, or the phone itself over adb-over-Wi-Fi.

## Requirements

- An Android phone with a **dual-role USB-C port** (most USB-C phones). `adb shell dumpsys usb` should show a port with `supported_modes=dual` / `supportedModes=dual`.
- **adb** with USB debugging enabled.
- **The phone's default USB mode set to plain charging / "No data transfer"** (Developer options → Default USB configuration). With MTP, MIDI or other data modes, every port switch restarts adbd, which kills the guard.
- A charger that keeps power on the cable. A computer's USB-C port works. Wall chargers are untested; see below.

## Install (computer over USB)

```bash
git clone <this repo> ~/usbc-charge-limit && cd ~/usbc-charge-limit
cp config.example config        # optional: edit LOW, HIGH, ...
./ucl.sh test                   # self-test on the phone, shows the detected port
./ucl.sh calibrate 3            # finds SWITCHES_ON for your phone (about 5 minutes; put the result in config)
./ucl.sh install                # starts the guard on the phone
./ucl.sh status
```

The guard keeps running on the phone after you unplug or turn off the computer, but it **stops when the phone restarts**. To start it again automatically and get a desktop warning if the battery gets low without charging, install the systemd user timer (Linux). Edit `ANDROID_SERIAL` in the service first:

```bash
cp systemd/usbc-charge-limit.* ~/.config/systemd/user/
systemctl --user daemon-reload && systemctl --user enable --now usbc-charge-limit.timer
```

The timer runs `ucl.sh watch` every 2 minutes. After a phone restart the guard comes back once the phone is unlocked and adb connects.

Commands that switch the port (`stop`, `restart`, `calibrate`, `cycle`) run detached on the phone and `ucl.sh` waits through the USB drops, because each switch disconnects adb for a few seconds.

Commands: `install`, `restart` (to load config changes), `stop` (stops the guard **and turns charging back on**), `status`, `log`, `test`, `calibrate [N]`, `cycle N` (N off/on cycles, each held for 25 s, printing the real current limit), `watch`, `loop`.

## Phone-only mode (no computer needed day to day)

`ucl.sh` runs anywhere adb runs, including on the phone itself: [Termux](https://termux.dev) (`pkg install android-tools`) or any Linux environment app with `bash`, `adb` and `timeout`. The phone grants adb access to itself over Wi-Fi, and then starts and watches the guard on its own. Over Wi-Fi, adb stays connected while the port switches, unlike over USB.

Tested on the Galaxy A70 (Android 11, an Alpine environment on the phone): `watch` started the guard, `status`, `stop` and `cycle` worked, charging came back at 2.3 A on the first try, and after a cable replug killed the guard, the watchdog on port 5555 restarted it and the guard stopped charging at 81%.

**1. Give the phone an adb key it trusts.** Pick one:
- **Pair it:** Developer options → Wireless debugging → Pair device with pairing code. Then on the phone run `adb pair 127.0.0.1:<pairing port> <code>`. Or connect with `adb connect 127.0.0.1:5555` after step 2 and accept the "Allow debugging" prompt on the phone screen.
- **Or reuse your computer's key** (no pairing): copy `~/.android/adbkey` and `adbkey.pub` from a computer the phone already trusts over USB into `~/.android/` of the phone-side environment (`chmod 600`). The phone accepts keys that were authorized over USB, with no prompt. **That key gives debugging access to every device that trusts that computer, so keep it in the app's private storage and don't share it.**

**2. Connect to itself on a fixed port.** Run `adb tcpip 5555` once from a computer over USB, then `adb connect 127.0.0.1:5555` on the phone. Use this legacy TCP port, **not the Wireless debugging port**. The Wireless debugging port is random and changes every time adbd restarts, and adbd restarts more often than you'd expect: unplugging or replugging the USB cable, toggling Wireless debugging, or a phone restart. When that happens a watchdog pointed at the old port can't reconnect, and adb builds without mDNS (such as Alpine's) can't find the new one. On the A70 a cable replug restarted adbd, which killed the guard. The watchdog on port 5555 reconnected and restarted it by itself within a few minutes.

Port 5555 stays until the phone restarts. **After every phone restart, run `adb tcpip 5555` from a computer again** (the guard and watchdog need starting again anyway). The `adb tcpip` command itself restarts adbd, which stops a running guard; `watch` starts it again.

**3. Run the watchdog:** `ANDROID_SERIAL=127.0.0.1:5555 ./ucl.sh loop` (keep it running; in Termux use `termux-wake-lock`). It reconnects, starts the guard if it isn't running and warns when the battery is low and not charging (`termux-notification` if installed, otherwise printed).

Adb over TCP opens another way into the phone: port 5555 can be reached from your whole network, not just the phone itself. Only trusted keys can connect, but use it only on a network you trust. `adb usb` from a computer, or a phone restart, closes it.

## Compatibility

| Phone | Android | Charger | SWITCHES_ON | Result |
|---|---|---|---|---|
| Samsung Galaxy A70 (SM-A705FN) | 11 | Laptop USB-C port | 2 | Works: stops at 80%, restarts at 40% at about 2.2 A, normally on the first try. The second switch must come within ~0.7 s of reattaching, which the script does by watching for reattachment instead of waiting a fixed time. One switch gives 0 or 100 mA. |

Please add your phone: run `./ucl.sh test`, `./ucl.sh calibrate 3` and `./ucl.sh cycle 2`, and open an issue or pull request with the output (remove serial numbers).

## Risks and limits

- `set-port-roles` is a **debug interface**, not a public API. A system update can change or remove it. If that happens the guard logs the error and you get the low-battery warning, so keep an eye on it after updates.
- Each switch briefly drops the USB connection (about 9 s on the A70). Anything using that connection, such as adb or file transfer, is interrupted.
- If the guard stops while charging is off, the phone runs on battery until it's empty. `ucl.sh stop` turns charging back on, and the timer's warning is there for the other cases.
- Wall chargers can only give power, so they might behave differently from a computer port. Test with `cycle` before trusting one.
- Not affiliated with Google or any phone maker. Use at your own risk (see LICENSE).

## Optional: keep a server app alive

Some server apps are killed by Android when a dependency such as the System WebView updates, and Android doesn't start them again. Set `KEEP_APP` in `config` and the guard starts the app again if its process disappears (see `config.example`).
