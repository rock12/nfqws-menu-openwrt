#!/bin/sh
set -eu
d=$(mktemp -d ./diagnosis.XXXXXX)
trap 'rm -rf "$d"' EXIT
MENU_TMPDIR=$d
PKG_MGR=apk
for f in strategy_check check_note dispatch_choice screen_clear menu_width menu_columns draw_menu; do
  sed -n "/^${f}() {$/,/^}$/p" nfqws-menu.sh |
    sed 's@/tmp/nfqws-diagnosis.txt@"$d"/last@g;s@bin=$(command -v .*@bin=$d/bin@;s@\[ -x @"test" -f @;s@"test" -f "\(.*\)" \]@test -f "\1"@;s@"$bin" --help@sh "$bin" --help@' >> "$d/functions"
done
. "$d/functions"
nfqws_init_path() { echo "$d/bin"; }
overlay_free_kb() { echo 1024; }
check_nfqueue_kmods() { :; }
flow_offload_enabled() { return 1; }
flow_offload_fix_applied() { return 1; }
atomic_copy() { cp "$1" "$2"; }
confirm_no() { return 1; }
info() { :; }
echo 'echo --filter-tcp' > "$d/bin"
printf '%s\n' 'TCP_PORTS=80,443,1024:65535' 'NFQUEUE_NUM=0' 'ARGS="--filter-tcp=443"' > "$d/good"
strategy_check 1 "$d/good" 2
grep -q 'Ошибок — 0' "$d/last"
rc=0
strategy_check 1 "$d/good" 0 >/dev/null || rc=$?
[ "$rc" = 3 ]
for arg in 'TCP_PORTS=443-80' 'UDP_PORTS=65536' 'NFQUEUE_NUM=-1' 'A=--template=test' 'A=--wf-tcp=443' 'A=--hostlist=/etc/nfqws/missing-test.list' 'A="'; do
  echo 'ARGS="--filter-tcp=443"' > "$d/bad"
  echo "$arg" >> "$d/bad"
  if strategy_check 1 "$d/bad" 2 >/dev/null; then echo "unexpected pass $arg"; exit 1; fi
done
echo 'A=--dpi-desync=fake' > "$d/bad"
if strategy_check 2 "$d/bad" 2 >/dev/null; then exit 1; fi
echo 'PASS preflight, cancellation, incompatible engines'
BOLD='' CYAN='' NC='' DIM='' SCRIPT_VERSION=test OWRT_MODEL=test ARCH=test
pkg_is_installed() { return 1; }
dashboard() { :; }
for UI_LANG in ru en; do
  draw_menu | awk '/^ *[0-9]+\)/ {if ($1+0 != (++n % 26)) exit 1} END {if(n!=26) exit 1}'
done
i=0
for fn in menu_install_nfqws menu_zapret2 menu_apk_sig_fix menu_openwrt_mirrors menu_strategies menu_youtube_ggc_fix menu_gamefilter menu_ipset menu_rkn menu_doh_bypass menu_blobs menu_hosts menu_diag run_warpscout run_tgws run_dpi_detector run_awg_install check_current report menu_doh_proxy menu_service pkg_update menu_change_language menu_remove menu_update_self; do
  i=$((i+1))
  if [ "$fn" = report ]; then echo report > "$d/last"; else printf '%s() { echo %s; }\n' "$fn" "$fn" > "$d/stub"; . "$d/stub"; fi
  [ "$(dispatch_choice "$i")" = "$fn" ]
done
[ "$(dispatch_choice 99)" = menu_update_self ]
echo 'PASS RU/EN menu 1..25, legacy update'
stty() { read -r line && echo "$line"; }
echo '24 96' > "$d/size"
COLUMNS=40
[ "$(menu_width 3< "$d/size" < /dev/null)" = 96 ]
stty() { return 1; }
[ "$(menu_width 3< /dev/null)" = 40 ]
unset COLUMNS
[ "$(menu_width 3< /dev/null)" = 64 ]
sed -n '/^menu_columns() {$/,/^}$/p' nfqws-menu.sh | sed 's/\[ -t 1 \]/true/' > "$d/layout"
. "$d/layout"
if grep -Fq '%*' "$d/layout"; then exit 1; fi
for UI_LANG in ru en; do
  COLUMNS=96
  draw_menu > "$d/rendered"
  grep -q ' 1).*14)' "$d/rendered"
  grep -q '13).* 0)' "$d/rendered"
  COLUMNS=40
  draw_menu > "$d/rendered"
  [ "$(grep -c '^ *[0-9]*)' "$d/rendered")" = 26 ]
done
echo 'PASS wide, narrow and missing stty'
COLUMNS=96
awk() { echo partial; return 1; }
draw_menu > "$d/rendered"
[ "$(grep -c '^ *[0-9]*)' "$d/rendered")" = 26 ]
if grep -q partial "$d/rendered"; then exit 1; fi
echo 'PASS fallback after awk failure'
