#!/bin/sh
set -eu
d=$(mktemp -d ./sync.XXXXXX)
trap 'rm -rf "$d"' EXIT
MENU_TMPDIR=$d
CACHE_DIR=$d/cache
STRAT_CACHE_DIR=$d/strategies
REPO_SHA256SUMS_CACHE=$d/cache/index
BLOBS_SUMS_CACHE=$d/cache/blobs
RAW_BASE=mock
OPENWRT_RAW_BASE=owrt
FLOWSEAL_RAW=flow
mkdir -p "$d/ipset" "$d/etc/nfqws" "$d/etc/nfqws2/blobs" "$d/etc/nfqws2/lists" "$d/z2/lua" "$CACHE_DIR" "$STRAT_CACHE_DIR/nfqws1" "$d/input/strategies/nfqws1" "$d/input/strategies/blobs" "$d/input/strategies/lists" "$d/owrt"
for f in sync_catalog sync_flow_lists stage_z2_release upgrade_openwrt_feeds _sync_extra_assets _safe_filename load_strategy file_sha256 atomic_copy adapt_conf_paths_openwrt validate_openwrt_strategy nfqws_blobs_dir nfqws_lists_dir menu_update_self; do
  sed -n "/^${f}() {$/,/^}$/p" nfqws-menu.sh | sed "s|/opt/zapret2/ipset/|$d/ipset/|g; s|/opt/zapret2/lua|$d/z2/lua|g; s|/opt/etc/nfqws|OPT_ETC_NFQWS|g; s|/etc/nfqws|$d/etc/nfqws|g; s|OPT_ETC_NFQWS|/opt/etc/nfqws|g" >> "$d/functions"
done
. "$d/functions"
backup_file() { cp "$1" "$1.bak"; }
warn() { :; }
info() { :; }
error() { :; }
data=example.org
download_file() {
  case "$1" in
    mock/*) cp "$d/input/${1#mock/}" "$2" ;;
    owrt/*) rel=${1#owrt/}; cp "$d/owrt/${rel%%\?*}" "$2" ;;
    flow/*) echo "$data" > "$2" ;;
    https://*) echo package > "$2" ;;
    *) return 1 ;;
  esac
}
src="$d/input/strategies/nfqws1/a.conf"
printf '%s\n' 'CONFIG_VERSION=8' 'ISP_INTERFACE="eth3"' 'NFQWS_ARGS="--hostlist=/opt/etc/nfqws/user.list"' > "$src"
sha=$(file_sha256 "$src")
printf '%s  %s\n' "$sha" strategies/nfqws1/a.conf "$sha" strategies/nfqws2/b.conf "$sha" strategies/blobs/a.bin > "$d/input/SHA256SUMS"
echo old > "$STRAT_CACHE_DIR/nfqws1/a.conf"
sync_catalog
cmp "$src" "$STRAT_CACHE_DIR/nfqws1/a.conf"
grep -q /etc/nfqws/user.list "$d/candidate"
echo '<html>' > "$d/input/SHA256SUMS"
if sync_catalog; then exit 1; fi
grep -q "$sha" "$REPO_SHA256SUMS_CACHE"
echo custom.org > "$d/ipset/zapret-hosts-user.txt"
echo example.org > "$d/ipset/zapret-hosts-google.txt"
sync_flow_lists
data=updated.org
sync_flow_lists
grep -qx custom.org "$d/ipset/zapret-hosts-user.txt"
grep -qx updated.org "$d/ipset/zapret-hosts-google.txt"
grep -qx example.org "$d/ipset/zapret-hosts-google.txt.bak"
data='<html>'
if sync_flow_lists; then exit 1; fi
grep -qx updated.org "$d/ipset/zapret-hosts-google.txt"
echo "PASS catalog, corrupt manifest, local lists, backup"
_zapret2_owrt_arch() { echo aarch64_cortex-a53; }
pkg_version() { echo 1.0.9-r1; }
echo package > "$d/sample"
fixture_sha=$(file_sha256 "$d/sample")
jsonfilter() {
  case "$4" in
    @.tag_name) echo v1.0.10 ;;
    *@.assets*.name) printf '%s\n' "zapret2_aarch64_cortex-a53.$ext" "luci-app-zapret2.$ext" ;;
    *@.assets*.digest) echo "sha256:$fixture_sha" ;;
    *) return 1 ;;
  esac
}
for PKG_MGR in apk opkg; do
  stage_z2_release
  case "$PKG_MGR" in apk) ext=apk ;; *) ext=ipk ;; esac
  test -s "$CACHE_DIR/z2-next/zapret2_aarch64_cortex-a53.$ext"
  test -s "$CACHE_DIR/z2-next/luci-app-zapret2.$ext"
done
fixture_sha=$(file_sha256 "$src")
if stage_z2_release; then exit 1; fi
[ ! -f "$CACHE_DIR/z2-next/version" ]
echo "PASS release staging apk/ipk, digest mismatch"
pkg_is_installed() { return 0; }
pkg_update() { :; }
opkg_wait() { :; }
menu_backup_all() { echo backup >> "$d/updates"; }
apk() {
  case "$1" in
    list) printf '%s\n' nfqws2-keenetic-1.6.6-r1 nfqws-keenetic-web-3.1.6-r1 kernel-6.12 ;;
    *) echo "$*" >> "$d/updates" ;;
  esac
}
opkg() {
  case "$1" in
    list-upgradable) printf '%s\n' "nfqws-keenetic - old - new" "busybox - old - new" ;;
    *) echo "$*" >> "$d/updates" ;;
  esac
}
PKG_MGR=apk
upgrade_openwrt_feeds
PKG_MGR=opkg
upgrade_openwrt_feeds
printf '%s\n' backup 'add --upgrade nfqws2-keenetic nfqws-keenetic-web' backup 'upgrade nfqws-keenetic' > "$d/expected"
cmp "$d/updates" "$d/expected"
echo "PASS scoped feed upgrades, apk/opkg"
printf 'newblob' > "$d/input/strategies/blobs/a.bin"
blob_sha=$(file_sha256 "$d/input/strategies/blobs/a.bin")
printf '%s  %s\n' "$blob_sha" a.bin > "$BLOBS_SUMS_CACHE"
printf 'oldblob' > "$d/etc/nfqws/a.bin"
printf 'oldblob' > "$d/etc/nfqws2/blobs/a.bin"
printf 'new.example\n' > "$d/input/strategies/lists/google.list"
printf 'old.example\n' > "$d/etc/nfqws/google.list"
printf 'old.example\n' > "$d/etc/nfqws2/lists/google.list"
printf -- '-- updated lua\n' > "$d/owrt/quic-upgrade.lua"
printf -- '-- old lua\n' > "$d/z2/lua/quic-upgrade.lua"
_sync_extra_assets
grep -q old.example "$d/etc/nfqws/google.list"
grep -q 'old lua' "$d/z2/lua/quic-upgrade.lua"
cp "$d/etc/nfqws/google.list" "$CACHE_DIR/nfqws-lists/nfqws1-google.list"
cp "$d/etc/nfqws2/lists/google.list" "$CACHE_DIR/nfqws-lists/nfqws2-google.list"
cp "$d/z2/lua/quic-upgrade.lua" "$CACHE_DIR/openwrt-lua/quic-upgrade.lua"
_sync_extra_assets
cmp "$d/input/strategies/blobs/a.bin" "$d/etc/nfqws/a.bin"
cmp "$d/input/strategies/blobs/a.bin" "$d/etc/nfqws2/blobs/a.bin"
cmp "$d/input/strategies/lists/google.list" "$d/etc/nfqws/google.list"
cmp "$d/input/strategies/lists/google.list" "$d/etc/nfqws2/lists/google.list"
cmp "$d/owrt/quic-upgrade.lua" "$d/z2/lua/quic-upgrade.lua"
echo "PASS extra assets sync (nfqws1 + nfqws2 + lua)"
MENU_DIR=$d
REPO=mock/repo
BRANCH=main
SCRIPT_VERSION="1.0.80-openwrt"
LBL_BACK=Back
LBL_PROMPT="> "
CLI_MODE=1
SELF_UPDATE_URL="$OPENWRT_RAW_BASE/nfqws-menu.sh"
_resolve_self_path() { echo "$d/self.sh"; }
_cleanup_tmpdir() { :; }
pause() { :; }
confirm_no() { return 1; }
printf 'SCRIPT_VERSION="1.0.80-openwrt"\necho old\n' > "$d/self.sh"
printf 'SCRIPT_VERSION="1.0.81-openwrt"\necho new\n' > "$d/owrt/nfqws-menu.sh"
new_sha=$(file_sha256 "$d/owrt/nfqws-menu.sh")
printf '%s  nfqws-menu.sh\n' "$new_sha" > "$d/owrt/SHA256SUMS"
read_menu() { CHOICE=2; }
menu_update_self >/dev/null
cmp "$d/owrt/nfqws-menu.sh" "$d/self.sh"
printf 'SCRIPT_VERSION="1.0.82-openwrt"\necho star\n' > "$d/owrt/nfqws-menu.sh"
star_sha=$(file_sha256 "$d/owrt/nfqws-menu.sh")
printf '%s *nfqws-menu.sh\n' "$star_sha" > "$d/owrt/SHA256SUMS"
menu_update_self >/dev/null
cmp "$d/owrt/nfqws-menu.sh" "$d/self.sh"
printf '0000000000000000000000000000000000000000000000000000000000000000  nfqws-menu.sh\n' > "$d/owrt/SHA256SUMS"
step=0
read_menu() { step=$((step + 1)); [ "$step" -eq 1 ] && CHOICE=2 || CHOICE=0; }
menu_update_self >/dev/null
grep -q 'echo star' "$d/self.sh"
echo "PASS menu_update_self SHA256SUMS (standard + binary * + mismatch)"
