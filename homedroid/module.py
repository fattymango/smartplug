"""Builds smartplug's Homedroid catalog entry (apps.json) and resources entry, embedding the scripts.
Usage: python3 homedroid/module.py  -> prints the JSON; or import module() / RESOURCES from a build script."""
import json, os
H = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
EOF = 'SMARTPLUG_FILE_END'
CONFIG = """# SmartPlug settings; restart the module after editing.
MODE=auto           # auto: SmartPlug decides by LOW/HIGH. plug: Homedroid's Battery guard decides (see the status page)
LOW=40              # start charging at or below this %
HIGH=80             # stop charging at or above this %
SWITCHES_ON=2       # run 'smartplug.sh calibrate' to find what your phone needs
# Start Homedroid again if Android kills it (e.g. on a WebView update). Remove to turn off.
KEEP_APP=dev.homedroid
KEEP_SERVICE=.ServerService
KEEP_REINSTALL=1
"""

def _file(path, body, mode='755'):
    assert EOF not in body
    return f"cat > {path} <<'{EOF}'\n{body}{EOF}\nchmod {mode} {path}\n"

def module():
    read = lambda n: open(os.path.join(H, n)).read()
    install = ("apk add --no-cache android-tools bash coreutils busybox-extras\n"
               "mkdir -p /usr/local/lib/smartplug /var/lib/smartplug/www\n"
               + _file('/usr/local/lib/smartplug/guard.sh', read('guard.sh'))
               + _file('/usr/local/lib/smartplug/smartplug.sh', read('smartplug.sh'))
               + _file('/usr/local/lib/smartplug/run', read('homedroid/run.sh'))
               + "# Only on first install, so the user's own settings are kept.\n"
               + "[ -e /var/lib/smartplug/config ] || " + _file('/var/lib/smartplug/config', CONFIG, '600'))
    return {
        "id": "smartplug", "name": "SmartPlug",
        "description": "Keeps the battery between 40% and 80% while plugged in, with no root and no smart plug, by switching "
                       "the USB-C port's power role (needs a USB-C to C cable). Needs 'adb tcpip 5555' from a computer once after every phone restart. "
                       "Beta: tested on a Galaxy A70.",
        "port": 8790, "size": "≈ 15 MB", "install": install,
        "uninstall": "adb kill-server 2>/dev/null; rm -rf /usr/local/lib/smartplug; true",
        "data": ["/var/lib/smartplug"], "run": ["/usr/local/lib/smartplug/run"], "env": {},
        "notice": {"pattern": "SmartPlug: (.+)", "text": "$1"},
        "update": {"kind": "apk", "packages": ["android-tools", "bash", "coreutils", "busybox-extras"]},
    }

RESOURCES = {"smartplug": {"ram": "10–25 MB", "cpu": "low", "note": "Checks the battery once a minute; an adb server and a tiny status page."}}

if __name__ == '__main__':
    print(json.dumps(module(), indent=1, ensure_ascii=False))
