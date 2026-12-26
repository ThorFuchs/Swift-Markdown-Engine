#!/usr/bin/env bash
# Builds and checks the documentation site for one source checkout.
#
#   bash Scripts/Docs/site.sh --out DIR [--source DIR] [--inputs DIR] [--graphs DIR]
#        [--mode preview|release] [--tag TAG --release-url URL --release-date ISO8601]
#        [--expect-modules A,B,...] [--external]
#
# The scripts and pages come from this checkout (the tooling); the package that is
# documented comes from --source, by default this checkout. DIR must not exist or be
# empty: the script deletes nothing.
#
#   1. Scripts/Docs/inputs.py runs every example of the site with the source's own code.
#      --inputs takes a finished result instead, such as the docs-site-inputs artifact of a
#      workflow run, which has the diagrams and SwiftUI views that only a Mac can draw.
#   2. Scripts/Docs/pictures.py photographs the files, unless the inputs have pictures.
#   3. Scripts/Docs/docc.py builds one DocC archive per product, from --graphs if given.
#   4. Scripts/Docs/site.py assembles the site, Scripts/Docs/check-site.py checks it.
#
# SITE_ARCHIVES names DocC archives of an earlier build of the same source.
#
# Preview locally:  bash Scripts/Docs/site.sh --out /tmp/site
#                   python3 Scripts/Docs/serve.py /tmp/site
#
# Adapted from Scripts/Docs/site.sh of Swift Diagram Engine and Swift Math Engine (Apache-2.0).
set -euo pipefail

tooling="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
source_dir="$tooling"
out="" inputs="" mode="preview"
page_options=()
check_options=()
docc_options=()
while [[ $# -gt 0 ]]; do
    case "$1" in
        --out) out="$2"; shift 2 ;;
        --source) source_dir="$2"; shift 2 ;;
        --inputs) inputs="$2"; shift 2 ;;
        --graphs) docc_options+=(--graphs "$(cd "$2" && pwd)"); shift 2 ;;
        --mode) mode="$2"; shift 2 ;;
        --release-url | --release-date) page_options+=("$1" "$2"); shift 2 ;;
        --tag) page_options+=("$1" "$2"); check_options+=(--expect-version "${2#v}"); shift 2 ;;
        --expect-modules) check_options+=("$1" "$2"); shift 2 ;;
        --external) check_options+=("$1"); shift ;;
        *) echo "unknown option $1" >&2; exit 2 ;;
    esac
done
[[ -n "$out" ]] || { echo "usage: site.sh --out DIR [options]" >&2; exit 2; }
source_dir="$(cd "$source_dir" && pwd)"
mkdir -p "$out"
out="$(cd "$out" && pwd)"
[[ -z "$(ls -A "$out")" ]] || { echo "error: $out is not empty" >&2; exit 1; }
work="$(mktemp -d)"

setting() { python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))[sys.argv[2]])' "$tooling/Docs/Site/site.json" "$1"; }
prefix="$(setting pathPrefix)"
repository="$(setting repository)"
sha="$(git -C "$source_dir" rev-parse HEAD)"
tooling_sha="$(git -C "$tooling" rev-parse HEAD)"
echo "== Documenting $source_dir at $sha ($mode) with the tooling at $tooling_sha"

if [[ -z "$inputs" ]]; then
    inputs="$work/inputs"
    python3 "$tooling/Scripts/Docs/inputs.py" --source "$source_dir" --out "$inputs" --scratch-path "$work/clients"
fi
if [[ ! -d "$inputs/pictures" ]]; then
    echo "== Pictures"
    python3 "$tooling/Scripts/Docs/pictures.py" "$inputs/raw" "$inputs/pictures"
fi

archives="${SITE_ARCHIVES:-$work/archives}"
if [[ ! -f "$archives/modules.txt" ]]; then
    echo "== DocC archives"
    python3 "$tooling/Scripts/Docs/docc.py" "$archives" --source "$source_dir" --hosting-base "$prefix" \
        --source-url "https://github.com/$repository/blob/$sha" ${docc_options[@]+"${docc_options[@]}"}
fi

echo "== Site"
python3 "$tooling/Scripts/Docs/site.py" --tooling "$tooling" --tooling-sha "$tooling_sha" \
    --source "$source_dir" --sha "$sha" --archives "$archives" --inputs "$inputs" --out "$out" --mode "$mode" \
    ${page_options[@]+"${page_options[@]}"}

echo "== Checks"
[[ -n "${GITHUB_STEP_SUMMARY:-}" ]] && check_options+=(--report "$GITHUB_STEP_SUMMARY")
python3 "$tooling/Scripts/Docs/check-site.py" "$out" --source "$source_dir" --expect-sha "$sha" \
    ${check_options[@]+"${check_options[@]}"}
