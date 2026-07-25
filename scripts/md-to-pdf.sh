#!/usr/bin/env bash
set -euo pipefail

usage() {
  echo "usage: $(basename "$0") <input.md> [output.pdf]" >&2
  echo "       $(basename "$0") <input1.md> <input2.md> ..." >&2
  exit 1
}

if ! command -v pandoc >/dev/null 2>&1; then
  echo "error: pandoc is required (https://pandoc.org/installing.html)" >&2
  echo "       also needs a PDF engine, e.g. a LaTeX distribution (MacTeX/BasicTeX) or wkhtmltopdf" >&2
  exit 1
fi

[ "$#" -ge 1 ] || usage

if [ "$#" -eq 2 ] && [[ "$2" == *.pdf ]]; then
  pandoc "$1" --from=gfm --toc -V geometry:margin=1in -o "$2"
  echo "wrote $2"
  exit 0
fi

for input in "$@"; do
  [[ "$input" == *.md ]] || usage
  output="${input%.md}.pdf"
  pandoc "$input" --from=gfm --toc -V geometry:margin=1in -o "$output"
  echo "wrote $output"
done
