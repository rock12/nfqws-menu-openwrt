#!/usr/bin/env bash
set -eu
d=$(mktemp -d)
trap 'rm -rf "$d"' EXIT
failed=0
while read -r repo kind expected; do
  url="https://api.github.com/repos/$repo/$kind"
  if ! curl --retry 2 -fsSL "$url" -o "$d/data"; then
    echo "- $repo недоступен"
    failed=1
    continue
  fi
  actual=$(jq -r '.tag_name // .sha // "unknown"' "$d/data")
  echo "- $repo — $actual (проверено с $expected)"
  if [[ "$expected" != "$actual" ]]; then failed=1; fi
  if [[ "$repo" == Dushnilin/* ]]; then
    jq -r '.assets[] | [.digest, .name] | join(" ")' "$d/data" | sed 's/^sha256://' | sort > "$d/assets"
    sed -n '/^Z2_SUMS$/q; /^[0-9a-f]\{64\} /p' nfqws-menu.sh | sort > "$d/pins"
    diff -u "$d/pins" "$d/assets" || failed=1
  fi
done < upstreams.txt
for pkg in nfqws-keenetic nfqws2-keenetic nfqws-keenetic-web; do
  for file in "$pkg.pub" "$pkg.pem" Packages.gz packages.adb; do
    if ! curl --retry 2 -fsSL "https://nfqws.github.io/$pkg/openwrt/$file" -o "$d/file" || [[ ! -s "$d/file" ]]; then
      echo "- Недоступен $pkg/$file"
      failed=1
      continue
    fi
    case "$file" in
      *.pem|*.pub)
        sha=$(sha256sum "$d/file" | cut -d' ' -f1)
        grep -Fq "$file) sum=$sha " nfqws-menu.sh || { echo "- Изменился $file"; failed=1; } ;;
    esac
  done
done
exit "$failed"
