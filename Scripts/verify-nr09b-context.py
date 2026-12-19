#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0
"""Exact NR09B context test inventories; reuse the established log verifier."""
import importlib.util
import pathlib
import sys

ROOT = pathlib.Path(__file__).resolve().parents[1]
spec = importlib.util.spec_from_file_location("nr07d", ROOT / "Scripts/verify-nr07d-evidence.py")
checker = importlib.util.module_from_spec(spec)
spec.loader.exec_module(checker)

if __name__ == "__main__":
    scope, logfile = sys.argv[1:]
    if scope == "root":
        groups = [checker.inventory(ROOT / "Tests/SwiftUIMDCoreTests"),
                  checker.inventory(ROOT / "Tests/SwiftUIMDEditorCoreTests"),
                  checker.inventory(ROOT / "Tests/SwiftUIMDDocumentStylesTests")]
        expected = [154, 44, 5]
        if sys.platform == "darwin":
            groups.append(checker.inventory(ROOT / "Tests/SwiftUIMDTests"))
            expected.append(125)
    elif scope == "highlight":
        tests = ROOT / "Adapters/SwiftUIMDHighlight/Tests"
        groups = [checker.inventory(tests / "SwiftUIMDHighlightTests")]
        expected = [7]
        if sys.platform == "darwin":
            groups.append(checker.inventory(tests / "SwiftUIMDHighlightNativeTests"))
            expected.append(1)
    elif scope == "witness":
        groups = [checker.inventory(ROOT / "Qualification/NR09A/Tests")]
        expected = [18]
    else:
        raise SystemExit("Unknown scope")
    checker.require([len(g) for g in groups] == expected, "Unexpected context test inventory")
    checker.verify_groups(pathlib.Path(logfile).read_text(errors="strict"), groups)
