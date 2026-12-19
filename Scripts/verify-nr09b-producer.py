#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0
"""Check compatible release resolution, exact custody and unchanged scope receipts.

Historical NR07/NR08 verification scripts remain immutable evidence tools.
This active check admits version ranges, not arbitrary branches or revisions.
"""
import importlib.util
import json
import os
import pathlib
import re
import subprocess
import sys

ROOT = pathlib.Path(__file__).resolve().parents[1]
spec = importlib.util.spec_from_file_location("nr08d", ROOT / "Scripts/verify-nr08d-evidence.py")
module = importlib.util.module_from_spec(spec)
spec.loader.exec_module(module)
checker = module.checker

MINIMA = {
    "swift-gfm": (1, 3, 0),
    "swift-highlight": (1, 1, 0),
    "swift-katex": (0, 2, 1),
    # 0.3.0: Swift-Mermaid 0.4 is shared by the Diagrams trait and the rich adapter.
    "swift-mermaid": (0, 4, 1),
    # Swift-Diagrams and the engines it links (pre-1.0: minor-compatible).
    "swift-diagrams": (0, 3, 0),
    "swift-echarts": (0, 2, 1),
    "swift-vega-lite": (0, 1, 1),
    "swift-antv": (0, 1, 1),
    "swift-graphviz": (0, 1, 0),
    "swift-plantuml": (0, 1, 0),
    # The engines admit Swift-VectorKit from 0.1.0, so the root resolves its
    # newest minor: 0.3.0 (2026-12-18) adds visionOS only, same API.
    "swift-vectorkit": (0, 3, 0),
    "swift-math-engine": (1, 0, 1),
    # Transitive producers of Swift Math Engine, at its declared minima.
    "swift-crypto": (5, 2, 0),
    "swift-asn1": (1, 2, 0),
    # Transitive producer of Swift-Highlight 1.4.0 and later.
    "swift-json": (1, 11, 0),
    # DS01: DocumentStyles, the one semantic stylesheet (pre-1.0).
    "swift-docstudio": (0, 8, 0),
}
URLS = {
    "swift-gfm": "https://github.com/ThorFuchs/Swift-GFM.git",
    "swift-highlight": "https://github.com/ThorFuchs/Swift-Highlight.git",
    "swift-katex": "https://github.com/ThorFuchs/Swift-KaTeX.git",
    "swift-mermaid": "https://github.com/ThorFuchs/Swift-Mermaid.git",
    "swift-diagrams": "https://github.com/ThorFuchs/Swift-Diagrams.git",
    "swift-echarts": "https://github.com/ThorFuchs/Swift-ECharts.git",
    "swift-vega-lite": "https://github.com/ThorFuchs/Swift-Vega-Lite.git",
    "swift-antv": "https://github.com/ThorFuchs/Swift-AntV.git",
    "swift-graphviz": "https://github.com/ThorFuchs/Swift-GraphViz.git",
    "swift-plantuml": "https://github.com/ThorFuchs/Swift-PlantUML.git",
    "swift-vectorkit": "https://github.com/ThorFuchs/Swift-VectorKit.git",
    "swift-math-engine": "https://github.com/ThorFuchs/Swift-Math-Engine.git",
    "swift-crypto": "https://github.com/apple/swift-crypto.git",
    "swift-asn1": "https://github.com/apple/swift-asn1.git",
    "swift-json": "https://github.com/ThorFuchs/Swift-JSON.git",
    "swift-docstudio": "https://github.com/ThorFuchs/Swift-DocStudio.git",
}

def normalize(url):
    return url.rstrip("/").removesuffix(".git").lower()

# The NR01 exception for Swift Math Engine release candidates ended with 1.0.1:
# every producer is a stable release.
PRERELEASE = {}

def stable_tuple(version, identity=None):
    if identity in PRERELEASE and isinstance(version, str) and re.fullmatch(PRERELEASE[identity], version):
        return tuple(map(int, version.split("-")[0].split(".")))
    checker.require(isinstance(version, str) and re.fullmatch(r"(0|[1-9]\d*)\.(0|[1-9]\d*)\.(0|[1-9]\d*)", version),
                    "Expected stable SemVer, not a branch or prerelease")
    return tuple(map(int, version.split(".")))

def check(scope, checkout_dir):
    if scope == "witness":
        package = ROOT / "Qualification/NR09A"
        expected = ["swift-docstudio", "swift-gfm"]
    elif scope == "comparison":
        package = ROOT / "Qualification/NR09D"
        expected = ["swift-docstudio", "swift-gfm"]
    else:
        checker.require(scope in module.PACKAGES, "Unknown package scope")
        package = module.PACKAGES[scope]
        expected = module.PINS[scope]
    lock = package / "Package.resolved"
    entries = json.loads(lock.read_text())["pins"]
    actual = {entry["identity"]: entry for entry in entries}
    # A scope without a lock resolves the newest compatible Swift-Highlight;
    # from 1.4.0 it depends on Swift-JSON, which then belongs to the closure.
    highlight = actual.get("swift-highlight", {}).get("state", {}).get("version")
    if "swift-highlight" in expected and isinstance(highlight, str) and \
            stable_tuple(highlight, "swift-highlight") >= (1, 4, 0) and "swift-json" not in expected:
        expected = list(expected) + ["swift-json"]
    checker.require(len(entries) == len(actual) and set(actual) == set(expected), "Unexpected pin closure")
    checkouts = checkout_dir or package / ".build/checkouts"
    receipt = {}
    for identity in sorted(expected):
        entry = actual[identity]
        state = entry["state"]
        checker.require(entry["kind"] == "remoteSourceControl" and normalize(entry["location"]) == normalize(URLS[identity]),
                        "Unexpected source identity: " + identity)
        version = state.get("version")
        selected = stable_tuple(version, identity)
        floor = MINIMA[identity]
        ceiling = (floor[0] + 1, 0, 0) if floor[0] else (0, floor[1] + 1, 0)
        checker.require(floor <= selected < ceiling, "Outside admitted compatible range: " + identity)
        revision = state.get("revision")
        checker.require(isinstance(revision, str) and re.fullmatch(r"[a-f0-9]{40}", revision)
                        and set(state) == {"version", "revision"}, "Invalid released identity")
        found = [p for p in checkouts.iterdir() if p.is_dir() and p.name.lower() == identity]
        checker.require(len(found) == 1, "Missing or duplicate checkout: " + identity)
        checker.require(checker.git(found[0], "rev-parse", "HEAD") == revision, "Wrong checkout HEAD: " + identity)
        checker.require(not checker.git(found[0], "status", "--porcelain", "--untracked-files=no"),
                        "Modified dependency: " + identity)
        # Exact immutable public tag and checkout must agree with the
        # resolver receipt. Support both annotated and lightweight tags.
        ref = "refs/tags/" + version
        raw = subprocess.check_output(["git", "ls-remote", "--tags", URLS[identity], ref, ref + "^{}"], text=True)
        tags = dict(line.split("\t")[::-1] for line in raw.splitlines() if line)
        checker.require(tags.get(ref + "^{}", tags.get(ref)) == revision, "Public tag/lock mismatch: " + identity)
        receipt[identity] = {"version": version, "revision": revision, "location": entry["location"]}
        print(identity, version, revision, "clean")
    evidence = os.environ.get("RUNNER_TEMP")
    if evidence:
        directory = pathlib.Path(evidence) / "swiftuimd-evidence" / "resolved"
        directory.mkdir(parents=True, exist_ok=True)
        path = directory / (scope + ".json")
        if path.exists():
            checker.require(json.loads(path.read_text()) == receipt, "Dependency graph drift during qualification")
        # A combined consumer must use the same release identities as its
        # separately tested constituents, not merely a compatible version.
        for other in directory.glob("*.json"):
            old = json.loads(other.read_text())
            for identity in receipt.keys() & old.keys():
                checker.require(receipt[identity] == old[identity], "Cross-scope producer mismatch: " + identity)
        path.write_text(json.dumps(receipt, sort_keys=True, indent=2) + "\n")
        (directory / (scope + ".Package.resolved")).write_bytes(lock.read_bytes())

if __name__ == "__main__":
    scope, *extra = sys.argv[1:]
    checker.require(len(extra) <= 1, "Expected at most one checkout directory")
    check(scope, pathlib.Path(extra[0]) if extra else None)
