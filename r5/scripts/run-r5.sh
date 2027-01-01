#!/bin/bash
set -euo pipefail
EXPECTED="${1:?usage: run-r5.sh x86_64|arm64}"
ACTUAL="$(uname -m)"
[[ "$EXPECTED" == "$ACTUAL" ]] || { echo "ARCH_MISMATCH expected=$EXPECTED actual=$ACTUAL" >&2; exit 2; }
case "$EXPECTED" in
  x86_64) ET_ASSET='easytier-macos-x86_64-v2.7.0.zip'; ET_SHA='4a52b977eba3c29fdf392748318992be766dbab1d144d7f5cb69bfea572e237b'; ET_MACH='x86_64' ;;
  arm64) ET_ASSET='easytier-macos-aarch64-v2.7.0.zip'; ET_SHA='ff0ad04fd6fcc462021a3b3161ed82270dd9e7927221ecb22009f0df697bdf52'; ET_MACH='arm64' ;;
  *) echo 'ARCH_MISMATCH expected x86_64 or arm64' >&2; exit 2 ;;
esac
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
WORK="$(mktemp -d "${RUNNER_TEMP:-/tmp}/synthetic-macos-r5.XXXXXX")"
LABEL='org.example.native-capability-test.r5'
PLIST="$HOME/Library/LaunchAgents/$LABEL.plist"
AGENT_DOMAIN="gui/$(id -u)"
ET_PIDS=()
HTTPS_PID=''
cleanup() {
  launchctl bootout "$AGENT_DOMAIN" "$PLIST" >/dev/null 2>&1 || true
  if [[ -n "$HTTPS_PID" ]]; then kill "$HTTPS_PID" >/dev/null 2>&1 || true; fi
  for pid in "${ET_PIDS[@]:-}"; do kill "$pid" >/dev/null 2>&1 || true; done
  sleep 1
  for pid in "${ET_PIDS[@]:-}"; do kill -9 "$pid" >/dev/null 2>&1 || true; done
  rm -f "$PLIST"
  rm -rf "$WORK"
}
finish() {
  local status=$?
  trap - EXIT
  OUTPUT="${RUNNER_TEMP:-/tmp}/r5-output/$EXPECTED"
  mkdir -p "$OUTPUT"
  if [[ -d "$WORK/logs" ]]; then
    mkdir -p "$OUTPUT/logs"
    cp -f "$WORK/logs"/* "$OUTPUT/logs/" 2>/dev/null || true
  fi
  if [[ $status -ne 0 ]]; then echo "R5_FAILURE exit=$status arch=$EXPECTED" > "$OUTPUT/failure.txt"; fi
  cleanup
  exit "$status"
}
trap finish EXIT
umask 077
mkdir -p "$WORK/easytier" "$WORK/Resources/native" "$WORK/Resources/easytier" "$WORK/logs"

ET_URL="https://github.com/EasyTier/EasyTier/releases/download/v2.7.0/$ET_ASSET"
curl --fail --location --retry 2 "$ET_URL" -o "$WORK/$ET_ASSET"
echo "$ET_SHA  $WORK/$ET_ASSET" | shasum -a 256 -c -
ditto -x -k "$WORK/$ET_ASSET" "$WORK/easytier"
ET_CORE="$(find "$WORK/easytier" -type f -name easytier-core -print -quit)"
ET_CLI="$(find "$WORK/easytier" -type f -name easytier-cli -print -quit)"
[[ -n "$ET_CORE" && -n "$ET_CLI" ]]
chmod 0755 "$ET_CORE" "$ET_CLI"
file "$ET_CORE" "$ET_CLI"
file "$ET_CORE" | grep -q "$ET_MACH" || { echo 'EASYTIER_ARCH_MISMATCH' >&2; exit 3; }
ET_VERSION="$("$ET_CORE" --version)"
[[ "$ET_VERSION" == *'2.7.0'* ]] || { echo "EASYTIER_VERSION_MISMATCH $ET_VERSION" >&2; exit 3; }
echo "EASYTIER_SOURCE=official_release tag=v2.7.0 asset=$ET_ASSET sha256=$ET_SHA version=$ET_VERSION arch=$EXPECTED license=LGPL-3.0"

cp "$ROOT/KeychainAgent.swift" "$WORK/Resources/native/KeychainAgent.swift"
xcrun swiftc -O -target "$ACTUAL-apple-macosx15.0" -framework Security \
  "$WORK/Resources/native/KeychainAgent.swift" -o "$WORK/Resources/native/KeychainAgent"
chmod 0755 "$WORK/Resources/native/KeychainAgent"
cp "$ET_CORE" "$ET_CLI" "$WORK/Resources/easytier/"
python3 -m venv "$WORK/build-venv"
"$WORK/build-venv/bin/python" -m pip install --disable-pip-version-check -r "$ROOT/requirements-build.txt"
"$WORK/build-venv/bin/pyinstaller" --clean --noconfirm --onedir --name SyntheticCapabilityTest \
  --distpath "$WORK/dist" "$ROOT/synthetic_app.py" | tee "$WORK/logs/pyinstaller.log"

APP="$WORK/SyntheticCapabilityTest.app"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
ditto "$WORK/dist/SyntheticCapabilityTest" "$APP/Contents/Resources/SyntheticCapabilityTest"
ditto "$WORK/Resources" "$APP/Contents/Resources/Runtime"
ditto "$ROOT/licenses" "$APP/Contents/Resources/Runtime/licenses"
cp "$ROOT/THIRD_PARTY_NOTICES.md" "$APP/Contents/Resources/Runtime/THIRD_PARTY_NOTICES.md"
printf 'NOT_FOR_DISTRIBUTION\nGeneric synthetic native capability test only.\n' > "$APP/Contents/Resources/NOT_FOR_DISTRIBUTION.txt"
cat > "$APP/Contents/MacOS/SyntheticCapabilityTest" <<'APP_RUNNER'
#!/bin/bash
set -euo pipefail
CONTENTS="$(cd "$(dirname "$0")/.." && pwd)"
export SYNTH_RESOURCE_ROOT="$CONTENTS/Resources/Runtime"
exec "$CONTENTS/Resources/SyntheticCapabilityTest/SyntheticCapabilityTest" "$@"
APP_RUNNER
chmod 0755 "$APP/Contents/MacOS/SyntheticCapabilityTest"
cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>org.example.native-capability-test.r5</string>
<key>CFBundleName</key><string>Synthetic Native Capability Test</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleVersion</key><string>1</string>
<key>CFBundleShortVersionString</key><string>1.0.0</string>
<key>LSMinimumSystemVersion</key><string>15.0</string>
</dict></plist>
PLIST
APP_BIN="$APP/Contents/MacOS/SyntheticCapabilityTest"
APP_RES="$APP/Contents/Resources/Runtime"
APP_SIZE_KB="$(du -sk "$APP" | awk '{print $1}')"
APP_SHA="$(find "$APP" -type f -print0 | sort -z | xargs -0 shasum -a 256 | shasum -a 256 | awk '{print $1}')"
echo "PACKAGE_ARCH=$EXPECTED package_size_kib=$APP_SIZE_KB content_tree_sha256=$APP_SHA"
file "$APP_BIN" "$APP_RES/native/KeychainAgent" "$APP_RES/easytier/easytier-core"
env -i HOME="$HOME" PATH='/usr/bin:/bin:/usr/sbin:/sbin' SYNTH_RESOURCE_ROOT="$APP_RES" \
  /usr/bin/time -l "$APP_BIN" selftest 2>&1 | tee "$WORK/logs/package-selftest.log"
grep -q 'SYNTHETIC_APP_PASS' "$WORK/logs/package-selftest.log"
echo 'PACKAGE_RUNTIME_CLOSED=PASS (minimal PATH; bundled Python, Swift helper and EasyTier)'
OUTPUT="${RUNNER_TEMP:-/tmp}/r5-output/$EXPECTED"
mkdir -p "$OUTPUT"
ditto -c -k --keepParent "$APP" "$OUTPUT/Synthetic-Native-Capability-$EXPECTED-NOT_FOR_DISTRIBUTION.zip"
shasum -a 256 "$OUTPUT/Synthetic-Native-Capability-$EXPECTED-NOT_FOR_DISTRIBUTION.zip" \
  > "$OUTPUT/Synthetic-Native-Capability-$EXPECTED-NOT_FOR_DISTRIBUTION.zip.sha256"
echo "PACKAGE_ARTIFACT=$OUTPUT/Synthetic-Native-Capability-$EXPECTED-NOT_FOR_DISTRIBUTION.zip"

# Two encrypted synthetic P2P nodes, no TUN, relay data, UPnP or hole-punching.
P1_RPC=45121; P2_RPC=45122; P1_TCP=45131; P2_TCP=45132
BACKEND=45141; OVERLAY_FORWARD=45142; LOCAL_FORWARD=45143
for spec in 'a 10.252.31.1 45131 45132' 'b 10.252.31.2 45132 45131'; do
  read -r node ip listen peer <<< "$spec"
  cat > "$WORK/peer-$node.toml" <<CFG
instance_name = "synthetic-$node"
hostname = "synthetic-$node"
ipv4 = "$ip/24"
dhcp = false
listeners = ["tcp://127.0.0.1:$listen"]
[[peer]]
uri = "tcp://127.0.0.1:$peer"
[network_identity]
network_name = "synthetic-r5-only"
network_secret = "runtime-generated-synthetic-secret-r5"
[secure_mode]
enabled = true
[flags]
no_tun = true
p2p_only = true
disable_relay_data = true
disable_upnp = true
disable_tcp_hole_punching = true
disable_udp_hole_punching = true
private_mode = true
CFG
  chmod 0600 "$WORK/peer-$node.toml"
done

openssl req -x509 -newkey rsa:2048 -nodes -keyout "$WORK/key.pem" -out "$WORK/cert.pem" \
  -days 1 -subj '/CN=localhost' -addext 'subjectAltName=DNS:localhost,IP:127.0.0.1' >/dev/null 2>&1
cat > "$WORK/https_server.py" <<'PY'
from http.server import BaseHTTPRequestHandler, HTTPServer
import ssl, sys
class Handler(BaseHTTPRequestHandler):
    def do_GET(self):
        body = b'R5-SYNTHETIC-HTTPS-PASS\n'; self.send_response(200)
        self.send_header('Content-Length', str(len(body))); self.end_headers(); self.wfile.write(body)
    def log_message(self, *_args): pass
s = HTTPServer(('127.0.0.1', int(sys.argv[1])), Handler)
c = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER); c.load_cert_chain(sys.argv[2], sys.argv[3])
s.socket = c.wrap_socket(s.socket, server_side=True); s.serve_forever()
PY
/usr/bin/python3 "$WORK/https_server.py" "$BACKEND" "$WORK/cert.pem" "$WORK/key.pem" >"$WORK/logs/https.log" 2>&1 & HTTPS_PID=$!
"$ET_CORE" -c "$WORK/peer-a.toml" --no-tun true --disable-upnp true \
  --rpc-portal "127.0.0.1:$P1_RPC" --port-forward "tcp://127.0.0.1:$LOCAL_FORWARD/10.252.31.2:$OVERLAY_FORWARD" \
  >"$WORK/logs/easytier-a.log" 2>&1 & P1_PID=$!; ET_PIDS+=("$P1_PID")
for i in {1..30}; do
  if nc -z 127.0.0.1 "$P1_TCP"; then break; fi
  if ! kill -0 "$P1_PID" 2>/dev/null; then tail -n 100 "$WORK/logs/easytier-a.log" >&2; exit 4; fi
  sleep 1
done
nc -z 127.0.0.1 "$P1_TCP" || { echo 'EASYTIER_FIRST_LISTENER_NOT_READY' >&2; exit 4; }
"$ET_CORE" -c "$WORK/peer-b.toml" --no-tun true --disable-upnp true \
  --rpc-portal "127.0.0.1:$P2_RPC" --port-forward "tcp://127.0.0.1:$OVERLAY_FORWARD/127.0.0.1:$BACKEND" \
  >"$WORK/logs/easytier-b.log" 2>&1 & P2_PID=$!; ET_PIDS+=("$P2_PID")
wait_peer() {
  local rpc="$1" wanted="$2" limit="${3:-60}" i
  local peer_output=''
  for ((i=0; i<limit; i++)); do
    peer_output="$("$ET_CLI" --output json --rpc-portal "127.0.0.1:$rpc" peer 2>&1 || true)"
    if grep -q "$wanted" <<<"$peer_output"; then
      printf '%s\n' "$peer_output" > "$WORK/logs/peer-$rpc.json"
      return 0
    fi
    sleep 1
  done
  echo "EASYTIER_PEER_WAIT_TIMEOUT rpc=$rpc expected=$wanted" >&2
  printf '%s\n' "$peer_output" >&2
  for log in "$WORK/logs"/easytier-*.log; do
    [[ -f "$log" ]] || continue
    echo "--- $log (last 100 lines) ---" >&2
    tail -n 100 "$log" >&2 || true
  done
  return 1
}
wait_peer "$P1_RPC" synthetic-b 60
wait_peer "$P2_RPC" synthetic-a 60
echo 'EASYTIER_P2P_ONLY_ENCRYPTED_PEERS=PASS no_tun=true disable_relay_data=true disable_upnp=true hole_punching=disabled'
wait_https() {
  local phase="$1" body='' i
  for ((i=0; i<20; i++)); do
    if body="$(curl --fail --silent --show-error --connect-timeout 2 --max-time 5 --cacert "$WORK/cert.pem" \
      --resolve "localhost:$LOCAL_FORWARD:127.0.0.1" "https://localhost:$LOCAL_FORWARD/health" 2>/dev/null)" \
      && grep -q 'R5-SYNTHETIC-HTTPS-PASS' <<<"$body"; then
      echo "EASYTIER_LOOPBACK_PORT_FORWARD_HTTPS=PASS phase=$phase strict_test_CA=true attempts=$((i+1))"
      return 0
    fi
    sleep 1
  done
  echo "EASYTIER_LOOPBACK_PORT_FORWARD_HTTPS=FAIL phase=$phase" >&2
  for log in "$WORK/logs"/easytier-*.log "$WORK/logs/https.log"; do
    [[ -f "$log" ]] || continue
    echo "--- $log (last 80 lines) ---" >&2
    tail -n 80 "$log" >&2 || true
  done
  return 1
}
wait_https initial

kill -9 "$P2_PID"; wait "$P2_PID" 2>/dev/null || true
if curl --fail --silent --connect-timeout 2 --max-time 3 --cacert "$WORK/cert.pem" --resolve "localhost:$LOCAL_FORWARD:127.0.0.1" \
  "https://localhost:$LOCAL_FORWARD/health" >/dev/null 2>&1; then
  echo 'EASYTIER_CRASH_INJECTION=FAIL forwarded HTTPS still answered after peer crash' >&2; exit 4
fi
"$ET_CORE" -c "$WORK/peer-b.toml" --no-tun true --disable-upnp true \
  --rpc-portal "127.0.0.1:$P2_RPC" --port-forward "tcp://127.0.0.1:$OVERLAY_FORWARD/127.0.0.1:$BACKEND" \
  >"$WORK/logs/easytier-b-restarted.log" 2>&1 & P2_PID=$!; ET_PIDS+=("$P2_PID")
wait_peer "$P1_RPC" synthetic-b 60
wait_https recovery
echo 'EASYTIER_CRASH_RECOVERY=PASS peer process recreated and strict HTTPS restored'

# Occupy a loopback TCP port, then verify EasyTier does not take ownership of it.
BUSY_PORT=45144; BUSY_RPC=45124; BUSY_TCP=45134
cp "$WORK/peer-a.toml" "$WORK/peer-c.toml"
/usr/bin/python3 - "$WORK/peer-c.toml" "$P1_TCP" "$BUSY_TCP" <<'PY'
from pathlib import Path
import sys
p = Path(sys.argv[1]); s = p.read_text().replace('synthetic-a', 'synthetic-c')
s = s.replace('10.252.31.1/24', '10.252.31.3/24').replace(sys.argv[2], sys.argv[3])
p.write_text(s)
PY
/usr/bin/python3 - "$BUSY_PORT" <<'PY' >"$WORK/logs/port-holder.log" 2>&1 & BUSY_PID=$!
import socket,sys,time
s=socket.socket(); s.setsockopt(socket.SOL_SOCKET,socket.SO_REUSEADDR,0)
s.bind(('127.0.0.1',int(sys.argv[1]))); s.listen(1); print('PORT_HELD',flush=True); time.sleep(45)
PY
sleep 1
"$ET_CORE" -c "$WORK/peer-c.toml" --no-tun true --disable-upnp true \
  --rpc-portal "127.0.0.1:$BUSY_RPC" --port-forward "tcp://127.0.0.1:$BUSY_PORT/10.252.31.2:$OVERLAY_FORWARD" \
  >"$WORK/logs/easytier-port-conflict.log" 2>&1 & BUSY_ET_PID=$!; ET_PIDS+=("$BUSY_ET_PID")
sleep 3
BUSY_OWNERS="$(lsof -nP -iTCP:$BUSY_PORT -sTCP:LISTEN -t | sort -u)"
[[ "$BUSY_OWNERS" == "$BUSY_PID" ]]
kill "$BUSY_ET_PID" "$BUSY_PID" >/dev/null 2>&1 || true
wait "$BUSY_ET_PID" 2>/dev/null || true
wait "$BUSY_PID" 2>/dev/null || true
echo 'EASYTIER_PORT_OCCUPATION=PASS synthetic listener retained sole ownership; conflicting forward did not replace it'

mkdir -p "$HOME/Library/LaunchAgents"
STATE="$WORK/agent-state.json"
cat > "$PLIST" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>Label</key><string>$LABEL</string>
<key>ProgramArguments</key><array><string>$APP_BIN</string><string>worker</string><string>--state</string><string>$STATE</string><string>--max-starts</string><string>3</string></array>
<key>EnvironmentVariables</key><dict><key>SYNTH_RESOURCE_ROOT</key><string>$APP_RES</string></dict>
<key>RunAtLoad</key><true/><key>KeepAlive</key><dict><key>SuccessfulExit</key><false/></dict>
<key>ThrottleInterval</key><integer>2</integer><key>ProcessType</key><string>Background</string>
<key>Nice</key><integer>10</integer><key>LowPriorityIO</key><true/>
<key>HardResourceLimits</key><dict><key>NumberOfFiles</key><integer>128</integer><key>ResidentSetSize</key><integer>536870912</integer></dict>
</dict></plist>
PLIST
plutil -lint "$PLIST"
launchctl bootstrap "$AGENT_DOMAIN" "$PLIST"
for i in {1..20}; do [[ -s "$STATE" ]] && break; sleep 1; done
[[ -s "$STATE" ]]
if launchctl bootstrap "$AGENT_DOMAIN" "$PLIST" >/dev/null 2>&1; then echo 'LAUNCHAGENT_DUPLICATE_GUARD=FAIL' >&2; exit 5; fi
echo 'LAUNCHAGENT_INSTALL_BOOTSTRAP_STATUS_DUPLICATE_GUARD=PASS'
for expected in 2 3; do
  WORKER_PID="$(/usr/bin/python3 -c 'import json,sys;print(json.load(open(sys.argv[1]))["pid"])' "$STATE")"
  if ! kill -9 "$WORKER_PID" 2>/dev/null; then
    echo "LAUNCHAGENT_WORKER_ALREADY_EXITED pid=$WORKER_PID; verifying restart counter"
  fi
  for i in {1..20}; do
    starts="$(cat "${STATE%.json}.starts" 2>/dev/null || echo 0)"
    if [[ "$starts" -ge "$expected" ]] && [[ -s "$STATE" ]]; then break; fi
    sleep 1
  done
done
[[ "$(cat "${STATE%.json}.starts")" -ge 3 ]]
WORKER_PID=''; RSS_KIB=''
for i in {1..20}; do
  WORKER_PID="$(/usr/bin/python3 -c 'import json,sys;print(json.load(open(sys.argv[1]))["pid"])' "$STATE" 2>/dev/null || true)"
  if [[ -n "$WORKER_PID" ]] && kill -0 "$WORKER_PID" 2>/dev/null; then
    RSS_KIB="$(ps -o rss= -p "$WORKER_PID" 2>/dev/null | tr -d ' ')"
    [[ -n "$RSS_KIB" ]] && break
  fi
  sleep 1
done
[[ -n "$RSS_KIB" ]] || { echo 'LAUNCHAGENT_WORKER_RSS_SAMPLE_TIMEOUT' >&2; cat "$STATE" >&2 || true; exit 5; }
echo "LAUNCHAGENT_CRASH_RECOVERY=PASS start_count=$(cat "${STATE%.json}.starts") worker_rss_kib=$RSS_KIB"
if ! kill -9 "$WORKER_PID" 2>/dev/null; then
  echo "LAUNCHAGENT_WORKER_ALREADY_EXITED pid=$WORKER_PID; verifying budget exhaustion"
fi
for i in {1..20}; do [[ "$(cat "${STATE%.json}.starts" 2>/dev/null || echo 0)" -ge 4 ]] && break; sleep 1; done
[[ "$(cat "${STATE%.json}.starts")" -eq 4 ]]
launchctl bootout "$AGENT_DOMAIN" "$PLIST"
sleep 1
if pgrep -f "$STATE" >/dev/null; then echo 'LAUNCHAGENT_STOP_UNLOAD=FAIL' >&2; exit 6; fi
launchctl bootstrap "$AGENT_DOMAIN" "$PLIST"
sleep 3
[[ "$(cat "${STATE%.json}.starts")" -eq 5 ]]
launchctl bootout "$AGENT_DOMAIN" "$PLIST"
rm -f "$PLIST"
[[ ! -e "$PLIST" ]]
echo 'LAUNCHAGENT_BOUNDED_RESTART_STOP_UNLOAD_UNINSTALL=PASS (fourth start exits successfully; no persistent retry loop)'

INSTALL_ROOT="$WORK/install"
mkdir -p "$INSTALL_ROOT"
ditto "$APP" "$INSTALL_ROOT/SyntheticCapabilityTest.app"
echo 'known-good-r1' > "$INSTALL_ROOT/SyntheticCapabilityTest.app/Contents/Resources/version.marker"
REPEAT_STAGE="$INSTALL_ROOT/repeat.stage"
ditto "$APP" "$REPEAT_STAGE"
plutil -lint -s "$REPEAT_STAGE/Contents/Info.plist"
rm -rf "$INSTALL_ROOT/SyntheticCapabilityTest.app"
mv "$REPEAT_STAGE" "$INSTALL_ROOT/SyntheticCapabilityTest.app"
echo 'known-good-r1' > "$INSTALL_ROOT/SyntheticCapabilityTest.app/Contents/Resources/version.marker"
FAILED_STAGE="$INSTALL_ROOT/failed-update.stage"
ditto "$APP" "$FAILED_STAGE"
printf '<plist><dict><key>Broken</dict></plist>\n' > "$FAILED_STAGE/Contents/Info.plist"
if plutil -lint -s "$FAILED_STAGE/Contents/Info.plist" >/dev/null 2>&1; then
  echo 'PACKAGE_UPDATE_FAILURE_INJECTION=FAIL invalid plist passed validation' >&2; exit 7
fi
rm -rf "$FAILED_STAGE"
[[ ! -e "$FAILED_STAGE" ]]
[[ "$(cat "$INSTALL_ROOT/SyntheticCapabilityTest.app/Contents/Resources/version.marker")" == 'known-good-r1' ]]
UPDATE_STAGE="$INSTALL_ROOT/update.stage"
ditto "$APP" "$UPDATE_STAGE"
echo 'candidate-r2' > "$UPDATE_STAGE/Contents/Resources/version.marker"
plutil -lint -s "$UPDATE_STAGE/Contents/Info.plist"
mv "$INSTALL_ROOT/SyntheticCapabilityTest.app" "$INSTALL_ROOT/SyntheticCapabilityTest.app.previous"
mv "$UPDATE_STAGE" "$INSTALL_ROOT/SyntheticCapabilityTest.app"
rm -rf "$INSTALL_ROOT/SyntheticCapabilityTest.app.previous"
[[ "$(cat "$INSTALL_ROOT/SyntheticCapabilityTest.app/Contents/Resources/version.marker")" == 'candidate-r2' ]]
echo 'PACKAGE_REPEAT_INSTALL_UPDATE_FAILURE_ROLLBACK=PASS (invalid candidate rejected; previous package preserved; validated update committed)'
echo "SYNTHETIC_R5_PASS arch=$EXPECTED macos=$(sw_vers -productVersion) app_kib=$APP_SIZE_KB app_tree_sha256=$APP_SHA easytier=$ET_VERSION"
