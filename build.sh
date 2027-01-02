#!/bin/sh
# Build the standalone router script on the development machine.
set -eu
cd "$(dirname "$0")"
export LC_ALL=C
case "${1:-}" in
  ""|--check) ;;
  *) echo "Usage: sh build.sh [--check]" >&2; exit 2 ;;
esac
out=nfqws-menu.sh
tmp=$(mktemp -d ./.build.XXXXXX)
trap 'rm -rf "$tmp"' EXIT
trap 'exit 1' HUP INT TERM
action=${1:-}
set -- src/*.sh
printf '%s\n' "$@" | sed 's|^src/||' > "$tmp/modules.txt"
cmp "$tmp/modules.txt" src/modules.txt || {
  echo 'Check module names and order against src/modules.txt' >&2
  exit 1
}
for part do
  [ -s "$part" ] || { echo "Missing or empty module: $part" >&2; exit 1; }
  sh -n "$part"
done
cat "$@" > "$tmp/$out"
sh -n "$tmp/$out"
hash=$(sha256sum "$tmp/$out")
printf '%s *%s\n' "${hash%% *}" "$out" > "$tmp/SHA256SUMS"
if [ "$action" = --check ]; then
  cmp "$tmp/$out" "$out" && cmp "$tmp/SHA256SUMS" SHA256SUMS || {
    echo 'Generated files differ. Run sh build.sh' >&2
    exit 1
  }
else
  mv "$tmp/$out" "$out"
  mv "$tmp/SHA256SUMS" SHA256SUMS
fi
