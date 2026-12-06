"""Publish the combined JUnit case counts to the Actions check name and summary."""
import os
from pathlib import Path
from xml.etree import ElementTree as ET


def counts(paths):
    total = passed = 0
    for path in paths:
        for case in ET.parse(path).iter("testcase"):
            total += 1
            if all(case.find(tag) is None for tag in ("failure", "error", "skipped")):
                passed += 1
    return passed, total


build = Path("build")
kit = counts(build.glob("kit*.xml"))
app = counts(build.glob("junit.xml"))
passed, total = map(sum, zip(kit, app))
label = f"{passed}/{total} tests passed"
if not all((kit[1], app[1])):
    label += " (incomplete results)"
with open(os.environ["GITHUB_OUTPUT"], "a") as output:
    print(f"label={label}", file=output)
with open(os.environ["GITHUB_STEP_SUMMARY"], "a") as summary:
    print(f"\n## {label}\n\nLiftLogKit {kit[0]}/{kit[1]} · iPhone {app[0]}/{app[1]}", file=summary)
