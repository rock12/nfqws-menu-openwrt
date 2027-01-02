#!/bin/sh
set -eu
d=$(mktemp -d ./dashboard.XXXXXX)
trap 'rm -rf "$d"' EXIT
CACHE_DIR=$d
mkdir -p "$d/proc/net/netfilter" "$d/z2-next"
sed "s|/proc/|$d/proc/|g;s|/tmp/nfqws-diagnosis.txt|$d/report|g" src/28-interface.sh > "$d/ui"
. "$d/ui"
UI_LANG=ru PKG_MGR=apk ARCH=aarch64 SCRIPT_VERSION=1.0.90-openwrt
OWRT_MODEL='GL.iNet GL-MT6000' OWRT_RELEASE='OpenWrt 25.12 test'
BOLD='' DIM='' NC='' YELLOW='' GREEN='' RED='' CYAN=''
pkg_is_installed() { return 1; }
zapret2_is_installed() { return 0; }
zapret2_running() { return 0; }
pkg_version() { echo 1.0.9; }
pidof() { [ "$1" = https-dns-proxy ]; }
nft() { :; }
flow_offload_fix_applied() { :; }
check_nfqueue_kmods() { :; }
df() { printf 'header\na b c 88064\n'; }
date() { echo '01.01 10:30'; }
printf 'MemTotal: 1048576 kB\nMemAvailable: 729088 kB\n' > "$d/proc/meminfo"
echo '200 100' > "$d/proc/net/netfilter/nfnetlink_queue"
echo 'addr 01 40 00 80 eth0' > "$d/proc/net/if_inet6"
echo v1.0.10 > "$d/z2-next/version"
echo ok > "$d/last-sync"
echo ok > "$d/report"
dashboard > "$d/status"
cat "$d/status"
for item in 'zapret2 1.0.9  работает' '312/1024' '86 MiB' 'NFQUEUE 1' 'IPv6 +' 'fw4 +' 'DoH +' 'v1.0.10' '01.01 10:30'; do
  grep -Fq "$item" "$d/status"
done
menu_width() { echo 80; }
sed -n '/^menu_columns() {$/,/^}$/p' nfqws-menu.sh | sed 's/\[ -t 1 \]/true/' > "$d/columns"
. "$d/columns"
draw_menu > "$d/screen"
cat "$d/screen"
LC_ALL=C awk '{gsub(/[\200-\277]/,"")}
  /^[-]+[+][-]+$/ {if(length!=79 || index($0,"+")!=40) exit 1; bars++}
  /^ *[0-9]+\)/ {if(index($0,"|")!=40) exit 1; rows++}
  END {if(NR>23 || bars!=2 || rows!=13) exit 1}' "$d/screen"
echo 'PASS 80x24 with staged update and input row'
UI_LANG=en PKG_MGR=opkg
zapret2_running() { return 1; }
df() { return 1; }
rm "$d/proc/meminfo" "$d/z2-next/version" "$d/last-sync" "$d/report"
dashboard > "$d/status"
grep -Fq 'RAM ? MiB' "$d/status"
grep -Fq 'stopped' "$d/status"
grep -Fq 'no data' "$d/status"
if grep -Fq v1.0.10 "$d/status"; then exit 1; fi
echo 'PASS dashboard apk/opkg, cache, stopped engine and missing data'
