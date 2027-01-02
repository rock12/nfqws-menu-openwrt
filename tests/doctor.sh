#!/bin/sh
set -eu
d=$(mktemp -d ./doctor-test.XXXXXX)
trap 'rm -rf "$d"' EXIT
mkdir -p "$d/proc/net/netfilter" "$d/etc/init.d" "$d/etc/config"
sed "s|/tmp/nfqws-doctor|$d/nfqws-doctor|g;s|/proc/|$d/proc/|g;s|/etc/|$d/etc/|g;s|\\[ ! -x |[ ! -f |g" src/25-doctor.sh > "$d/lib"
sed -n '/^atomic_copy() {$/,/^}$/p' nfqws-menu.sh >> "$d/lib"
. "$d/lib"
SCRIPT_VERSION=test
OWRT_MODEL=test OWRT_RELEASE=OpenWrt
echo 'nameserver 127.0.0.1' > "$d/etc/resolv.conf"
ARCH=aarch64 ARCH_RAW=aarch64_cortex-a53 ARCH_SOURCE=apk
info() { :; }
warn() { :; }
date() { echo 2026; }
df() { printf 'header\nfs a b %s\n' "$space"; }
uci() { case "$2" in show|get) echo secret; return 0 ;; changes) return 0 ;; esac; }
nft() {
  printf '%s\n' 'table inet fw4 {' 'chain test {' 'counter packets 1 bytes 20 queue num 100 comment "secret"'
  if [ "$duplicate" = 1 ]; then echo 'counter packets 42 bytes 600 queue num 100'; fi
  printf '%s\n' '}' 'chain other {' 'counter packets 2 bytes 400 queue num 100' '}' '}'
}
pkg_is_installed() { [ "$1" = zapret2 ]; }
nfqws_conf_path() { echo "$d/nfqws$1"; }
pkg_version() { echo 1.0.9; }
zapret2_running() { return 0; }
check_nfqueue_kmods() { return 0; }
flow_offload_enabled() { return 1; }
echo 'MemAvailable: 99999 kB' > "$d/proc/meminfo"
echo '100 100' > "$d/proc/net/netfilter/nfnetlink_queue"
echo secret > "$d/etc/config/zapret2"
touch "$d/etc/init.d/zapret2"
space=99999 duplicate=0
for PKG_MGR in apk opkg; do
  doctor_run > "$d/summary"
  doctor_report > "$d/saved"
  cmp "$d/summary" "$d/saved"
  grep -q "менеджер — $PKG_MGR" "$d/saved"
  grep -q 'предупреждений 0 · ошибок 0' "$d/saved"
  if grep -q secret "$d/saved"; then exit 1; fi
done
space=100 duplicate=1
: > "$d/proc/net/netfilter/nfnetlink_queue"
doctor_run > "$d/summary"
grep -q 'правила queue .* 1' "$d/summary"
grep -q 'нет' "$d/summary"
grep -q 'Рекомендации' "$d/summary"
rm "$d/etc/config/zapret2"
if doctor_run > "$d/summary"; then exit 1; fi
grep -q 'ошибок 1' "$d/summary"
if grep -q secret "$d/summary"; then exit 1; fi
echo 'PASS doctor: apk/opkg, queue scope, counters, warnings, failures and report'
sed "s|/tmp/nfqws-doctor|$d/nfqws-doctor|g;s|/etc/nfqws-menu|$d/menu-data|g;s|/usr/bin/menu|$d/menu-link|g" nfqws-menu.sh > "$d/cli"
for cmd in doctor D; do
  rc=0
  sh "$d/cli" "$cmd" > "$d/console" || rc=$?
  [ "$rc" -le 1 ]
  sh "$d/cli" doctor-report > "$d/replay"
  grep -q 'Доктор OpenWrt' "$d/replay"
  grep -q 'Успешно' "$d/replay"
  [ ! -e "$d/menu-data" ] && [ ! -L "$d/menu-link" ] || exit 1
done
echo 'PASS CLI doctor and report without persistent setup'
