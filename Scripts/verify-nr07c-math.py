#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0
"""NR07C/NR10.4: Swift Math Engine custody and math adapter test inventory.

The engine replaced its 0.1 line with 1.0 and withdrew the 0.1 tags. The
math adapter admits a 1.0.x release whose public tag, lock and clean checkout
agree. Until 1.0.0 ships, its 1.0.0 release candidates are admitted as a
named NR01 exception; revisions, branches and other minors are refused.
"""
import importlib.util
import json
import os
import pathlib
import platform
import re
import subprocess
import sys

ROOT = pathlib.Path(__file__).resolve().parents[1]
spec = importlib.util.spec_from_file_location("nr07d", ROOT / "Scripts/verify-nr07d-evidence.py")
checker = importlib.util.module_from_spec(spec)
spec.loader.exec_module(checker)

PACKAGE = ROOT / "Adapters/SwiftUIMDMath"
ENGINE = "swift-math-engine"
ENGINE_URL = "https://github.com/thorfuchs/swift-math-engine"
ENGINE_MINOR = (1, 0)
# NR01 exception: release candidates of 1.0.0 only, until 1.0.0 ships.
ENGINE_PRERELEASE = r"(-rc\.(0|[1-9]\d*))?"
EXPECTED_TESTS = 6

def normalize(url):
    return url.rstrip("/").removesuffix(".git").lower()

def custody():
    checker.require(platform.system() == "Darwin", "The math adapter renders on Apple platforms only")
    entries = json.loads((PACKAGE / "Package.resolved").read_text())["pins"]
    actual = {entry["identity"]: entry for entry in entries}
    checker.require(len(actual) == len(entries), "Duplicate pin identity")
    checker.require(ENGINE in actual and "swift-gfm" in actual, "Missing engine or root parser pin")
    engine = actual[ENGINE]
    checker.require(engine["kind"] == "remoteSourceControl" and normalize(engine["location"]) == ENGINE_URL,
                    "Unexpected engine source identity")
    state = engine["state"]
    checker.require(set(state) == {"version", "revision"}, "Engine is not a released version")
    version, revision = state["version"], state["revision"]
    checker.require(isinstance(version, str) and re.fullmatch(r"(0|[1-9]\d*)\.(0|[1-9]\d*)\.(0|[1-9]\d*)" + ENGINE_PRERELEASE, version)
                    and ("-" not in version or version.startswith("1.0.0-")),
                    "Engine version is not a release")
    checker.require(tuple(map(int, version.split("-")[0].split(".")))[:2] == ENGINE_MINOR,
                    f"Engine {version} is outside the admitted 1.0.x range")
    checker.require(re.fullmatch(r"[0-9a-f]{40}", revision), "Engine revision is not a full commit")
    ref = "refs/tags/" + version
    raw = subprocess.check_output(["git", "ls-remote", "--tags", ENGINE_URL, ref, ref + "^{}"], text=True)
    tags = dict(line.split("\t")[::-1] for line in raw.splitlines() if line)
    checker.require(tags.get(ref + "^{}", tags.get(ref)) == revision, "Engine public tag/lock mismatch")
    checkouts = PACKAGE / ".build/checkouts"
    found = [p for p in checkouts.iterdir() if p.is_dir() and p.name.lower() == ENGINE]
    checker.require(len(found) == 1, "Missing or duplicate engine checkout")
    checker.require(checker.git(found[0], "rev-parse", "HEAD") == revision, "Wrong engine checkout HEAD")
    checker.require(not checker.git(found[0], "status", "--porcelain", "--untracked-files=no"),
                    "Modified engine checkout")
    # Same receipt shape as verify-nr09b-producer.py, so the cross-scope
    # comparison of shared identities (swift-gfm) is exact.
    receipt = {identity: {**entry["state"], "location": entry["location"]}
               for identity, entry in sorted(actual.items())}
    evidence = os.environ.get("RUNNER_TEMP")
    if evidence:
        directory = pathlib.Path(evidence) / "swiftuimd-evidence" / "resolved"
        root = directory / "root.json"
        if root.exists():
            gfm = json.loads(root.read_text())["swift-gfm"]
            checker.require(receipt["swift-gfm"] == gfm,
                            "Math adapter resolved another Swift-GFM than the root")
        directory.mkdir(parents=True, exist_ok=True)
        (directory / "math.json").write_text(json.dumps(receipt, sort_keys=True, indent=2) + "\n")
        (directory / "math.Package.resolved").write_bytes((PACKAGE / "Package.resolved").read_bytes())
    for identity, entry in receipt.items():
        print(identity, json.dumps(entry, sort_keys=True))

def tests(logfile, evidence_dir):
    names = checker.inventory(PACKAGE / "Tests")
    checker.require(len(names) == EXPECTED_TESTS, f"Unexpected math test inventory: {len(names)}")
    checker.verify_groups(pathlib.Path(logfile).read_text(errors="strict"), [names])
    png = pathlib.Path(evidence_dir) / "nr07c-engine-math.png"
    checker.require(png.is_file() and png.stat().st_size > 0, "Missing engine math evidence")
    print(len(names), "exact math methods started and passed")

if __name__ == "__main__":
    mode, *extra = sys.argv[1:]
    if mode == "custody":
        custody()
    elif mode == "tests":
        tests(*extra)
    else:
        raise SystemExit("Unknown mode")
