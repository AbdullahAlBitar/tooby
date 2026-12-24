#!/usr/bin/env bash
# Tests the web image in a throwaway container.
# Usage: smoke-test.sh <image> <version>
set -euo pipefail
export MSYS_NO_PATHCONV=1
image=${1:?image is required}
version=${2:?version is required}
name="tooby-web-smoke-$$"
trap 'docker rm -f "$name" >/dev/null 2>&1 || true' EXIT

fail() { echo "FAILED: $1"; exit 1; }

docker run -d --name "$name" -p 127.0.0.1::80 "$image" >/dev/null
base="http://$(docker port "$name" 80/tcp | head -n 1)"

page=""
for _ in $(seq 1 20); do
  page=$(curl -fs -m 5 "$base/" 2>/dev/null) && break
  sleep 1
done
grep -q flutter_bootstrap.js <<<"$page" || fail "the app page does not load"
echo "ok: app page"

info=$(curl -fs -m 10 "$base/version.json") || fail "version.json is missing"
grep -q "\"version\":\"$version\"" <<<"$info" || fail "built app is not $version: $info"
echo "ok: version $version"

for f in flutter_bootstrap.js main.dart.js assets/AssetManifest.bin.json; do
  # Headers only: Windows curl cannot write to /dev/null with MSYS_NO_PATHCONV.
  headers=$(curl -fsI -m 20 "$base/$f") || fail "$f is missing"
  ! grep -qi '^content-type: text/html' <<<"$headers" || fail "$f is missing (got the app page instead)"
done
echo "ok: app files"

[ "$(curl -fs -m 10 "$base/library")" = "$page" ] || fail "page links do not load the app"
curl -fsI -m 10 "$base/main.dart.js" | grep -qi 'cache-control: no-cache' || fail "updates could be hidden by the browser cache"
echo "ok: links and caching"

found=$(docker exec "$name" find / -xdev \( -name '.env' -o -name '.env.*' -o -name '.git' \) -not -path '/proc/*')
[ -z "$found" ] || fail "private files inside: $found"
echo "ok: no private files"

echo "ALL PASSED"
