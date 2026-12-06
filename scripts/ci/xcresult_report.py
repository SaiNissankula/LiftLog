#!/usr/bin/env python3
"""Turn an .xcresult bundle into JUnit XML and a Markdown summary.

Usage: xcresult_report.py <path.xcresult> <junit.xml> <summary.md>
Uses only xcresulttool (ships with Xcode) and the Python standard library.
"""
import json
import subprocess
import sys
from xml.etree import ElementTree as ET


def xcresult(kind, path):
    out = subprocess.run(["xcrun", "xcresulttool", "get", "test-results", kind, "--path", path],
                         check=True, capture_output=True, text=True).stdout
    return json.loads(out)


def cases(node, suite="Tests"):
    """Yield (suite, name, result, seconds, [failure messages]) for every test case."""
    kind = node.get("nodeType")
    if kind == "Test Case":
        failures = [c["name"] for c in node.get("children", []) if c.get("nodeType") == "Failure Message"]
        yield suite, node["name"], node.get("result", "Unknown"), node.get("durationInSeconds", 0.0), failures
        return
    if kind == "Test Suite":
        suite = node["name"]
    for child in node.get("children", []):
        yield from cases(child, suite)


def main(path, junit_path, summary_path):
    tests = [c for n in xcresult("tests", path)["testNodes"] for c in cases(n)]
    summary = xcresult("summary", path)

    root = ET.Element("testsuites", name="LiftLog", tests=str(len(tests)))
    suites = {}
    for suite, name, result, secs, failures in tests:
        el = suites.get(suite)
        if el is None:
            el = suites[suite] = ET.SubElement(root, "testsuite", name=suite)
        case = ET.SubElement(el, "testcase", classname=suite, name=name, time=f"{secs:.3f}")
        if result == "Failed":
            for msg in failures or ["Failed"]:
                ET.SubElement(case, "failure", message=msg).text = msg
        elif result == "Skipped":
            ET.SubElement(case, "skipped")
    for suite, el in suites.items():
        mine = [t for t in tests if t[0] == suite]
        el.set("tests", str(len(mine)))
        el.set("failures", str(sum(t[2] == "Failed" for t in mine)))
        el.set("skipped", str(sum(t[2] == "Skipped" for t in mine)))
        el.set("time", f"{sum(t[3] for t in mine):.3f}")
    ET.indent(root)
    ET.ElementTree(root).write(junit_path, encoding="utf-8", xml_declaration=True)

    failed = [t for t in tests if t[2] == "Failed"]
    device = (summary.get("devicesAndConfigurations") or [{}])[0].get("device", {})
    icon = "✅" if summary.get("result") == "Passed" else "❌"
    lines = [
        f"## {icon} Unit tests: {summary.get('passedTests', 0)} passed, "
        f"{summary.get('failedTests', 0)} failed, {summary.get('skippedTests', 0)} skipped",
        "",
        f"{device.get('deviceName', '?')} · {device.get('platform', '')} {device.get('osVersion', '')}",
        "",
    ]
    if failed:
        lines += ["### Failures", ""]
        for suite, name, _, _, msgs in failed:
            lines.append(f"- **{suite} › {name}**")
            lines += [f"  - {m}" for m in msgs]
            # Also shows on the PR's Files tab and the run page.
            print(f"::error title={suite} › {name}::{'; '.join(msgs) or 'Failed'}")
        lines.append("")
    lines += ["| Suite | Passed | Failed | Time |", "|---|---:|---:|---:|"]
    for suite in suites:
        mine = [t for t in tests if t[0] == suite]
        lines.append(f"| {suite} | {sum(t[2] == 'Passed' for t in mine)} | "
                     f"{sum(t[2] == 'Failed' for t in mine)} | {sum(t[3] for t in mine):.2f}s |")
    slow = sorted(tests, key=lambda t: -t[3])[:5]
    lines += ["", "<details><summary>Slowest tests</summary>", "",
              *[f"- {t[1]} ({t[0]}): {t[3]:.2f}s" for t in slow], "", "</details>", ""]
    with open(summary_path, "a") as f:
        f.write("\n".join(lines))


if __name__ == "__main__":
    main(*sys.argv[1:4])
