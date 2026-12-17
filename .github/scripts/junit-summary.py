"""Turns a Maestro JUnit report into a pass/fail table on the workflow run page.

Usage: python junit-summary.py <report.xml> <platform label>
Always exits 0; the Maestro step itself decides whether the job fails.
"""
import os
import sys
import xml.etree.ElementTree as ET


def main() -> None:
    report, label = sys.argv[1], sys.argv[2]
    out = os.environ.get("GITHUB_STEP_SUMMARY")
    lines = [f"## Maestro results: {label}", ""]

    if not os.path.exists(report):
        lines.append("No report was produced (the app or emulator likely failed to start).")
    else:
        cases = ET.parse(report).getroot().iter("testcase")
        rows, passed, failed = [], 0, 0
        for case in cases:
            problem = case.find("failure")
            if problem is None:
                problem = case.find("error")
            ok = problem is None
            passed += ok
            failed += not ok
            detail = "" if ok else (problem.get("message") or (problem.text or "")).strip().replace("\n", " ")[:200]
            rows.append(f"| {'PASS' if ok else 'FAIL'} | {case.get('name')} | {detail} |")
        lines += [f"**{passed} passed, {failed} failed**", "", "| Result | Flow | Detail |", "|---|---|---|"] + rows

    text = "\n".join(lines) + "\n"
    if out:
        with open(out, "a", encoding="utf-8") as f:
            f.write(text)
    print(text)


main()
