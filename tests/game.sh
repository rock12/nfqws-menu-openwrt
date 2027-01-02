#!/bin/sh
set -eu
d=$(mktemp -d ./game-test.XXXXXX)
trap 'rm -rf "$d"' EXIT
MENU_DIR=$d
mkdir -p "$d/etc/nfqws2/blobs" "$d/etc/nfqws2/lists" "$d/etc/nfqws/blobs" "$d/etc/nfqws/lists" "$d/etc/init.d" "$d/opt/zapret2/files/fake" "$d/opt/zapret2/ipset"
sed "s|/etc/|$d/etc/|g;s|/opt/|$d/opt/|g;s|\\[ -x $d/etc/init.d/|[ -f $d/etc/init.d/|g" src/16-game.sh > "$d/lib.sh"
. "$d/lib.sh"

BOLD="" GREEN="" RED="" YELLOW="" NC="" LBL_M10="Game Filter" LBL_BACK="Back" LBL_PROMPT=">"
FLOWSEAL_RAW="https://example.invalid" RAW_BASE="https://example.invalid"
CLI_MODE=0
info() { printf 'INFO: %s\n' "$*"; }
warn() { printf 'WARN: %s\n' "$*" >&2; }
error() { printf 'ERR: %s\n' "$*" >&2; }
pause() { :; }
backup_file() { :; }
_trim_trailing_blank_lines() { :; }

# 1. _gf_z2_strip_opt edge cases
[ "$(_gf_z2_strip_opt "")" = "" ]
gf_only="--blob=gf_tls:@/opt/zapret2/files/fake/tls_clienthello_4pda_to.bin --blob=gf_game:@/opt/zapret2/files/fake/quic_initial_4pda_to.bin --name=GameFilter_TCP --filter-tcp=1024-65535 --new --name=GameFilter_UDP --filter-udp=1024-65535"
[ "$(_gf_z2_strip_opt "$gf_only")" = "" ]
mixed="--blob=gf_tls:@a --blob=gf_game:@b --blob=my_blob:@c --ipcache-hostname --filter-tcp=443 --lua-desync=fake:blob=my_blob --new --name=GameFilter_TCP --filter-tcp=1024-65535 --new --name=GameFilter_UDP --filter-udp=1024-65535"
res=$(_gf_z2_strip_opt "$mixed")
printf '%s' "$res" | grep -q -- '--blob=my_blob:@c'
printf '%s' "$res" | grep -q -- '--ipcache-hostname'
printf '%s' "$res" | grep -q -- '--filter-tcp=443'
if printf '%s' "$res" | grep -q 'GameFilter_'; then exit 1; fi
if printf '%s' "$res" | grep -q 'gf_tls'; then exit 1; fi
echo "PASS _gf_z2_strip_opt"

# 2. _gf_toggle_zapret2 round-trip + no global variable leak
touch "$d/opt/zapret2/files/fake/tls_clienthello_4pda_to.bin" "$d/opt/zapret2/files/fake/quic_initial_4pda_to.bin"
echo "1" > "$d/opt/zapret2/files/fake/tls_clienthello_4pda_to.bin"
echo "1" > "$d/opt/zapret2/files/fake/quic_initial_4pda_to.bin"
Z2_OPT="--filter-tcp=443"
Z2_TCP="80,443"
Z2_UDP="443"
uci() {
  case "$*" in
    '-q get zapret2.config') echo main ;;
    '-q get zapret2.config.NFQWS2_OPT') printf '%s' "$Z2_OPT" ;;
    '-q get zapret2.config.NFQWS2_PORTS_TCP') printf '%s' "$Z2_TCP" ;;
    '-q get zapret2.config.NFQWS2_PORTS_UDP') printf '%s' "$Z2_UDP" ;;
    'commit zapret2') return 0 ;;
  esac
}
uci_set_val() {
  case "$1" in
    zapret2.config.NFQWS2_OPT) Z2_OPT="$2" ;;
    zapret2.config.NFQWS2_PORTS_TCP) Z2_TCP="$2" ;;
    zapret2.config.NFQWS2_PORTS_UDP) Z2_UDP="$2" ;;
  esac
}
zapret2_apply_and_restart() { return 0; }
_gf_toggle_zapret2 "on" >/dev/null
printf '%s' "$Z2_OPT" | grep -q -- '--name=GameFilter_TCP'
[ "$Z2_TCP" = "80,443,1024-65535" ]
[ "$Z2_UDP" = "443,1024-65535" ]
[ -s "$d/z2_gf_orig.ports" ]
_gf_toggle_zapret2 "off" >/dev/null
[ "$Z2_OPT" = "--filter-tcp=443" ]
[ "$Z2_TCP" = "80,443" ]
[ "$Z2_UDP" = "443" ]
[ ! -e "$d/z2_gf_orig.ports" ]
[ -z "${GF_ORIG_TCP:-}" ] && [ -z "${GF_ORIG_UDP:-}" ]
echo "PASS _gf_toggle_zapret2 round-trip"

# 3. menu_gamefilter rollback on sync failure & warn on restart failure
printf 'NFQWS_BASE_ARGS=""\n' > "$d/etc/nfqws2/nfqws2.conf"
touch "$d/etc/init.d/nfqws2-keenetic"
sync_rc=1
restart_rc=1
sync_blobs_and_lua_for_conf() { return "$sync_rc"; }
service_restart() { return "$restart_rc"; }
step=0
read_menu() {
  step=$((step + 1))
  case "$step" in
    1) CHOICE=1 ;;
    2) sync_rc=0; CHOICE=1 ;;
    3) CHOICE=2 ;;
    *) CHOICE=0 ;;
  esac
  return 0
}
menu_gamefilter >"$d/out" 2>"$d/err"
grep -q 'Не удалось загрузить blobs' "$d/err"
grep -q 'перезапуск сервиса не удался' "$d/err"
if grep -q 'BEGIN nfqws-menu GameFilter' "$d/etc/nfqws2/nfqws2.conf"; then exit 1; fi
echo "PASS menu_gamefilter rollback and restart warning"
