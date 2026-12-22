#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0
# Reproduces the as-built evidence of Docs/AS-BUILT.md on one machine.
# Set EPUBCHECK_JAR to an EPUBCheck 5.x jar to validate the EPUB output, and
# TYPST_BIN to the Typst CLI matching SwiftMathTypst (0.15.1) to compile Typst.
# With pandoc on PATH, the DOCX equations are read back independently as TeX.
set -euo pipefail
root="$(cd "$(dirname "$0")/.." && pwd)"
cd "$root"
swift --version
swift package show-dependencies --format json > /tmp/engine-dependencies.json
if ! swift test > /tmp/engine-test.log 2>&1; then
  grep -E "error:|✘|recorded an issue|Fatal error|Test run with" /tmp/engine-test.log | sort -u | head -80 || true
  tail -40 /tmp/engine-test.log
  exit 1
fi
grep -E "Test run with|tests? (passed|failed)" /tmp/engine-test.log

swift build --product swift-markdown
bin="$(swift build --show-bin-path)/swift-markdown"
out="$(mktemp -d)"
"$bin" trace Examples/Pilot.md > "$out/trace.txt"
"$bin" build Examples/Pilot.md --out "$out/preview"
if "$bin" build Examples/Pilot.md --out "$out/strict" --strict --no-diagrams; then
  echo "strict publication unexpectedly succeeded without a diagram provider" >&2; exit 1
fi
test ! -e "$out/strict"
"$bin" build Examples/Pilot.md --out "$out/epub" --target epub,manifest
if [[ -n "${EPUBCHECK_JAR:-}" ]]; then java -jar "$EPUBCHECK_JAR" "$out/epub/document.epub"; fi
"$bin" build Examples/Pilot.md --out "$out/typst" --target typst
if [[ -n "${TYPST_BIN:-}" ]]; then "$TYPST_BIN" compile "$out/typst/main.typ" "$out/typst/main.pdf"; fi
"$bin" build Examples/Pilot.md --out "$out/docx" --target docx
unzip -p "$out/docx/document.docx" word/document.xml | grep -q '<m:oMathPara>'
if command -v pandoc >/dev/null; then pandoc "$out/docx/document.docx" -t markdown | grep -qF '\frac{1}{2}'; fi
"$bin" plan Examples/Pilot.md --visible 0..2 --prefetch 2

(cd Clients/HeadlessClient && swift build && "$(swift build --show-bin-path)/HeadlessClient" ../../Examples/Pilot.md)
for side in Baseline Candidate; do
  (cd "Clients/WriterParity/$side" && swift build >/dev/null && "$(swift build --show-bin-path)/WriterParity" ../../../Examples/Pilot.md) > "$out/parity-$side.txt"
done
diff "$out/parity-Baseline.txt" "$out/parity-Candidate.txt" && echo "writer parity: identical"
if [[ "$(uname)" == "Darwin" ]]; then (cd Clients/AppleClient && swift build); fi
echo "evidence in $out"
