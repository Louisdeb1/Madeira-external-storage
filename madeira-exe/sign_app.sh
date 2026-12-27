#!/bin/bash
# usage: sign_app.sh <Madeira.app>    signs it ad hoc, inside out, every part with the entitlements it already has
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"; app="$1"; tmp="$(mktemp -d)"
sign() {   # <bundle> <its executable>
  local ent="$tmp/$(basename "$1").plist"
  if python3 "$here/entitlements.py" "$2" > "$ent"; then
    codesign --force --sign - --entitlements "$ent" "$1"
    python3 "$here/entitlements.py" "$2" | python3 -c 'import plistlib,sys; assert plistlib.loads(sys.stdin.buffer.read()) == plistlib.load(open(sys.argv[1],"rb")), "entitlements changed"' "$ent"
  else
    test $? -eq 3; codesign --force --sign - "$1"
  fi
}
for b in "$app"/Frameworks/*.framework "$app"/PlugIns/*.appex; do n="$(basename "$b")"; sign "$b" "$b/${n%.*}"; done
sign "$app" "$app/Madeira"
codesign --verify --deep --strict --verbose=2 "$app"
