#!/bin/sh
set -eu
if [ -z "${1:-}" ]; then
  echo "Usage: $0 <upstream-dir> [flow-dir]" >&2
  exit 2
fi
d=$(mktemp -d ./compat.XXXXXX)
trap 'rm -rf "$d"' EXIT
MENU_TMPDIR=$d
for f in adapt_conf_paths_openwrt validate_openwrt_strategy keep_openwrt_settings set_conf_var detect_isp_interface; do
  sed -n "/^${f}() {$/,/^}$/p" nfqws-menu.sh >> "$d/functions"
done
. "$d/functions"
ubus() { echo '{"l3_device":"pppoe-wan"}'; }
jsonfilter() { echo pppoe-wan; }
[ "$(detect_isp_interface)" = pppoe-wan ]
printf '%s\n' IPV6_ENABLED=0 NFQUEUE_NUM=410 > "$d/old"
count=0
for v in 1 2; do
  for f in "$1/strategies/nfqws$v/"*.conf; do
    tr -d '\r' < "$f" > "$d/config"
    adapt_conf_paths_openwrt "$d/config"
    validate_openwrt_strategy "$d/config" "$v" || { echo "FAIL $f"; exit 1; }
    count=$((count+1))
  done
done
keep_openwrt_settings "$d/old" "$d/config"
grep -qx 'NFQUEUE_NUM=410' "$d/config"
grep -qx 'IPV6_ENABLED=0' "$d/config"
echo 'TCP_PORTS=0' >> "$d/config"
if validate_openwrt_strategy "$d/config" 2 >/dev/null; then exit 1; fi
echo "PASS $count configs, WAN, queue, IPv6, duplicate flags"
if [ -n "${2:-}" ]; then
  sed -n '/^flowseal_options() {$/,/^}$/p' nfqws-menu.sh > "$d/flow"
  . "$d/flow"
  sed -n '/^flowseal_nfqws1_options() {$/,/^}$/p' nfqws-menu.sh > "$d/flow1"
  . "$d/flow1"
  count=0
  for f in "$2"/general*.bat; do
    tr -d '\r' < "$f" > "$d/input"
    for gf in 0 1; do
      flowseal_options "$d/input" "$gf" "$d/raw" > "$d/options" || { echo "FAIL $f, gf=$gf"; exit 1; }
      grep -q -- '--filter-' "$d/options"
      if grep -Eq -- '--wf-|%[[:alnum:]]+%|/opt/etc/|winws2.exe' "$d/options"; then exit 1; fi
      flowseal_nfqws1_options "$d/input" "$2/lua/blobs.lua" "$gf" > "$d/options1" || { echo "FAIL v1 $f gf=$gf"; exit 1; }
      grep -q -- '--filter-' "$d/options1"
      if grep -Eq -- '--(template|import|blob|lua-init|lua-desync)(=| |$)' "$d/options1"; then exit 1; fi
      count=$((count+1))
    done
  done
  echo "PASS $count Flowseal conversions for each engine"
fi
