"""xcresult attachments are authoritative; simulator test runner cannot always write host SHOTS_DIR."""
import json
import pathlib
import re
import shutil
import subprocess
import sys

result, output = sys.argv[1:3]
languages = ("ja", "en", "zh-Hans", "zh-Hant")
pages = ("01-trip", "02-seat-pin", "03-import", "04-home", "05-recap")
states = ("empty", "planned", "normal", "overdue", "lost", "denied", "year", "no-next", "unknown")
expected = {f"store-{language}-{page}" for language in languages for page in pages}
expected.update(f"paid-{index:02d}-state-{state}" for index, state in enumerate(states, 1))
expected.add("paid-10-paywall")
folder = pathlib.Path(output)
folder.mkdir(parents=True, exist_ok=True)
subprocess.run(["xcrun", "xcresulttool", "export", "attachments", "--path", result,
                "--output-path", str(folder)], check=True)

manifest = json.loads((folder / "manifest.json").read_text(encoding="utf-8"))
shot_name = re.compile(r"^(?:" + "|".join(map(re.escape, sorted(expected))) + r")(?=[_.]|$)")
sources = {}
for test in manifest:
    for attachment in test["attachments"]:
        match = shot_name.match(attachment.get("suggestedHumanReadableName", ""))
        source = folder / attachment["exportedFileName"]
        if match and source.suffix.lower() == ".png" and source.is_file() and not attachment.get("isAssociatedWithFailure"):
            sources[match[0]] = source

if missing := expected - sources.keys():
    sys.exit("Missing screenshot attachments: " + ", ".join(sorted(missing)))
for name, source in sorted(sources.items()):
    target = folder / (name + ".png")
    if source.resolve() != target.resolve():
        shutil.copy2(source, target)
print(f"Exported {len(sources)} named UI screenshots to {folder}")
