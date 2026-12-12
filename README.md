# smartplug

A software smart plug for Android: keeps a plugged-in phone's battery between 40% and 80%, **with no root and no hardware**. Made for old phones used as always-on servers.

> **Beta.** Tested on one phone: Samsung Galaxy A70 (Android 11), charged from a laptop's USB-C port.

## How it works

`guard.sh` runs on the phone with adb shell rights. Every minute it reads the battery and flips the USB-C port's power role with `dumpsys usb set-port-roles`:

- **≥ 80%:** switches the port to *source*, so the phone stops taking power.
- **≤ 40%:** switches it back. Some phones need a second switch right after reattaching to get full power (`SWITCHES_ON=2`).
- **After every switch** it reads the real charging limit, because "charging" can mean 100 mA, and retries until it's right.

`smartplug.sh` installs, starts, checks and stops the guard from anywhere adb runs.

## Requirements

- A phone with a dual-role USB-C port (`adb shell dumpsys usb` shows `dual`)
- **A USB-C to USB-C connection to the charger.** A USB-A to USB-C cable does not work: the phone sees no USB-C partner, refuses the switch ("unsupported role combination") and keeps charging. The guard logs this.
- adb, with USB debugging enabled
- **Default USB configuration set to "No data transfer".** Otherwise every switch restarts adbd and kills the guard.

## Quick start (computer)

```bash
cp config.example config            # optional: LOW, HIGH, ...
./smartplug.sh test                 # self-test, shows the detected port
./smartplug.sh calibrate 3          # finds SWITCHES_ON for your phone (~5 min)
./smartplug.sh install              # starts the guard on the phone
./smartplug.sh status
```

Restart it automatically after a phone restart (Linux): copy `systemd/smartplug.*` to `~/.config/systemd/user/`, set `ANDROID_SERIAL` in the service, then `systemctl --user enable --now smartplug.timer`.

## Phone only (no computer day to day)

1. Install adb on the phone (Termux: `pkg install android-tools`).
2. Trust the phone's adb key: accept the "Allow debugging" prompt, or copy `~/.android/adbkey*` from a computer the phone already trusts. **That key unlocks every device that trusts the computer, so keep it private.**
3. From a computer, once after each phone restart: `adb tcpip 5555`. Don't use the Wireless debugging port, because it changes whenever adbd restarts.
4. On the phone: `ANDROID_SERIAL=127.0.0.1:5555 ./smartplug.sh loop` (keep it running).

Port 5555 is reachable from your whole network. Use it only on a network you trust.

## Homedroid module

On [Homedroid](https://github.com/sudiptacmd/homedroid), SmartPlug runs as a module: Homedroid installs it, keeps the watchdog running and starts it again with the server. `homedroid/module.py` prints the catalog entry (it embeds the scripts); `homedroid/run.sh` is its entry point. The module serves a status page on port 8790 and keeps its settings and adb key in `/var/lib/smartplug`. It still needs `adb tcpip 5555` from a computer after each phone restart, plus the "Allow debugging" prompt the first time.

**Plug mode:** set `MODE=plug` and SmartPlug stops deciding by itself. It acts as the smart plug for Homedroid's built-in **Battery guard** instead: set Battery guard's on address to `http://127.0.0.1:8790/cgi-bin/on`, its off address to `http://127.0.0.1:8790/cgi-bin/off`, and the method to GET. The addresses answer only to the phone itself. SmartPlug switches within about 5 seconds of a request, checks the real current and holds that state.

## Commands

| Command | Does |
|---|---|
| `install` / `restart` | Push and start the guard (restart reloads `config`) |
| `stop` | Stop the guard **and turn charging back on** |
| `status` / `log` | Show state / full log |
| `test` | Self-test, no switching |
| `calibrate [N]` | Try 1 and 2 switches N times each, recommend `SWITCHES_ON` |
| `cycle N` | N real off/on cycles, printing the charging limit |
| `watch` / `loop` | Start the guard if it isn't running and warn if the battery is low. `watch` checks once; `loop` checks every 2 minutes |

## Known issues (help wanted)

- **Phone-only mode doesn't survive a phone restart.** It needs `adb tcpip 5555` from a computer and the loop started again.
- **Nothing supervises the watchdog loop outside Homedroid.** In Termux, if the app is killed, the loop stops (the guard keeps running). As a Homedroid module it is supervised: Homedroid restarted it within 5 seconds in testing.
- **No alerts in phone-only mode.** Without `termux-notification`, warnings only go to the log.
- **A refused switch** ("unsupported role combination") waits 10 minutes before retrying, which once let the battery dip to 38%.
- **The guard occasionally stops for an unknown reason.** The watchdog restarts it.
- **Turning charging off sometimes doesn't hold.** Charging can come back after a minute, and the guard switches it off again.
- **Only tested on one phone.** USB-C wall chargers are untested; USB-A chargers and A-to-C cables can't work.
- **`set-port-roles` is a debug interface** that a system update can change or remove.

## For AI agents

Read this before changing or running anything.

**Safety rules**
- **Never leave a phone with charging off and no guard running.** Finish with `smartplug.sh stop`, which turns charging back on, or with the guard running.
- **Never run switching commands in a foreground `adb shell` over USB.** Each switch drops USB and kills the command halfway. `smartplug.sh` runs them detached on the phone and waits; use it.
- **Never restart the user's phone,** and never run `pkill -f`. Kill the exact pid from `/data/local/tmp/smartplug/pid`.
- **One guard per phone.** Check `status` before `install`, and stop any other copy first.
- **"USB powered: true" is not proof of charging.** Check `Max charging current` ≥ 1,000,000 µA and the battery level trend.

**Where things are**
- `guard.sh` runs on the phone. All the logic is there: `decide` (when to switch), `attempt` / `switch_to` (switching), `keep_app`.
- `smartplug.sh` runs on the computer or in Termux. The `phone()` helper runs guard commands detached on the phone.
- `homedroid/` holds the Homedroid module: `module.py` (catalog entry) and `run.sh` (watchdog, status page, plug-mode CGI).
- `MODE=plug`: `guard.sh` follows the `want` file instead of `decide`. The CGI writes the file and the guard reacts within 5 s.
- Phone data: `/data/local/tmp/smartplug/{log,state,pid,want,config}`. `state` is `epoch level chg want failures`.

**Workflow for a change**
1. `sh -n guard.sh && bash -n smartplug.sh`
2. `./smartplug.sh test`: extend the self-test in `guard.sh test` for any new decision logic.
3. On a real phone: `./smartplug.sh cycle 2`. Each "on" must show a limit ≥ 1000000.
4. Note the phone, Android version, charger and results in the pull request.

## Contributing

- **Test it on your phone:** run `test`, `calibrate 3` and `cycle 2`, then open an issue with the output, phone model, Android version and charger. Remove serial numbers. Working phones go in the compatibility table below.
- **Fix a known issue:** keep changes small and POSIX `sh` for `guard.sh` (Android's shell is mksh/toybox). Include real-phone test output.
- **No root-only or vendor-specific code paths** without a fallback for everyone else.

### Compatibility

| Phone | Android | Charger | SWITCHES_ON | Result |
|---|---|---|---|---|
| Samsung Galaxy A70 (SM-A705FN) | 11 | Laptop USB-C | 2 | Works: 80% stop, 40% restart at ~2.3 A, many cycles over 2 days |
| Samsung Galaxy A70 (SM-A705FN) | 11 | Laptop USB-A, A-to-C cable | – | **Doesn't work:** port shows no connection, switch refused, keeps charging at 1.8 A |

## License

MIT. Not affiliated with Google or any phone maker. Use at your own risk.
