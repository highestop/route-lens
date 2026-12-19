"""Verify current case IDs, entries and approved feature coverage."""
import json
import pathlib
import re

root = pathlib.Path(__file__).resolve().parents[1]
cases = json.loads((root / "Tests/Fixtures/cases.json").read_text())["cases"]
tests = (root / "Tests/AcceptanceTests.swift").read_text()
ids = [case["caseId"] for case in cases]
automated = [case for case in cases if case["mode"] == "automated"]
entries = re.findall(r'@Test\("([A-Z]+-\d+)', tests)
assert len(ids) == len(set(ids))
assert len(entries) == len(set(entries))
assert set(entries) == {case["caseId"] for case in automated}
for case in cases:
    assert all(case.get(field) for field in ["given", "when", "then", "feature", "entry"])
    if case["mode"] == "automated":
        assert case.get("data") and re.search(r"func " + case["entry"] + r"\(", tests)
    else:
        assert case.get("reason")
assert set(" ".join(case["feature"] for case in cases).split()) == {"EXIT", "LAN", "PROXY", "RUN", "UI"}
assert (root / "docs/product/spec.md").is_file()
print(f"Mapped {len(automated)} automated and {len(cases) - len(automated)} manual cases.")
