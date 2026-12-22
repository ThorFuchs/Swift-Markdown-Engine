#!/bin/sh
# SPDX-License-Identifier: Apache-2.0
# Build SwiftMD by default. With --portable, the output is a directory
# containing both portable archives, produced from the same symbol graph dump.
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
portable=false
default="$root/.build/SwiftMD.doccarchive"
if [ "${1:-}" = --portable ]; then
  portable=true
  default="$root/.build/portable-docc"
  shift
fi
scratch=${1:-"$root/.build/docc-build"}
output=${2:-"$default"}
base=${3:-}
mkdir -p "$scratch" "$(dirname -- "$output")"
scratch=$(CDPATH= cd -- "$scratch" && pwd)
output="$(CDPATH= cd -- "$(dirname -- "$output")" && pwd)/$(basename -- "$output")"
cd "$root"
swift package --scratch-path "$scratch" dump-symbol-graph --skip-synthesized-members
temp=$(mktemp -d "${TMPDIR:-/tmp}/swift-md-docc.XXXXXXXX")
trap 'rm -rf "$temp"' EXIT HUP INT TERM

archive() {
  module=$1
  identifier=$2
  destination=$3
  prefix=$4
  symbol=$(find "$scratch" -type f -name "$module.symbols.json" -print -quit)
  test -n "$symbol"
  mkdir "$temp/$module"
  cp "$symbol" "$temp/$module/"
  set -- convert "Sources/$module/$module.docc" --additional-symbol-graph-dir "$temp/$module" \
    --fallback-display-name "$module" --fallback-bundle-identifier "$identifier" \
    --output-path "$destination" --warnings-as-errors
  if [ "$module" = SwiftMD ]; then
    set -- "$@" --fallback-bundle-version 3.0.0
  fi
  if [ -n "$prefix" ]; then
    set -- "$@" --transform-for-static-hosting --hosting-base-path "$prefix"
  fi
  if command -v docc >/dev/null 2>&1; then docc "$@"; else xcrun docc "$@"; fi
  printf 'Documentation archive: %s\n' "$destination"
}

if [ "$portable" = true ]; then
  mkdir -p "$output"
  archive SwiftMD io.github.thorfuchs.swift-md "$output/SwiftMD.doccarchive" "${base:+$base/SwiftMD}"
  archive SwiftUIMDCore io.github.thorfuchs.swift-ui-md-core "$output/SwiftUIMDCore.doccarchive" "${base:+$base/SwiftUIMDCore}"
else
  archive SwiftMD io.github.thorfuchs.swift-md "$output" "$base"
fi
