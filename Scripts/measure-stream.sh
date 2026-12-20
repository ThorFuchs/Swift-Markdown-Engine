#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0
# Measures streamed input through MarkdownSession in a release build: one new
# process per run, so the peak resident size (VmHWM, Linux) is per run.
#
#   Scripts/measure-stream.sh [repetitions]
#
# Input: 1,024 paragraphs of 512 ASCII bytes (512 KiB). Chunks of 512, 128,
# 32 and 8 KiB, every chunk or batched previews. parsedBytes sums the bytes
# of every full parse, finish included.
set -euo pipefail
root="$(cd "$(dirname "$0")/.." && pwd)"
cd "$root"
repetitions="${1:-3}"
swift build -c release --product swift-markdown >/dev/null
bin="$(swift build -c release --show-bin-path)/swift-markdown"
input="$(mktemp -d)/stream-512k.md"
python3 -I -c '
import sys
line = ("x" * 510) + "\n\n"
sys.stdout.write(line * 1024)
' > "$input"
for updates in every batched; do
  for kib in 512 128 32 8; do
    for _ in $(seq "$repetitions"); do
      "$bin" stream "$input" --chunk $((kib * 1024)) --updates "$updates" 2>/dev/null
    done
  done
done
