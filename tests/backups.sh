#!/bin/sh
set -eu
d=$(mktemp -d ./backup-test.XXXXXX)
trap 'rm -rf "$d"' EXIT
base="$d"
root="$base/router"
MENU_TMPDIR="$(pwd)/$base/tmp"
MENU_DIR="$base/archive"
mkdir -p "$root/etc/nfqws" "$base/tmp" "$MENU_DIR" "$base/work"
sed 's|"/\$file"|"$root/$file"|g;s|"/\$d"|"$root/$d"|g;s@cd / @cd "$root" @g;s@/tmp/nfqws-restore.lock@"$base/lock"@g;s@"/etc/init.d/@"$root/etc/init.d/@g;s@/tmp/nfqws-recovery@\$base/recovery@g;s@/tmp/nfqws-upstream.lock@\$base/sync.lock@g' src/25-backups.sh > "$d/library"
. "$d/library"
info() { :; }
warn() { :; }
error() { echo "$*" >&2; }
overlay_free_kb() { echo 99999; }
df() { printf 'header\na b c %s\n' "${free_tmp:-99999}"; }
file_sha256() { sha256sum "$1" | awk '{print $1}'; }
restore_services() { return 0; }
running=''
echo new > "$root/etc/nfqws/test"
echo extra > "$root/etc/nfqws/extra"
for i in 1 2 3 4 5 6; do menu_backup_all; done
[ "$(backup_list | wc -l)" -eq 5 ]
picked=$(backup_list | head -1)
backup_verify "$picked"
echo old > "$root/etc/nfqws/test"
rm "$root/etc/nfqws/extra"
read_menu() { CHOICE=1; }
backup_compare compare > "$d/preview"
grep -q 'nfqws/test' "$d/preview"
[ ! -d "$base/lock" ]
restore_prepare "$base/work"
grep -qx old "$root/etc/nfqws/test"
rc=0
restore_worker "$base/work" 0 || rc=$?
[ "$rc" = 1 ]
grep -qx old "$root/etc/nfqws/test"
[ ! -e "$root/etc/nfqws/extra" ]
echo 'PASS five archives, preview and timeout rollback'
touch "$base/work/accept"
restore_worker "$base/work" 1
grep -qx new "$root/etc/nfqws/test"
grep -qx extra "$root/etc/nfqws/extra"
echo old > "$root/etc/nfqws/test"
rm "$root/etc/nfqws/extra"
restore_services() { grep -qx old "$root/etc/nfqws/test"; }
rc=0
restore_worker "$base/work" 1 || rc=$?
[ "$rc" = 1 ]
grep -qx old "$root/etc/nfqws/test"
echo 'PASS confirmation and failed service rollback'
restore_services() { return 0; }
confirm_no() { return 0; }
logger() { :; }
timeout() { :; }
rm "$base/work/accept"
mkdir "$base/lock"
rc=0
restore_start "$base/work" </dev/null || rc=$?
[ "$rc" = 1 ]
grep -qx old "$root/etc/nfqws/test"
[ ! -e "$root/etc/nfqws/extra" ] && [ ! -d "$base/lock" ] || exit 1
echo 'PASS EOF while awaiting confirmation'
picked=$(backup_list | head -1)
if free_tmp=0 backup_verify "$picked" 2>/dev/null; then exit 1; fi
echo bad > "$picked.sha256"
if backup_verify "$picked" 2>/dev/null; then exit 1; fi
overlay_free_kb() { echo 20; }
if menu_backup_all 2>/dev/null; then exit 1; fi
[ "$(backup_list | wc -l)" -eq 5 ]
echo 'PASS checksum and low space guards'
