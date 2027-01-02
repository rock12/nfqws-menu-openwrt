#!/bin/sh
# Extract only the functions under test. Never run router startup code.
set -eu
d=$(mktemp -d ./test.XXXXXX)
trap 'exec 3>&-; rm -rf "$d"' EXIT
MENU_TMPDIR=$d
MENU_DIR=$MENU_TMPDIR
for f in pkg_update pkg_install pkg_remove opkg_wait atomic_copy backup_file validate_archive stage_feed_package switch_remove remove_installed file_sha256 fetch_key z2_local_apk zapret2_install verify_z2_asset menu_strategies load_strategy validate_openwrt_strategy keep_openwrt_settings _safe_filename; do
  sed -n "/^${f}() {$/,/^}$/p" nfqws-menu.sh >> "$d/functions"
done
. "$d/functions"
info() { :; }
warn() { :; }
error() { :; }
pidof() { return 1; }
sleep() { :; }
opkg() {
  echo "opkg $*" >&3
  if [ "$1" = download ]; then echo test > "$2"_1.ipk; fi
}
apk() {
  echo "apk $*" >&3
  if [ "$1" = fetch ]; then echo test > "$2"-1.apk; fi
  return "$apk_rc"
}
exec 3>"$d/log"
apk_rc=0
for PKG_MGR in opkg apk; do
  pkg_update
  pkg_install sample
  pkg_remove sample
  stage_feed_package "demo-$PKG_MGR"
  [ -s "$staged_pkg" ]
done
grep -qx 'opkg install sample' "$d/log"
grep -qx 'opkg remove sample' "$d/log"
grep -qx 'apk --update-cache add sample' "$d/log"
grep -qx 'apk del sample' "$d/log"
apk_rc=1
if pkg_install broken; then exit 1; fi
if grep -q untrusted "$d/log"; then exit 1; fi
pidof() { return 0; }
PKG_MGR=opkg
if pkg_install busy; then exit 1; fi
if grep -q busy "$d/log"; then exit 1; fi
pkg_is_installed() { return 0; }
confirm_no() { return 0; }
menu_backup_all() { return 1; }
pkg_remove() { echo removed > "$d/removed"; }
if switch_remove old; then exit 1; fi
[ ! -f "$d/removed" ]
echo "PASS apk/opkg, busy lock, switch cancellation"
echo old > "$d/live"
backup_file "$d/live"
backup_file "$d/live"
set -- "$d"/live.bak.*
[ "$#" = 2 ]
if atomic_copy "$d/missing" "$d/live" 600; then exit 1; fi
grep -qx old "$d/live"
echo new > "$d/source"
atomic_copy "$d/source" "$d/live" 600
grep -qx new "$d/live"
download_file() { echo invalid > "$2"; }
if fetch_key https://example.invalid/nfqws-keenetic.pem "$d/live"; then exit 1; fi
grep -qx new "$d/live"
mkdir -p "$d/etc/nfqws"
echo data > "$d/etc/nfqws/test"
(cd "$d" && tar -czf good.tar.gz etc/nfqws && tar -czf bad.tar.gz live)
validate_archive "$d/good.tar.gz"
if validate_archive "$d/bad.tar.gz"; then exit 1; fi
echo "PASS backup, atomic write, key mismatch, archive scope"
NFQWS_VER=1
STRAT_CACHE_DIR="$MENU_DIR/cache"
REPO_SHA256SUMS_CACHE="$MENU_DIR/sums"
RAW_BASE=offline
BOLD='' NC='' LBL_M2='' LBL_BACK='' LBL_PROMPT=''
pick_nfqws_ver() { :; }
nfqws_conf_path() { echo "$MENU_DIR/live"; }
nfqws_init_path() { echo fake; }
list_strategies() { echo test.conf; }
read_menu() { CHOICE=1; }
download_file() { return 1; }
adapt_conf_paths_openwrt() { :; }
sync_blobs_and_lua_for_conf() { :; }
fix_isp_interface() { :; }
confirm_no() { return 1; }
strategy_check() { return 0; }
restart_checked() { service_restart "$1"; }
service_restart() { return "$rc"; }
mkdir -p "$STRAT_CACHE_DIR/nfqws1"
src="$STRAT_CACHE_DIR/nfqws1/test.conf"
printf '%s\n' 'CONFIG_VERSION=8' 'ISP_INTERFACE="eth3"' 'NFQWS_ARGS="test"' 'MODE_LIST="test"' > "$src"
echo "$(file_sha256 "$src")  strategies/nfqws1/test.conf" > "$REPO_SHA256SUMS_CACHE"
rc=1
if menu_strategies >/dev/null; then exit 1; fi
grep -qx new "$d/live"
rc=0
menu_strategies >/dev/null
cmp "$src" "$d/live"
echo broken > "$src"
if menu_strategies >/dev/null; then exit 1; fi
grep -q MODE_LIST "$d/live"
echo "PASS offline config, restart rollback, hash rejection"
# Verify both package formats reject a damaged release before switching.
check_free_space_kb() { :; }
_zapret2_owrt_arch() { echo x86_64; }
ZAPRET2_REL_BASE=mock
pkg_update() { :; }
download_file() { echo bad > "$2"; echo "$1" >> "$d/urls"; }
switch_remove() { echo switched > "$d/switched"; return 1; }
for PKG_MGR in apk opkg; do
  if zapret2_install; then exit 1; fi
  [ ! -f "$d/switched" ]
done
grep -qx 'mock/zapret2_x86_64.apk' "$d/urls"
grep -qx 'mock/zapret2_x86_64.ipk' "$d/urls"
echo "PASS bad APK/IPK blocked before package removal"
# Simulate a missing signing key without touching any router paths.
if [ -n "${APK_FIXTURES:-}" ]; then
  _zapret2_owrt_arch() { echo aarch64_cortex-a53; }
  download_file() { cp "$APK_FIXTURES/${1##*/}" "$2"; }
else
  verify_z2_asset() { grep -qx bad "$2"; }
fi
PKG_MGR=apk
pkg_is_installed() { return 1; }
apk() {
  echo "$*" >> "$d/apk-log"
  case "$1" in verify) return 1 ;; esac
  case "$*" in *--simulate*) return "$simulate_rc" ;; esac
  return 0
}
simulate_rc=0
if zapret2_install; then exit 1; fi
[ ! -f "$d/switched" ]
[ "$(wc -l < "$d/apk-log")" -eq 1 ]
confirm_no() { return 0; }
simulate_rc=1
if zapret2_install; then exit 1; fi
[ ! -f "$d/switched" ]
simulate_rc=0
if zapret2_install; then exit 1; fi
[ -f "$d/switched" ]
z2_local_apk install "$(_zapret2_owrt_arch)" "$d/zapret2.apk" "$d/luci-app-zapret2.apk"
grep -q '^add nftables .* luci-base$' "$d/apk-log"
grep -q '^add --no-network --no-cache --repositories-file /dev/null --allow-untrusted .*zapret2.apk .*luci-app-zapret2.apk$' "$d/apk-log"
echo changed > "$d/zapret2.apk"
if z2_local_apk install "$(_zapret2_owrt_arch)" "$d/zapret2.apk" ""; then exit 1; fi
echo "PASS consent, signed dependencies, simulation, offline APKs, recheck"
for f in flowseal_options flowseal_nfqws1_options; do
  sed -n "/^${f}() {$/,/^}$/p" nfqws-menu.sh > "$d/$f.sh"
  . "$d/$f.sh"
done
cat > "$d/fs1.bat" <<'EOF'
start "zapret" winws2.exe --wf-tcp-out=80,443 ^
--filter-tcp=443 --lua-desync=drop --lua-desync=fake:ip_ttl=5:seqovl=2:seqovl_pattern=0x00000000:badsum ^
--new ^
--filter-udp=443 --lua-desync=fake:blob=quic_google:repeats=4
EOF
: > "$d/blobs.lua"
fs1_out=$(flowseal_nfqws1_options "$d/fs1.bat" "$d/blobs.lua" 0)
[ ! -e "$MENU_TMPDIR/fs1_raw.txt" ]
case "$fs1_out" in
  *"--new"*"--filter-udp=443"*) ;;
  *) echo "FAIL missing --new split: $fs1_out" >&2; exit 1 ;;
esac
case "$fs1_out" in
  *"--dpi-desync-split-seqovl-pattern=0x00000000"*) ;;
  *) echo "FAIL hex seqovl_pattern: $fs1_out" >&2; exit 1 ;;
esac
case "$fs1_out" in
  *"--dpi-desync-ttl=1"*) echo "FAIL drop ttl=1 leaked over ip_ttl=5: $fs1_out" >&2; exit 1 ;;
  *"--dpi-desync-ttl=5"*) ;;
  *) echo "FAIL missing ip_ttl=5: $fs1_out" >&2; exit 1 ;;
esac
echo "PASS flowseal_nfqws1_options (--new, hex seqovl_pattern, drop+ip_ttl, tmp cleanup)"
cat > "$d/alias.bat" <<'EOF'
start winws2.exe --wf-tcp-out=443 ^
--blob=sample:0x0011 ^
--template=i --ipset-exclude="%LISTS%ipset-exclude.txt" --new ^
--template=h --hostlist-exclude="%LISTS%list-exclude.txt" --import=i --new ^
--filter-tcp=443 --import=h --lua-desync=fake:blob=sample
EOF
out=$(flowseal_nfqws1_options "$d/alias.bat" "$d/blobs.lua" 0)
for opt in --hostlist-exclude= --ipset-exclude= 0x0011; do
  printf '%s\n' "$out" | grep -q -- "$opt"
done
echo '--import=missing' >> "$d/alias.bat"
if flowseal_nfqws1_options "$d/alias.bat" "$d/blobs.lua" 0 >/dev/null; then exit 1; fi
echo 'PASS nested exclusions, inline data and unknown import rejection'
