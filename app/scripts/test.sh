#!/bin/bash
# Runs the tests. With the Command Line Tools only, swift needs to be told where Testing lives.
set -euo pipefail
cd "$(dirname "$0")/.."
CLT=/Library/Developer/CommandLineTools
F=$CLT/Library/Developer/Frameworks
L=$CLT/Library/Developer/usr/lib
P=$CLT/usr/lib/swift/host/plugins/testing
[ -d "$F/Testing.framework" ] || exec swift test "$@"
exec swift test -Xswiftc -F"$F" -Xswiftc -plugin-path -Xswiftc "$P" \
  -Xlinker -F"$F" -Xlinker -rpath -Xlinker "$F" -Xlinker -rpath -Xlinker "$L" "$@"
