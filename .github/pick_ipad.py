"""挑一台最新系统的 11 寸 iPad Pro 模拟器"""
import json
import re
import subprocess
import sys

listing = json.loads(subprocess.check_output(["xcrun", "simctl", "list", "devices", "available", "-j"]))
found = []
for runtime, devices in listing["devices"].items():
    match = re.search(r"\.iOS-(\d+(?:-\d+)*)$", runtime)
    if not match:
        continue
    version = [int(part) for part in match.group(1).split("-")]
    for device in devices:
        if "iPad" in device["name"]:
            found.append((version, "Pro" in device["name"] and "11-inch" in device["name"], device["name"], device["udid"]))
found.sort()
print(found[-1], file=sys.stderr)
print("DEVICE=" + found[-1][3])
