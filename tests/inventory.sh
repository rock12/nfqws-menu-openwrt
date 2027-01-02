#!/bin/sh
set -eu
d=$(mktemp -d ./inventory.XXXXXX)
trap 'rm -rf "$d"' EXIT
CACHE_DIR=$d/cache MENU_TMPDIR=$d FLOWSEAL_RAW=flow OPENWRT_RAW_BASE=owrt RAW_BASE=repo
BOLD='' NC='' DIM='' YELLOW='' GREEN='' RED='' CYAN=''
mkdir -p "$d/z/ipset" "$d/z/lua" "$d/z/files/fake" "$CACHE_DIR"
sed "s|/opt/zapret2|$d/z|g;s|/etc/nfqws|$d/nfqws|g" src/27-center.sh > "$d/lib"
sed -n '/^atomic_copy() {$/,/^}$/p' nfqws-menu.sh >> "$d/lib"
. "$d/lib"
nfqws_lists_dir() { echo "$d/nfqws$1"; }
nfqws_blobs_dir() { echo "$d/nfqws$1"; }
file_sha256() { sha256sum "$1" | awk '{print $1}'; }
info() { :; }
error() { :; }
warn() { :; }
download_file() { echo "$1" >> "$d/log"; echo data > "$2"; }
for name in zapret-hosts-google zapret-hosts-user zapret-hosts-user-exclude zapret-ip-exclude cust4; do
  echo data > "$d/z/ipset/$name.txt"
done
update_inventory > "$d/result"
grep -q 'Нет эталона 5' "$d/result"
[ ! -f "$d/log" ]
update_inventory fetch
[ "$(wc -l < "$d/log")" -eq 5 ]
update_inventory > "$d/result"
grep -q 'Совпадает 5' "$d/result"
echo local > "$d/z/ipset/cust4.txt"
echo data > "$d/z/lua/tls-watchdog.lua"
echo other > "$d/z/lua/zapret-lib.lua"
echo other > "$d/z/files/fake/custom.bin"
echo data > "$d/z/files/fake/tls_clienthello_custom.bin"
update_inventory fetch
update_inventory detail > "$d/result"
grep -q 'Совпадает 6 · отличается 1' "$d/result"
grep -q 'только наличие 2' "$d/result"
grep -q '/files/fake/custom.bin' "$d/result"
grep -q '/lua/zapret-lib.lua' "$d/result"
grep -qx local "$d/z/ipset/cust4.txt"
cp "$CACHE_DIR/inventory.sha256" "$d/before"
download_file() { echo '<html>' > "$2"; }
if update_inventory fetch; then exit 1; fi
cmp "$CACHE_DIR/inventory.sha256" "$d/before"
grep -qx local "$d/z/ipset/cust4.txt"
echo 'PASS five lists, Lua and binary files, read-only snapshot, failed refresh'
