#!/bin/bash
# Prints the UDID of an available iPhone simulator on the newest iOS runtime of this machine.
set -euo pipefail
xcrun simctl list devices available -j | python3 -c '
import json, re, sys
best = None
for runtime, devices in json.load(sys.stdin)["devices"].items():
    version = re.search(r"iOS-(\d+)-(\d+)", runtime)
    if not version:
        continue
    key = (int(version.group(1)), int(version.group(2)))
    for device in devices:
        if device["name"].startswith("iPhone") and (best is None or key > best[0]):
            best = (key, device["udid"])
if best is None:
    sys.exit("no iPhone simulator on this machine")
print(best[1])
'
