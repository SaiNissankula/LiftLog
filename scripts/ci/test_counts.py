"""Report the passed and total cases across JUnit reports."""
import os
import sys
from xml.etree import ElementTree as ET


cases = [case for path in sys.argv[1:] for case in ET.parse(path).iter("testcase")]
if not cases:
    raise SystemExit("JUnit report did not contain any tests.")
passed = sum(all(case.find(tag) is None for tag in ("failure", "error", "skipped")) for case in cases)
with open(os.environ["GITHUB_OUTPUT"], "a") as output:
    print(f"passed={passed}\ntotal={len(cases)}", file=output)
