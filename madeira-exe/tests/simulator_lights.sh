#!/bin/bash
# Part of simulator.sh (sourced): the lights panel against a stand-in for Tuya's cloud.
echo "== lights and plugs"
python3 "$here/tests/tuya_server.py" 8787 "$work/tuya.txt" & server=$!
trap 'kill $server 2>/dev/null || true' EXIT
for _ in $(seq 60); do curl -fsS -m 2 http://127.0.0.1:8787/ready >/dev/null 2>&1 && break; sleep 0.5; done
curl -fsS -m 2 http://127.0.0.1:8787/ready >/dev/null || fail "the stand-in server did not start"
printf %s http://127.0.0.1:8787 > "$docs/tuya-test.txt"
xcrun simctl terminate "$device" $id; xcrun simctl launch "$device" $id; sleep 3
ui() {   # steps of HostScript.swift
  printf '%s\n' "$@" > "$docs/ui.txt"
  for _ in $(seq 60); do [ -s "$docs/ui.txt" ] || break; sleep 0.5; done
}
ui bulb pause pause texts "cell|Connecter mes appareils…" pause pause
wait_for "bulb in a 44 pt window, key=false"
xcrun simctl io "$device" screenshot "$work/shots/connexion.png"
ui "type|mx.key| testkey " "type|mx.secret|testsecret" "bar|right" pause pause pause pause texts
wait_for "Lampe chambre=Éteint, Multiprise · prise 1=Allumé, Multiprise · prise 2=Éteint, Multiprise · USB 1=Éteint, Ruban LED=Hors ligne"
ui "switch|Lampe chambre|on" "switch|Multiprise · prise 2|on" pause pause texts
wait_for "Lampe chambre=Allumé · 50 %, Multiprise · prise 1=Allumé, Multiprise · prise 2=Allumé"
xcrun simctl io "$device" screenshot "$work/shots/lumieres.png"
ui "cell|Lampe chambre" pause pause pause pause "slide|mx.level|0.75" pause pause "slide|mx.warmth|1" pause pause colour pause pause
xcrun simctl io "$device" screenshot "$work/shots/lampe.png"
ui back pause pause "cell|Tout éteindre" pause pause pause texts "bar|left" pause pause pause texts
tail -1 "$result" | grep -qx "texts none" || fail "panel still open"

cat > "$work/expected.txt" <<'END'
command lamp1 [{"code": "switch_led", "value": true}]
command plug1 [{"code": "switch_2", "value": true}]
command lamp1 [{"code": "bright_value_v2", "value": 760}]
command lamp1 [{"code": "work_mode", "value": "white"}, {"code": "temp_value_v2", "value": 1000}]
command lamp1 [{"code": "work_mode", "value": "colour"}, {"code": "colour_data_v2", "value": "{\"h\":240,\"s\":1000,\"v\":750}"}]
END
grep ^command "$work/tuya.txt" | head -5 | diff "$work/expected.txt" - || fail "commands"
# All off: one request for each device that is on line, with all its switches.
[ "$(grep ^command "$work/tuya.txt" | tail -n +6 | grep -c '"value": false')" -eq 2 ] || fail "all off"
if grep BAD "$work/tuya.txt"; then fail "signature"; fi
cat "$work/tuya.txt"

echo "== the keys are kept, in the Keychain only"
xcrun simctl terminate "$device" $id; xcrun simctl launch "$device" $id; sleep 3
ui "open|madeira://lumieres" pause pause pause pause texts
tail -1 "$result" | grep -q "Lampe chambre=" || fail "keys not kept"
if grep -rl testsecret "$docs/.." 2>/dev/null; then fail "the secret is in a file"; fi
