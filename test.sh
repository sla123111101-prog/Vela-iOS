set -euo pipefail
device=$(xcrun simctl list devices available -j | python3 -c 'import json,sys; print(next(d["udid"] for k,v in sorted(json.load(sys.stdin)["devices"].items(), reverse=True) if "iOS-26" in k for d in v if "iPhone" in d["name"]))')
xcrun simctl boot "$device"
mkdir -p "$RUNNER_TEMP/site"
echo '<meta name="viewport" content="width=device-width"><title>Vela</title><body>Vela</body>' > "$RUNNER_TEMP/site/index.html"
python3 -m http.server 8765 --bind 127.0.0.1 --directory "$RUNNER_TEMP/site" &
xcodebuild -quiet -project Vela.xcodeproj -target Vela -configuration Debug -sdk iphonesimulator ARCHS=x86_64 CONFIGURATION_BUILD_DIR="$RUNNER_TEMP/sim" build
xcrun simctl bootstatus "$device" -b
xcrun simctl install "$device" "$RUNNER_TEMP/sim/Vela.app"
app=com.example.VelaBrowser
dir="$(xcrun simctl get_app_container "$device" "$app" data)/Documents"
mkdir -p "$dir"
python3 - "$dir/check.zip" <<'PY'
import sys,json,zipfile
with zipfile.ZipFile(sys.argv[1],'w') as z:
 z.writestr('manifest.json',json.dumps(dict(name='Test',version='1.0',manifest_version=3,permissions=['tabs'],host_permissions=['http://127.0.0.1/*'],background=dict(scripts=['bg.js']),content_scripts=[dict(matches=['http://127.0.0.1/*'],css=['test.css'],js=['test.js'])])))
 z.writestr('test.css','body {color:rgb(1,2,3)!important}')
 z.writestr('test.js','document.title="Script "+getComputedStyle(document.body).color; browser.runtime.sendMessage("test").then(x=>document.title=x+" "+getComputedStyle(document.body).color).catch(e=>document.title=String(e))')
 z.writestr('bg.js','browser.runtime.onMessage.addListener(async () => (await browser.tabs.query({active:true})).length ? "VelaOK" : "NoTab")')
PY
for test in initial restart; do
  xcrun simctl launch "$device" "$app" -VelaTest
  for n in {1..60}; do
    if test -f "$dir/result.txt"; then break; fi
    if (( n % 5 == 0 )); then echo "STAGE $(cat "$dir/stage.txt" || true)"; fi
    sleep 2
  done
  if ! test -f "$dir/result.txt"; then
    find ~/Library/Logs/DiagnosticReports -name 'Vela*.ips' -exec head -c 2200 {} \;
  fi
  echo "RESULT $test $(cat "$dir/result.txt")"
  grep -q 'VelaOK rgb(1, 2, 3)' "$dir/result.txt"
  mv "$dir/result.txt" "$RUNNER_TEMP/$test.txt"
  xcrun simctl terminate "$device" "$app"
done
