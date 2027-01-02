#!/bin/sh
set -eu
d=$(mktemp -d ./net-test.XXXXXX)
trap 'rm -rf "$d"' EXIT
MENU_TMPDIR=$d
GREEN='' RED='' NC=''
sed "s|/tmp/nfqws-network.log|$d/history|g" src/17-network.sh > "$d/functions"
for f in _http_code_ok _diag_check_one_url; do
  sed -n "/^${f}() {$/,/^}$/p" nfqws-menu.sh >> "$d/functions"
done
. "$d/functions"
curl() { printf '%s' "$reply"; return "$result_code"; }
result_code=0
for reply in 200 206 301 400 403 404 500; do
  _diag_check_one_url "$reply" https://example.invalid "$d/ok" "$d/log" 1
done
reply=000
for result_code in 6 7 28 35 60; do
  _diag_check_one_url "$result_code" https://example.invalid "$d/ok" "$d/log" 1
done
[ "$(wc -l < "$d/ok")" -eq 3 ]
for item in 'HTTP 403' 'HTTP 404' 'HTTP 500' DNS TCP TIMEOUT TLS/CA; do grep -q "$item" "$d/log"; done
result_code=0
reply='200 0.020 0.050 0.120 0.220 420'
net_probe 4 > "$d/probe"
grep -q 'DNS 20  TCP 30  TLS 70' "$d/probe"
info() { :; }
atomic_copy() { cp "$1" "$2"; }
dashboard_resources() { :; }
ping() { echo '0% packet loss'; }
ip() { return 1; }
timeout() { return 0; }
date() { echo "$run"; }
for run in 1 2 3 4 5 6; do net_run > "$d/report"; done
net_history > "$d/all"
[ "$(grep -c '^=== ' "$d/all")" = 5 ]
head -1 "$d/all" | grep -q '^=== 6 '
grep -q 'IPv6 .*OK' "$d/all"
echo 'PASS HTTP, curl errors, phase durations, IPv4/IPv6 and bounded history'
