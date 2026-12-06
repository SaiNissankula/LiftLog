"""Calculate the TestFlight version from reviewed changes on the first-parent history."""
import argparse
import re
import subprocess


def git(*args):
    return subprocess.check_output(["git", *args], text=True).splitlines()


def version(check_pr):
    # Actions checks out the proposed merge on PR runs. Its first parent is the
    # exact base being tested, including any other already-merged declarations.
    if check_pr:
        changes = git("diff", "--no-renames", "--name-status", "HEAD^1", "HEAD", "--", ".changes/")
        if len(changes) != 1 or not re.fullmatch(r"A\t\.changes/[a-z0-9][a-z0-9-]*\.(patch|minor)", changes[0]):
            raise SystemExit("Add exactly one new .changes/<short-description>.patch or .minor file.")

    minor, patch = 1, 0  # The first TestFlight release was 0.1.
    for path in git("log", "--first-parent", "--diff-merges=first-parent", "--reverse",
                    "--no-renames", "--diff-filter=A", "--format=", "--name-only", "HEAD",
                    "--", ".changes/*.patch", ".changes/*.minor"):
        if path.endswith(".minor"):
            minor, patch = minor + 1, 0
        elif path.endswith(".patch"):
            patch += 1
    return f"0.{minor}.{patch}"


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--check-pr", action="store_true")
    print(version(parser.parse_args().check_pr))
