"""把导出的截图改成看得懂的名字，顺便转成小一点的 JPEG"""
import json
import pathlib
import subprocess
import sys

raw, out = map(pathlib.Path, sys.argv[1:])
out.mkdir(exist_ok=True)
for test in json.loads((raw / "manifest.json").read_text()):
    for item in test["attachments"]:
        name = item["suggestedHumanReadableName"].split("_0_")[0].replace(" ", "-")
        source = raw / item["exportedFileName"]
        if source.suffix != ".png":
            continue
        subprocess.run(["sips", "-s", "format", "jpeg", "-s", "formatOptions", "82", str(source), "--out", str(out / f"{name}.jpg")], check=True, capture_output=True)
        print(name)
