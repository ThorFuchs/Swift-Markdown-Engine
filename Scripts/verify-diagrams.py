#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0
"""0.3.0: Swift-Diagrams custody and diagrams harness test inventory.

The `Diagrams` trait admits Swift-Diagrams 0.3.x. Every package the harness
resolves must be a released version whose public tag, lock and clean
checkout agree; branches and revisions are refused (NR01). Identities that
the root also resolves must be the very same releases.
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

PACKAGE = ROOT / "Adapters/SwiftUIMDDiagrams"
PRODUCER = "swift-diagrams"
PRODUCER_URL = "https://github.com/thorfuchs/swift-diagrams"
PRODUCER_MINOR = (0, 3)
EXPECTED_TESTS = 6

def normalize(url):
    return url.rstrip("/").removesuffix(".git").lower()

def custody():
    checker.require(platform.system() == "Darwin", "The diagram engines render on Apple platforms only")
    entries = json.loads((PACKAGE / "Package.resolved").read_text())["pins"]
    actual = {entry["identity"]: entry for entry in entries}
    checker.require(len(actual) == len(entries), "Duplicate pin identity")
    checker.require(PRODUCER in actual and "swift-gfm" in actual, "Missing Swift-Diagrams or root parser pin")
    checker.require(normalize(actual[PRODUCER]["location"]) == PRODUCER_URL, "Unexpected Swift-Diagrams source identity")
    checkouts = PACKAGE / ".build/checkouts"
    for identity, entry in sorted(actual.items()):
        checker.require(entry["kind"] == "remoteSourceControl", "Not a remote package: " + identity)
        state = entry["state"]
        checker.require(set(state) == {"version", "revision"}, "Not a released version: " + identity)
        version, revision = state["version"], state["revision"]
        checker.require(isinstance(version, str) and re.fullmatch(r"(0|[1-9]\d*)\.(0|[1-9]\d*)\.(0|[1-9]\d*)", version),
                        "Not a stable release: " + identity)
        checker.require(re.fullmatch(r"[0-9a-f]{40}", revision), "Revision is not a full commit: " + identity)
        ref = "refs/tags/" + version
        raw = subprocess.check_output(["git", "ls-remote", "--tags", entry["location"], ref, ref + "^{}"], text=True)
        tags = dict(line.split("\t")[::-1] for line in raw.splitlines() if line)
        checker.require(tags.get(ref + "^{}", tags.get(ref)) == revision, "Public tag/lock mismatch: " + identity)
        found = [p for p in checkouts.iterdir() if p.is_dir() and p.name.lower() == identity]
        checker.require(len(found) == 1, "Missing or duplicate checkout: " + identity)
        checker.require(checker.git(found[0], "rev-parse", "HEAD") == revision, "Wrong checkout HEAD: " + identity)
        checker.require(not checker.git(found[0], "status", "--porcelain", "--untracked-files=no"),
                        "Modified checkout: " + identity)
    version = actual[PRODUCER]["state"]["version"]
    checker.require(tuple(map(int, version.split(".")))[:2] == PRODUCER_MINOR,
                    f"Swift-Diagrams {version} is outside the admitted 0.3.x range")
    # Same receipt shape as verify-nr09b-producer.py, so shared identities compare exactly.
    receipt = {identity: {**entry["state"], "location": entry["location"]}
               for identity, entry in sorted(actual.items())}
    evidence = os.environ.get("RUNNER_TEMP")
    if evidence:
        directory = pathlib.Path(evidence) / "swiftuimd-evidence" / "resolved"
        root = directory / "root.json"
        if root.exists():
            old = json.loads(root.read_text())
            for identity in receipt.keys() & old.keys():
                checker.require(receipt[identity] == old[identity],
                                "Diagrams harness resolved another release than the root: " + identity)
        directory.mkdir(parents=True, exist_ok=True)
        (directory / "diagrams.json").write_text(json.dumps(receipt, sort_keys=True, indent=2) + "\n")
        (directory / "diagrams.Package.resolved").write_bytes((PACKAGE / "Package.resolved").read_bytes())
    for identity, entry in receipt.items():
        print(identity, json.dumps(entry, sort_keys=True))

def tests(logfile):
    names = checker.inventory(PACKAGE / "Tests")
    checker.require(len(names) == EXPECTED_TESTS, f"Unexpected diagrams test inventory: {len(names)}")
    checker.verify_groups(pathlib.Path(logfile).read_text(errors="strict"), [names])
    print(len(names), "exact diagrams methods started and passed")

if __name__ == "__main__":
    mode, *extra = sys.argv[1:]
    if mode == "custody":
        custody()
    elif mode == "tests":
        tests(*extra)
    else:
        raise SystemExit("Unknown mode")
