#!/bin/sh
# SPDX-License-Identifier: Apache-2.0
# Adapted from Swift-JSON's test_cli_program.sh; Copyright 2026 Thor Fuchs.
# Installs a packaged mdc into an empty directory and runs it there with an empty
# environment. Needs only sh, tar, grep, sed and coreutils, so it runs in a fresh system image:
#   docker run --rm --network none -v "$PWD:/w:ro" debian:12-slim sh /w/Scripts/test_cli_program.sh /w/swift-markdown-….tar.gz
set -eu
archive=$1
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
mkdir "$work/opt" "$work/path" "$work/data"
tar -xzf "$archive" -C "$work/opt"
set -- "$work"/opt/*
[ $# -eq 1 ] || { echo "Expected one top directory"; exit 1; }
root=$1
# Homebrew puts programs with resources on the path as a script or a link; also under the long name.
printf '#!/bin/sh\nexec "%s" "$@"\n' "$root/bin/mdc" >"$work/path/mdc"
chmod +x "$work/path/mdc"
ln -s "$root/bin/mdc" "$work/path/swift-markdown"
cd "$work/data"
count=0
# check NAME STATUS EXPECTED-OUTPUT PROGRAM ARGUMENT...
check() {
  name=$1 status=$2 expected=$3
  shift 3
  actual=0
  output=$(env -i "PATH=$work/path:/usr/bin:/bin" "$@" 2>"$work/stderr") || actual=$?
  if [ "$actual" -ne "$status" ] || [ "$output" != "$expected" ]; then
    echo "FAILED $name: exit $actual, output: $output"; cat "$work/stderr"; exit 1
  fi
  count=$((count + 1))
}
# contains FILE TEXT
contains() { grep -qF -- "$2" "$1" || { echo "FAILED: $1 lacks $2"; exit 1; }; }
version=$(basename "$root" | sed 's/^swift-markdown-//; s/-[a-z]*-[a-z0-9_]*$//')
check version 0 "swift-markdown $version" mdc --version
printf '# Stra\303\237e\n\nText $x^2$.\n\n$$\n\\frac{a}{b}\n$$\n\n| A | B |\n| --- | --- |\n| 1 | 2 |\n' >formula.md
# Formulas need the resource bundles beside the program.
all=html,text,epub,typst,docx,odt,latex,pdf
check build 0 "published $all to all" mdc build formula.md -o all --target $all --strict
contains all/index.html '<mfrac'
contains all/index.html 'Straße'
[ "$(head -c 5 all/document.pdf)" = '%PDF-' ]
check link 0 'published html to linked' swift-markdown build formula.md -o linked --target html --strict
[ "$(cat all/index.html)" = "$(cat linked/index.html)" ] || { echo "FAILED: the linked program writes something else"; exit 1; }
check check 0 '' mdc check formula.md --target "$all"
printf '# D\n\n```mermaid\nflowchart LR\n  A --> B\n```\n\n```dot\ndigraph { A -> B }\n```\n' >diagram.md
if [ "$(uname)" = Darwin ]; then
  check diagram 0 'published html to diagram' mdc build diagram.md -o diagram --target html --strict
else
  # No diagram engine runs on Linux: the source stays, and a strict build refuses.
  check diagram-source 0 'published html to diagram' mdc build diagram.md -o diagram --target html
  contains diagram/index.html 'flowchart LR'
  check diagram-strict 3 '' mdc build diagram.md -o strict --target html --strict
  [ ! -e strict ]
fi
check missing-input 7 '' mdc check absent.md
check usage 2 '' mdc build formula.md
[ -s "$root/LICENSE" ] && [ -s "$root/NOTICE" ] && [ -s "$root/Licenses/Swift-GFM/Vendor/GitHubCMark/COPYING" ]
echo "CLI_PROGRAM passed checks=$count version=$version system=$(uname -sm)"
