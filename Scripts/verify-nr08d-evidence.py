#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0
"""Reuse the NR07D verified identity checker, add NR08D combined consumer inventory."""
import collections
import importlib.util
import pathlib
import re
import sys
import struct

ROOT = pathlib.Path(__file__).resolve().parents[1]
spec = importlib.util.spec_from_file_location("nr07d", ROOT / "Scripts/verify-nr07d-evidence.py")
checker = importlib.util.module_from_spec(spec)
spec.loader.exec_module(checker)
checker.PINS["swift-highlight"] = ("1.1.0", "50b0dcf73cb8c27d0d402f52efa1e294cc3d50ee")
HIGHLIGHT = ROOT / "Adapters/SwiftUIMDHighlight"
INTEGRATED = ROOT / "Qualification/NR08D"
PACKAGES = {"root": ROOT, "adapter": checker.ADAPTER, "highlight": HIGHLIGHT, "integrated": INTEGRATED}
# 0.2.0 (P0-8): the root itself resolves every trait-guarded engine
# dependency (Swift Math Engine brings swift-crypto and swift-asn1);
# consumers that select traits resolve only those.
ROOT_PINS = ["swift-docstudio", "swift-gfm", "swift-highlight"] + (
    ["swift-asn1", "swift-crypto", "swift-math-engine"]
    # 0.3.0: the `Diagrams` trait resolves Swift-Diagrams and its engines.
    # The engines need Swift-JSON whatever Swift-Highlight resolves to.
    + ["swift-diagrams", "swift-mermaid", "swift-echarts", "swift-vega-lite", "swift-antv", "swift-graphviz",
       "swift-plantuml", "swift-vectorkit", "swift-json"]
    if sys.platform == "darwin" else [])
PINS = {
    "root": ROOT_PINS,
    # DS01: every package on the root path resolves Swift-DocStudio too.
    "adapter": ["swift-docstudio", "swift-gfm", "swift-katex", "swift-mermaid"],
    "highlight": ["swift-docstudio", "swift-gfm", "swift-highlight"],
    "integrated": ["swift-docstudio", "swift-gfm", "swift-highlight", "swift-katex", "swift-mermaid"],
}

def tests(scope, log):
    if scope == "root":
        groups = [checker.inventory(ROOT / "Tests" / target) for target in
                  ("SwiftUIMDCoreTests", "SwiftUIMDTests")]
        expected = [51, 45]
    elif scope == "adapter":
        groups = [checker.inventory(checker.ADAPTER / "Tests")]
        # 0.3.0: the Mermaid registration test moved to the diagrams harness.
        expected = [7]
    elif scope == "integrated":
        groups = [checker.inventory(INTEGRATED / "Tests")]
        expected = [2]
    else:
        groups = [checker.inventory(HIGHLIGHT / "Tests" / target) for target in
                  ("SwiftUIMDHighlightTests", "SwiftUIMDHighlightNativeTests")]
        expected = [4, 1]
    checker.require([len(group) for group in groups] == expected, "Unexpected target test inventory")
    checker.verify_groups(log.read_text(errors="strict"), groups)

def highlight_ios_floors(logfile, integrated=False):
    log = logfile.read_text(errors="strict")
    checker.require("** BUILD SUCCEEDED **" in log, "Missing successful iOS build receipt")
    targets = collections.defaultdict(set)
    for line in log.splitlines():
        if "builtin-Swift-Compilation -- " not in line:
            continue
        module = re.search(r"(?:^|\s)-module-name\s+(\w+)(?:\s|$)", line)
        target = re.search(r"(?:^|\s)-target\s+(arm64|x86_64)-apple-ios(\d+(?:\.\d+)?)-simulator(?:\s|$)", line)
        if module and target:
            targets[module[1]].add((target[1], tuple(map(int, target[2].split(".")))))
    floors = {"SwiftUIMDCore": (18, 0), "SwiftUIMDHighlight": (18, 0), "SwiftHighlight": (18, 0)}
    if integrated:
        floors.update({"SwiftUIMDIntegratedQualification": (18, 0), "SwiftUIMD": (18, 0),
                       "SwiftUIMDRich": (18, 0), "KaTeX": (17, 0), "Mermaid": (18, 0)})
    for module, floor in floors.items():
        checker.require(targets[module] == {(a, floor) for a in ("arm64", "x86_64")},
                        f"Unexpected compiler targets for {module}: {targets[module]}")
        print(module, sorted(targets[module]))
    gfm = targets["SwiftGFM"]
    checker.require({a for a, v in gfm} == {"arm64", "x86_64"} and all(v <= (18, 0) for a, v in gfm),
                    f"Incompatible/missing SwiftGFM targets: {gfm}")
    print("SwiftGFM", sorted(gfm))

def png_size(path):
    with path.open("rb") as stream:
        header = stream.read(24)
    checker.require(len(header) == 24 and header[:8] == b"\x89PNG\r\n\x1a\n"
                    and header[12:16] == b"IHDR", "Invalid PNG header: " + str(path))
    w, h = struct.unpack(">II", header[16:24])
    checker.require(0 < w <= 4096 and 0 < h <= 4096, "Invalid witness dimensions")
    return w, h

def integrated_receipt(directory):
    raw = (directory / "nr08d-integrated-receipt.txt").read_text()
    pairs = [line.split("=", 1) for line in raw.splitlines() if line]
    checker.require(all(len(pair) == 2 for pair in pairs), "Malformed receipt")
    actual = dict(pairs)
    checker.require(len(actual) == len(pairs), "Duplicate receipt key")
    expected = {
        "richOccurrences": "7", "richReady": "6", "richRefused": "1",
        "inlineAttachments": "3", "standaloneImages": "1", "highlightedBlocks": "2",
        "planBuilds": "3", "analysisAttempts": "1",
        # Editor performance P1-2: a return to an earlier appearance or style
        # reuses the shared native layout of identical inputs (13 before).
        "nativePreparations": "11",
        # 0.2.0 (P0-2): repeats are answered by the content-keyed engine
        # host, so the provider's own cache reports no hits.
        "producerCalls": "12", "cacheHits": "0",
    }
    wrong = [f"{key}: {actual.get(key)!r} != {value!r}" for key, value in expected.items()
             if actual.get(key) != value]
    checker.require(not wrong, "Incorrect integrated receipt " + "; ".join(wrong))
    wide = png_size(directory / "nr08d-light-wide.png")
    narrow = png_size(directory / "nr08d-light-narrow.png")
    checker.require(wide[0] == 664 and narrow[0] == 264 and narrow[1] > wide[1],
                    f"Unexpected wide/narrow evidence: {wide}, {narrow}")
    checker.require(actual.get("wide") == f"{wide[0]}x{wide[1]}" and
                    actual.get("narrow") == f"{narrow[0]}x{narrow[1]}",
                    "PNG dimensions do not match receipt")
    for name in ("nr08d-dark-wide.png", "nr08d-revoked.png", "nr08d-code.png"):
        png_size(directory / name)
    for name, minimum in (("wideGreen", 1000), ("wideRed", 5),
                          ("darkGreen", 1000), ("darkRed", 5)):
        checker.require(int(actual.get(name, "-1")) > minimum, "Missing ink evidence: " + name)
    fixture = (directory / "nr08d-fixture.md").read_bytes()
    checker.require(0 < len(fixture) < 4096 and b"sample.png" in fixture and
                    b"not-admitted.png" in fixture and b"nr08d-unknown" in fixture,
                    "Missing authored fixture receipt")
    print("Integrated receipt and PNG headers PASS; independent visual review still required")

if __name__ == "__main__":
    mode, *args = sys.argv[1:]
    if mode == "self-test":
        checker.self_test()
        sys.exit(0)
    if mode == "integrated-receipt":
        integrated_receipt(pathlib.Path(args[0]))
        sys.exit(0)
    scope, *extra = args
    checker.require(scope in PACKAGES, "Unknown scope")
    if mode == "pins":
        checker.pins(PACKAGES[scope], PINS[scope], pathlib.Path(extra[0]) if extra else None)
    elif mode == "tests":
        tests(scope, pathlib.Path(extra[0]))
    elif mode == "ios-floors":
        if scope in ("highlight", "integrated"):
            highlight_ios_floors(pathlib.Path(extra[0]), integrated=scope == "integrated")
        else:
            checker.ios_floors(scope, pathlib.Path(extra[0]))
    else:
        raise SystemExit("Unknown check mode")
