#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0
# Qualifies the document compiler end to end: Examples/Qualification.md
# (front matter, formulas, five diagram languages, a local image, tables,
# lists, footnotes) through the swift-markdown CLI into every target, then
# checks each output with an independent reader where one is installed.
#
#   Scripts/qualify-compiler.sh <output directory>
#
# On macOS every diagram must render: the build is strict. On Linux no
# diagram backend is linked, so the build is a preview and every diagram is
# expected to fall back to its source; everything else must still render.
# Optional readers: EPUBCHECK_JAR (EPUBCheck 5.x), TYPST_BIN (Typst CLI
# 0.15.1), pandoc, pdfinfo/pdftotext (poppler), soffice (LibreOffice, ODT).
set -euo pipefail
root="$(cd "$(dirname "$0")/.." && pwd)"
cd "$root"
out="${1:?usage: qualify-compiler.sh <output directory>}"
rm -rf "$out"
swift build --product swift-markdown >/dev/null
bin="$(swift build --show-bin-path)/swift-markdown"
input=Examples/Qualification.md
targets=html,pdf,epub,typst,odt,text,trace,manifest

if [[ "$(uname)" == "Darwin" ]]; then
  "$bin" build "$input" --out "$out" --target "$targets" --strict 2> "$out.log" || { cat "$out.log" >&2; exit 1; }
else
  "$bin" build "$input" --out "$out" --target "$targets" 2> "$out.log"
  # Without backends only diagrams may be missing: 5 diagrams, nothing else.
  unexpected="$(grep -E '^(warning|error) ' "$out.log" | grep -vE 'missing-capability|diagram-as-source' || true)"
  if [[ -n "$unexpected" ]]; then echo "unexpected diagnostics:" >&2; echo "$unexpected" >&2; exit 1; fi
  # Each missing diagram once per writer that falls back, deduplicated by location.
  test "$(grep 'diagram-as-source' "$out.log" | grep -o '@[0-9]*\.\.[0-9]*' | sort -u | wc -l)" -eq 5
fi
cat "$out.log"
fail() { echo "qualification: $*" >&2; exit 1; }
# The typesetter must draw every picture it was given.
if grep -q 'pdf-warning' "$out.log"; then fail "Typst warned while typesetting the PDF"; fi

# Front matter is metadata, never a heading.
grep -q '^front-matter span=0\.\.[0-9]* fields=title,author,lang$' "$out/trace.txt" || fail "trace lacks front matter"
grep -q '<title>Wärmeleitung in dünnen Platten</title>' "$out/index.html" || fail "HTML title"
grep -q 'lang="de"' "$out/index.html" || fail "HTML language"
if grep -q 'title: Wärmeleitung' "$out/index.html" "$out/document.txt"; then fail "YAML leaked into the body"; fi
# Explicit semantic options: the same bytes under each option set, the
# effective options on standard error. Front matter and diagram languages
# are the only intended differences.
for semantics in "publication:--semantics publication" "standard:--semantics standard" \
  "math+mermaid:--math-languages math --diagram-languages mermaid --front-matter off"; do
  name="${semantics%%:*}"
  "$bin" trace "$input" ${semantics#*:} > "$out.trace-$name.txt" 2> "$out.trace-$name.log"
  echo "trace $name: $(grep '^options ' "$out.trace-$name.log") blocks=$(grep -c '^block ' "$out.trace-$name.txt")"
done
cmp -s <(grep -v '^options\|^front-matter\|^block\|^  occ' "$out.trace-standard.txt") \
  <(grep -v '^options\|^front-matter\|^block\|^  occ' "$out.trace-math+mermaid.txt") || fail "option sets differ beyond blocks"
grep -q 'code.plantuml' "$out.trace-math+mermaid.txt" || fail "PlantUML must stay code with Mermaid-only options"
# Formulas: MathML with the engine's page CSS; the code fence stays literal.
test "$(grep -o '<math ' "$out/index.html" | wc -l)" -ge 14 || fail "HTML formulas"
grep -q 'math.swiftmath .swiftmath-rule-table' "$out/index.html" || fail "Swift Math CSS"
grep -qF '// $x^2$ bleibt hier wörtlich' "$out/document.txt" || fail "math inside code must stay literal"
grep -q '<img src="data:image/png;base64,' "$out/index.html" || fail "local image"
# Typst and PDF.
head -2 "$out/main.typ" | grep -q '#set text(lang: "de")' || fail "Typst language"
head -c 5 "$out/document.pdf" | grep -q '%PDF-' || fail "PDF header"
if command -v pdfinfo >/dev/null; then
  pdfinfo "$out/document.pdf" 2>/dev/null | grep -q '^Title: *Wärmeleitung in dünnen Platten' || fail "PDF title"
  pdftotext "$out/document.pdf" - | grep -q 'Randbedingungen' || fail "PDF text"
fi
if [[ -n "${TYPST_BIN:-}" ]]; then "$TYPST_BIN" compile "$out/main.typ" "$out/typst-cli.pdf"; fi
# EPUB and DOCX through independent readers.
if [[ -n "${EPUBCHECK_JAR:-}" ]]; then java -jar "$EPUBCHECK_JAR" "$out/document.epub"; fi
# Word: a preview of its own, because Office Math has no column rule for the array. That is the only loss.
"$bin" build "$input" --out "$out.docx" --target docx 2> "$out.docx.log"
cat "$out.docx.log"
test "$(grep -c '^warning math-approximated' "$out.docx.log")" -eq 1 || fail "DOCX reports the array's rule"
if grep -q 'math-as-source' "$out.docx.log"; then fail "DOCX writes every formula as an equation"; fi
cp "$out.docx/document.docx" "$out/document.docx"
test "$(unzip -p "$out/document.docx" word/document.xml | grep -o '<m:oMath>' | wc -l)" -ge 10 || fail "DOCX equations"
if command -v pandoc >/dev/null; then
  pandoc "$out/document.docx" -t markdown > "$out/docx-readback.md"
  grep -qF '\frac{\partial\mathit{u}}{\partial\mathit{t}}' "$out/docx-readback.md" || fail "DOCX equation read back"
  if grep -q 'title: Wärmeleitung' "$out/docx-readback.md"; then fail "YAML leaked into DOCX"; fi
fi
# ODT: every formula an editable MathML object; LibreOffice opens it.
test "$(unzip -l "$out/document.odt" | grep -c 'Object[0-9]*/content.xml')" -ge 12 || fail "ODT formula objects"
if command -v soffice >/dev/null; then
  profile="$(mktemp -d)"
  soffice "-env:UserInstallation=file://$profile" --headless --convert-to pdf --outdir "$out.odt-check" "$out/document.odt" >/dev/null 2>&1
  rm -rf "$profile"
  pdftotext "$out.odt-check/document.pdf" - | grep -q 'Randbedingungen' || fail "LibreOffice reads the ODT"
  # The sign it shows where a formula lacks something.
  if pdftotext "$out.odt-check/document.pdf" - | grep -q '¿'; then fail "LibreOffice reads every formula of the ODT"; fi
fi
# LaTeX: a preview of its own, because LaTeX writes the array with a column rule as code.
"$bin" build "$input" --out "$out.latex" --target latex 2> "$out.latex.log"
cat "$out.latex.log"
test "$(grep -c 'fallback:math-as-source' "$out.latex.log")" -eq 1 || fail "LaTeX keeps every other formula as TeX"
grep -q '^\\documentclass\[11pt,a4paper\]{article}' "$out.latex/document.tex" || fail "LaTeX article"
grep -qF '\title{Wärmeleitung in dünnen Platten}' "$out.latex/document.tex" || fail "LaTeX title"
grep -qF '\frac{\partial u}{\partial t}' "$out.latex/document.tex" || fail "LaTeX formula"
if [[ "$(uname)" == "Darwin" ]]; then
  # Real diagrams: SVG in HTML, PNG in Word, assets in Typst.
  test "$(grep -o '<figure class="diagram' "$out/index.html" | wc -l)" -eq 5 || fail "HTML diagrams"
  test "$(unzip -l "$out/document.docx" | grep -c 'word/media/.*\.png')" -ge 5 || fail "DOCX diagram pictures"
  test "$(unzip -l "$out/document.odt" | grep -c 'Pictures/.*\.png')" -ge 5 || fail "ODT diagram pictures"
fi
echo "qualification passed: $out"
