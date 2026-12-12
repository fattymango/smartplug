# Add SmartPlug module: battery charge limit without a smart plug

## What

A new catalog module, **SmartPlug**, that keeps a plugged-in phone's battery between two levels (40–80% by default) **without a smart plug and without root**. It switches the phone's USB-C port between sink and source with `dumpsys usb set-port-roles`, which needs adb shell rights, so the module connects to the phone itself with adb on `127.0.0.1:5555`.

It complements Battery guard instead of replacing it: with `MODE=plug`, SmartPlug *is* Battery guard's plug. Set the on address to `http://127.0.0.1:8790/cgi-bin/on`, the off address to `http://127.0.0.1:8790/cgi-bin/off`, method GET. Battery guard keeps deciding; SmartPlug does the switching and holds the state. The addresses refuse requests from other hosts (403).

## Why the extra logic

On the test phone, "USB powered: true" after a role switch often means 100 mA, not charging. Full power (≈2.2 A) only comes back if the port is switched a second time right after it reattaches. SmartPlug reads `Max charging current` after every switch and retries until it is right (`SWITCHES_ON`, found with `smartplug.sh calibrate`).

## Changes

- `apps.json`: `smartplug` entry (apk driver: android-tools, bash, coreutils, busybox-extras). The scripts are embedded in `install` (like aria2's helpers) until the project has tagged releases; then this can move to a `stamp` driver with a pinned checksum.
- `resources.json`, README service and resource tables, `site/index.html` resource table.
- `dashboard.html`: `smartplug` uses the existing `power` glyph (no bitmap logo, so no new third-party license).
- `docs/guides/smartplug.md`: setup, settings, Battery guard pairing, limits.

## Testing

- `node --test tests/*.test.cjs`: 310/310 pass.
- **Physical device:** Samsung Galaxy A70 (SM-A705FN), Android 11, arm64, charged from a laptop's USB-C port, running a Homedroid 1.2.0 build with this module. About 9 automatic 40–80% cycles over 2 days, full current (2.2–2.5 A) back on the first try in almost every case. In plug mode, on/off requests from the phone switched within 25 s, and requests from another host got 403. After a cable replug restarted adbd and killed the guard, the watchdog restarted it. Installed from the module card: killing the guard, the module started it again within 41 s; killing the module, Homedroid started it again within 5 s. Other modules kept running.
- **USB-A to C cable** (laptop USB-A port): the port reports no connection, `set-port-roles` is refused, the phone keeps charging; the guard logs that it cannot switch. The guide says a USB-C to C cable is required.
- **Not done:** emulator run (an emulator has no USB-C power role to switch), Gradle unit tests and lint (no Android SDK on my machine), PSS/CPU sampling with `tools/bench.py`. The resource figures are estimates from `top` on the device.

## Known limits

- After a phone restart, `adb tcpip 5555` must be run from a computer again; Android offers apps no other way to get this permission.
- Port 5555 is reachable from the LAN (only accepted adb keys can connect).
- `set-port-roles` is a debug interface; an Android update could change it.
- Only tested on one phone. Marked experimental in the description.

Project: smartplug (link to be added once published).
