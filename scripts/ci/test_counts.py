"""Report the passed and total cases for a JUnit result."""
import os
import sys
from xml.etree import ElementTree as ET


cases = list(ET.parse(sys.argv[1]).iter("testcase"))
if not cases:
    raise SystemExit("JUnit report did not contain any tests.")
passed = sum(all(case.find(tag) is None for tag in ("failure", "error", "skipped")) for case in cases)
with open(os.environ["GITHUB_OUTPUT"], "a") as output:
    print(f"passed={passed}\ntotal={len(cases)}", file=output)
