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
FLOWSEAL_RAW=flow
mkdir -p "$d/ipset" "$CACHE_DIR" "$STRAT_CACHE_DIR/nfqws1" "$d/input/strategies/nfqws1"
for f in sync_catalog sync_flow_lists stage_z2_release upgrade_openwrt_feeds _safe_filename load_strategy file_sha256 atomic_copy adapt_conf_paths_openwrt validate_openwrt_strategy; do
  sed -n "/^${f}() {$/,/^}$/p" nfqws-menu.sh | sed "s|/opt/zapret2/ipset/|$d/ipset/|g" >> "$d/functions"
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
