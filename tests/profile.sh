#!/bin/sh
set -eu
d=$(mktemp -d ./yt-test.XXXXXX)
trap 'rm -rf "$d"' EXIT
MENU_DIR=$d
OPENWRT_RAW_BASE=test
mkdir -p "$d/etc/init.d" "$d/etc/config" "$d/opt/zapret2/lua"
echo config > "$d/etc/config/zapret2"
echo '#!/bin/sh' > "$d/etc/init.d/zapret2"
chmod +x "$d/etc/init.d/zapret2"
MENU_TMPDIR=$d
strategy_check() { return 0; }
for f in checked_z2 z2_candidate zapret2_is_installed _yt_apply_custom_profile _z2_strip_yt_observe_opt _z2_strip_yt_watchdog_opt uci_set_val; do
  sed -n "/^${f}() {$/,/^}$/p" nfqws-menu.sh | sed "s|\\[ -x /etc/init.d/|[ -f /etc/init.d/|g;s|/etc/|$d/etc/|g;s|/opt/|$d/opt/|g" >> "$d/functions"
done
. "$d/functions"
pkg_is_installed() { return 1; }
uci() {
  case "$*" in
    '-q changes zapret2') printf '%s' "${pending_test:-}" ;;
    '-q get zapret2.config') echo main ;;
    '-q get zapret2.config.NFQWS2_OPT') echo old ;;
    'set zapret2.config.NFQWS2_OPT='*) echo "$*" > "$d/set" ;;
    'commit zapret2') return "$commit_rc" ;;
  esac
}
backup_file() { :; }
download_file() { echo mock > "$2"; }
zapret2_apply_and_restart() { echo restarted > "$d/restart"; }
error() { echo "$*" >&2; }
warn() { echo "$*" >&2; }
commit_rc=0
atomic_copy() { cp "$1" "$2"; }
pending_test=unsaved
if checked_z2 new 443 0; then exit 1; fi
[ ! -f "$d/set" ]
pending_test=''
zapret2_apply_and_restart() {
  if [ ! -f "$d/failed" ]; then
    echo changed > "$d/etc/config/zapret2"
    touch "$d/failed"
    return 1
  fi
  echo restarted > "$d/restart"
}
if checked_z2 new 443 0; then exit 1; fi
grep -qx config "$d/etc/config/zapret2"
test -f "$d/restart"
rm -f "$d/restart"
echo 'PASS pending UCI and failed restart rollback'
if ! _yt_apply_custom_profile googlevideo_ws; then echo failed; exit 1; fi
grep -q GooglevideoWS "$d/set"
grep -qx googlevideo_ws "$d/z2_yt_mode"
test -f "$d/restart"
echo "PASS GooglevideoWS via zapret2"
rm -f "$d/restart" "$d/z2_yt_mode"
commit_rc=1
if _yt_apply_custom_profile googlevideo_ws 2>"$d/error"; then exit 1; fi
grep -q 'UCI zapret2' "$d/error"
[ ! -f "$d/restart" ] && [ ! -f "$d/z2_yt_mode" ] || exit 1
commit_rc=0
rm -f "$d/etc/init.d/zapret2"
if _yt_apply_custom_profile googlevideo_ws 2>"$d/error"; then exit 1; fi
grep -q 'init.d/zapret2' "$d/error"
unset -f uci
if _yt_apply_custom_profile googlevideo_ws 2>"$d/error"; then exit 1; fi
grep -q 'uci' "$d/error"
echo "PASS missing UCI, missing service and commit failure"
rm -f "$d/etc/config/zapret2"
mv "$d/opt/zapret2" "$d/old"
PKG_MGR=apk
confirm_no() { return 0; }
zapret2_install() { echo offered > "$d/install"; return 1; }
if _yt_apply_custom_profile googlevideo_ws 2>"$d/error"; then exit 1; fi
test -s "$d/install"
echo "PASS missing engine opens installer"
