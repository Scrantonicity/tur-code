#!/bin/bash
# Nothing is pushed unless the commit being pushed passes the core tests and the app builds.
# It checks a clean copy of that commit, not the working folder, so half-finished edits neither break nor hide anything.
set -euo pipefail
root="$(git rev-parse --show-toplevel)"
copy="$(mktemp -d /tmp/tur-prepush.XXXXXX)"
trap 'git -C "$root" worktree remove --force "$copy" >/dev/null 2>&1 || true' EXIT
git -C "$root" worktree add --detach "$copy" HEAD >/dev/null 2>&1
cd "$copy"
app/scripts/test.sh > "$copy.tests.log" 2>&1 || { tail -20 "$copy.tests.log"; echo "pre-push: tests failed, nothing pushed"; exit 1; }
(cd app && swift build -c release > "$copy.build.log" 2>&1) || { tail -20 "$copy.build.log"; echo "pre-push: the app does not build, nothing pushed"; exit 1; }
echo "pre-push: $(grep -o 'Test run with [0-9]* tests' "$copy.tests.log" | tail -1) passed, and the app builds"
