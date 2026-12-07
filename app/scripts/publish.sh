#!/bin/bash
# Copies the code, and only the code, into a separate repository that may be public: app/, ios/, the workflows and
# the fonts. Nothing else of this repository and none of its history goes with it. It stops when a file about to be
# published holds something that looks like a key, an address or a machine path, or a word from the private list.
# It never pushes: the last line says how.
set -euo pipefail
cd "$(dirname "$0")/../.."
OUT=${1:-.public}
PATHS=(app ios .github docs/mockups/fonts .gitignore)

[ -z "$(git status --porcelain -- "${PATHS[@]}")" ] || { echo "The code has changes that are not committed. Commit first." >&2; exit 1; }

text=$(git ls-files -- "${PATHS[@]}" | grep -v -E '\.(ttf|png|icns)$')
looks='BEGIN [A-Z ]*PRIVATE KEY|AKIA[0-9A-Z]{16}|gh[pousr]_[A-Za-z0-9]{20,}|github_pat_|sk-[A-Za-z0-9_-]{20,}|xox[baprs]-|AIza[0-9A-Za-z_-]{30,}|eyJ[A-Za-z0-9_-]{20,}\.|/Users/[A-Za-z]|[A-Za-z0-9._%+-]+@[A-Za-z0-9-]+\.[a-z]{2,}'
# This file is left out of the pattern check, since it spells the patterns; the private list still covers it.
found=$(echo "$text" | grep -v -x 'app/scripts/publish.sh' | xargs grep -n -I -E "$looks" | grep -v -F '/Users/someone/' || true)
[ -z "$found" ] || { echo "$found" >&2; echo "Stopped: these lines look like a key, an address or a machine path." >&2; exit 1; }

# The private list is one word or phrase per line (a name, an account, a machine's name). It stays in this repository.
WORDS=docs/private-words.txt
if [ -s "$WORDS" ]; then
  found=$(echo "$text" | xargs grep -n -I -i -F -f "$WORDS" || true)
  [ -z "$found" ] || { echo "$found" >&2; echo "Stopped: these lines hold a word from $WORDS." >&2; exit 1; }
else
  echo "No $WORDS: only the patterns were checked." >&2
fi

mkdir -p "$OUT"
[ -d "$OUT/.git" ] || git -C "$OUT" init -q -b main
find "$OUT" -mindepth 1 -maxdepth 1 ! -name .git -exec rm -rf {} +
git archive HEAD -- "${PATHS[@]}" | tar -x -C "$OUT"
cat > "$OUT/README.md" <<'README'
# tur (טור)

A Mac app with an iPhone side for people whose attention jumps: one thing at a time, and whatever pops up mid-work gets a queue number and waits. The interface is Hebrew.

This repository holds the code only and is here so the builds can run. It is not ready for use and takes no contributions yet. No licence is granted: all rights reserved. The fonts under `docs/mockups/fonts` carry their own licences, beside them.
README
git -C "$OUT" add -A
if git -C "$OUT" diff --cached --quiet; then
  echo "Nothing new to publish."
else
  # The commit carries the public account's name, never this machine's.
  owner=${TUR_PUBLIC_AUTHOR:-tur}
  host=users.noreply.github.com
  git -C "$OUT" -c user.name="$owner" -c user.email="$owner@$host" commit -q -m "tur: the code as of $(date +%F)"
  echo "Committed in $OUT: $(git -C "$OUT" ls-files | wc -l | tr -d ' ') files."
fi
echo "To publish: git -C $OUT push origin main"
