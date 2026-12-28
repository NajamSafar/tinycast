#!/usr/bin/env python3
"""Compare two .xcresult bundles and fail on any test that only the second one fails.

Usage: compare-test-results.py BASELINE.xcresult CANDIDATE.xcresult
"""

import json
import subprocess
import sys


def cases(bundle):
    output = subprocess.run(
        ["xcrun", "xcresulttool", "get", "test-results", "tests", "--path", bundle],
        check=True, capture_output=True, text=True,
    ).stdout
    found = {}

    def messages(node):
        if node.get("nodeType") == "Failure Message":
            yield node["name"]
        for child in node.get("children", []):
            yield from messages(child)

    def walk(node):
        if node.get("nodeType") == "Test Case":
            key = node.get("nodeIdentifier") or node["name"]
            found[key] = (node.get("result"), list(messages(node)))
            return
        for child in node.get("children", []):
            walk(child)

    for node in json.loads(output)["testNodes"]:
        walk(node)
    if not found:
        sys.exit(f"::error::{bundle} holds no test results")
    return found


def main():
    baseline, candidate = cases(sys.argv[1]), cases(sys.argv[2])
    print(f"baseline ran {len(baseline)} tests, candidate ran {len(candidate)}")
    regressions = []
    for name, (result, details) in sorted(candidate.items()):
        if result != "Failed":
            continue
        before, old_details = baseline.get(name, ("Missing", []))
        print(f"\n{name}\n  baseline: {before}\n  candidate: Failed")
        for label, lines in (("baseline", old_details), ("candidate", details)):
            for line in lines:
                print(f"    {label}: {line}")
        if before != "Failed":
            regressions.append(name)
    missing = sorted(
        name for name, (result, _) in baseline.items() if result == "Passed" and name not in candidate)
    for name in missing:
        print(f"\n{name}\n  passed in the baseline and did not run in the candidate")
    if regressions or missing:
        sys.exit(f"::error::{len(regressions)} regressions, {len(missing)} tests missing")
    print("\nEvery failure also fails in the baseline.")


main()
