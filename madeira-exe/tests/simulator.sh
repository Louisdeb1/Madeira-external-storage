#!/bin/bash
# Runs the add-on in a stand-in for Madeira on an iPad simulator: cold start with a file, a second file while it runs,
# a program already in drive_c, a file that is no program, then a restart that must show the library entries.
set -euo pipefail
here="$(cd "$(dirname "$0")/.." && pwd)"; work="${1:?work folder}"; app="$work/Madeira.app"; id=com.willfaust.madeora
mkdir -p "$app/Frameworks" "$work/shots"
"$here/build_framework.sh" iphonesimulator "$app/Frameworks"
cat > "$app/Info.plist" <<P
<?xml version="1.0" encoding="UTF-8"?><plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>Madeira</string><key>CFBundleIdentifier</key><string>$id</string>
<key>CFBundleName</key><string>Madeira</string><key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>0.3.19</string><key>CFBundleVersion</key><string>319</string>
<key>MinimumOSVersion</key><string>18.0</string><key>UIDeviceFamily</key><array><integer>2</integer></array>
<key>UILaunchScreen</key><dict/><key>LSSupportsOpeningDocumentsInPlace</key><true/><key>UIFileSharingEnabled</key><true/>
<key>CFBundleDocumentTypes</key><array/>
<key>NSAppTransportSecurity</key><dict><key>NSAllowsLocalNetworking</key><true/></dict>
<key>CFBundleURLTypes</key><array><dict><key>CFBundleURLSchemes</key><array><string>madeira</string></array></dict></array>
</dict></plist>
P
# As a sideloaded app has: without them there is no Keychain.
cat > "$work/ent.plist" <<END
<?xml version="1.0" encoding="UTF-8"?><plist version="1.0"><dict><key>application-identifier</key><string>TEST.$id</string>
<key>keychain-access-groups</key><array><string>TEST.$id</string></array></dict></plist>
END
xcrun --sdk iphonesimulator swiftc -parse-as-library -swift-version 5 -target arm64-apple-ios18.0-simulator \
  -Xlinker -sectcreate -Xlinker __TEXT -Xlinker __entitlements -Xlinker "$work/ent.plist" -Xlinker -headerpad_max_install_names -Xlinker -rpath -Xlinker @executable_path/Frameworks "$here/tests/Host.swift" "$here/tests/HostScript.swift" -o "$app/Madeira"
python3 "$here/patch_app.py" "$app"          # the same patch as the real app
codesign --force --sign - "$app"; codesign --verify --deep --strict "$app"

device="$(xcrun simctl list devices available -j | python3 -c 'import json,sys; d=json.load(sys.stdin)["devices"]; print([x["udid"] for r in sorted(d) if "iOS" in r for x in d[r] if "iPad Pro" in x["name"]][-1])')"
xcrun simctl boot "$device"; xcrun simctl bootstatus "$device" -b >/dev/null
xcrun simctl install "$device" "$app"
docs="$(xcrun simctl get_app_container "$device" $id data)/Documents"; result="$docs/result.txt"
mkdir -p "$docs/wine/drive_c/Outil"; cp "$here/tests/con_i686.exe" "$docs/wine/drive_c/Outil/outil.exe"
cp "$here/tests/gui_x86_64.exe" "$work/Topil.exe"; echo "not a program" > "$work/faux.exe"
failures=0
fail() { failures=$((failures + 1)); echo "FAILED: $1"; xcrun simctl io "$device" screenshot "$work/shots/echec-$failures.png" || true; }   # goes on: one run shows all
wait_for() { for _ in $(seq 40); do grep -qF -- "$1" "$result" 2>/dev/null && return 0; sleep 0.5; done; fail "missing: $1"; }
open_file() {   # as a tap in Files; if simctl does not deliver it, the stand-in app hands it to its scene delegate
  xcrun simctl openurl "$device" "file://$1" || true
  for _ in $(seq 60); do grep -qF "url file $(basename "$1")" "$result" 2>/dev/null && { echo "delivered by iOS: $(basename "$1")"; return 0; }; sleep 0.5; done
  echo "NOT delivered by iOS, handed over by the test app: $(basename "$1")"
  xcrun simctl launch "$device" $id; sleep 2; printf %s "$1" > "$docs/open.txt"
}
link='url madeira madeira://play?exe=C:%5Cmadeira-exe%5Crun.bat'
runner="$docs/wine/drive_c/madeira-exe/run.bat"

echo "== first start of a fresh simulator, so that the next ones are quick; then really closed"
xcrun simctl launch "$device" $id; sleep 8; xcrun simctl terminate "$device" $id; rm -f "$result"

echo "== cold start with a file"
open_file "$work/Topil.exe"
wait_for "alert Topil.exe | Programme 64 bits"; sleep 1; xcrun simctl io "$device" screenshot "$work/shots/lancer.png"
wait_for "$link"; cmp "$work/Topil.exe" "$docs/wine/drive_c/Programmes/Topil/Topil.exe" || fail copy
grep -F 'start "" "C:\Programmes\Topil\Topil.exe"' "$runner" || fail check
wait_for "library Dernier .exe ouvert|madeira-exe/run.bat|0|"

echo "== a program already in drive_c, while running"
open_file "$docs/wine/drive_c/Outil/outil.exe"
wait_for "alert outil.exe | Programme 32 bits, console / C:\\Outil\\outil.exe"
for _ in $(seq 20); do grep -qF '"C:\Outil\outil.exe"' "$runner" && break; sleep 0.5; done
grep -F '"C:\Outil\outil.exe"' "$runner" || fail "runner not rewritten"; test ! -e "$docs/wine/drive_c/Programmes/outil" || fail check

echo "== a second file while the first question is still up: only the new question stays"
cp "$work/Topil.exe" "$work/Deux.exe"; rm -f "$runner"
xcrun simctl openurl "$device" "file://$work/Topil.exe" & xcrun simctl openurl "$device" "file://$work/Deux.exe"; wait
wait_for "alert Deux.exe | Programme 64 bits"
for _ in $(seq 20); do [ -e "$runner" ] && break; sleep 0.5; done; test -e "$runner" || fail "nothing started"

echo "== not a program"
open_file "$work/faux.exe"
wait_for "alert faux.exe | Ce fichier n'est pas un programme Windows."; test ! -e "$docs/wine/drive_c/Programmes/faux" || fail "left behind"

. "$here/tests/simulator_lights.sh"

echo "== restart: each program has its own entry, and nothing is added twice"
for _ in 1 2; do xcrun simctl terminate "$device" $id; xcrun simctl launch "$device" $id; sleep 3; done
tail -1 "$result" | grep -E '^library Dernier \.exe ouvert\|madeira-exe/run\.bat\|0\|[0-9]+x896 ; Topil\|Programmes/Topil/Topil\.exe\|64\|[0-9]+x896 ; outil\|Outil/outil\.exe\|32\|[0-9]+x896( ; Deux\|Programmes/Deux/Deux\.exe\|64\|[0-9]+x896)?$' || fail check

echo "== a library Madeira cannot read is left alone"
xcrun simctl terminate "$device" $id; echo '{"version":2,"entries":[]}' > "$docs/madeira-library.json"
xcrun simctl launch "$device" $id; sleep 3; test "$(cat "$docs/madeira-library.json")" = '{"version":2,"entries":[]}' || fail check
echo "--- result"; cat "$result"; echo "--- journal"; cat "$docs/madeira-exe-journal.txt"
[ "$failures" -eq 0 ] && echo "simulator ok"
