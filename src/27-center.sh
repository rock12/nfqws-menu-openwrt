
# Read-only version checks never invoke installers or source downloaded files.
update_note() {
  local log="$CACHE_DIR/updates.log" tmp
  tmp=$(mktemp "$CACHE_DIR/.log.XXXXXX") || return 1
  if [ -f "$log" ] && [ ! -L "$log" ]; then tail -n 79 "$log" > "$tmp"; fi
  printf '%s  %s\n' "$(date '+%Y-%m-%d %H:%M')" "$*" >> "$tmp" && mv -f "$tmp" "$log" || {
    rm -f "$tmp"; return 1
  }
}

inventory_file() {
  local file="$1" reference="$2" sum="" state
  [ -f "$file" ] || return 0
  if [ "$reference" = hash ]; then sum="$3"
  elif [ -f "$reference" ]; then sum=$(file_sha256 "$reference" || true); fi
  if [ -z "$sum" ]; then state="нет эталона"
  elif [ "$(file_sha256 "$file")" = "$sum" ]; then state="совпадает"
  else state="отличается"; fi
  printf ' %s · %s\n' "$state" "$file"
  count=$((count+1))
}

update_inventory() {
  local count=0 v dir file key hash pair
  echo "Сравнение с последним локальным кэшем"
  for v in 1 2; do
    dir=$(nfqws_blobs_dir "$v")
    for file in "$dir/"*.bin; do
      [ -f "$file" ] || continue
      hash=$(awk -v n="${file##*/}" '{sub(/\r$/,"");f=$2;sub(/^\*/,"",f);if(f==n){print $1;exit}}' "$BLOBS_SUMS_CACHE" 2>/dev/null || true)
      inventory_file "$file" hash "$hash"
    done
    dir=$(nfqws_lists_dir "$v")
    for key in ipset.list ipset_exclude.list google.list; do
      inventory_file "$dir/$key" "$CACHE_DIR/nfqws-lists/nfqws$v-$key"
    done
  done
  for key in quic-upgrade.lua wssize-compensate.lua wssize-retry.lua tls-watchdog.lua yt-cdn-observe.lua; do
    inventory_file "/opt/zapret2/lua/$key" "$CACHE_DIR/openwrt-lua/$key"
  done
  for pair in list-google.txt:zapret-hosts-google.txt list-general.txt:zapret-hosts-user.txt list-exclude.txt:zapret-hosts-user-exclude.txt ipset-exclude.txt:zapret-ip-exclude.txt ipset-service.txt:cust4.txt; do
    inventory_file "/opt/zapret2/ipset/${pair#*:}" "$CACHE_DIR/flowseal/${pair%%:*}"
  done
  echo "Файлов проверено — $count"
}

update_step() {
  local section="$1"
  shift
  if "$@"; then
    update_note "$section · OK" || warn "Журнал недоступен."
  else
    update_note "$section · ошибка" || true
    warn "$section — ошибка обновления."
    return 1
  fi
}

update_options() {
  local key label flag choice i
  while :; do
    echo "Состав ручной и ежедневной синхронизации"
    i=0
    for key in catalog flow lists lua blobs z2 nfqws-keenetic nfqws2-keenetic nfqws-keenetic-web; do
      i=$((i+1))
      case "$key" in
        catalog) label="Кэш стратегий nfqws" ;;
        flow) label="Списки Flowseal для zapret2" ;;
        lists) label="Списки nfqws и IPSet" ;;
        lua) label="Lua для zapret2" ;;
        blobs) label="Blobs nfqws" ;;
        z2) label="Скачать релиз zapret2 + LuCI" ;;
        *) label="$key" ;;
      esac
      flag=ON
      [ ! -f "$MENU_DIR/skip-$key" ] || flag=OFF
      printf ' %d) [%s] %s\n' "$i" "$flag" "$label"
    done
    echo "Пакеты 7–9 устанавливаются только при включённом 25 → 6."
    echo "Меню и zapret2 устанавливаются вручную."
    read_menu "Переключить пункт (0 — назад): " || return 0
    case "$CHOICE" in
      0|00|"") return 0 ;;
      [1-9]) choice=$CHOICE ;;
      *) continue ;;
    esac
    set -- catalog flow lists lua blobs z2 nfqws-keenetic nfqws2-keenetic nfqws-keenetic-web
    shift $((choice-1))
    key=$1
    if [ -f "$MENU_DIR/skip-$key" ]; then
      rm -f "$MENU_DIR/skip-$key" || { error "Ошибка записи"; continue; }
      update_note "$key · ON"
    else
      touch "$MENU_DIR/skip-$key" || { error "Ошибка записи"; continue; }
      update_note "$key · OFF"
    fi
  done
}

update_versions() {
  local file="$MENU_TMPDIR/release.check" sums="$MENU_TMPDIR/release.sha" expected latest tag
  local p current candidate rc=0 feed_ok=0 rows="$MENU_TMPDIR/feed.check"
  printf 'Проверка %s · %s\n' "$(date '+%d.%m.%Y %H:%M')" "$PKG_MGR"
  echo "Компонент · установлено → источник"
  latest="?"
  if [ "$SELF_UPDATE_URL" = "$OPENWRT_RAW_BASE/nfqws-menu.sh" ]; then
    if download_file "$SELF_UPDATE_URL?t=$(date +%s)" "$file" &&
       download_file "$OPENWRT_RAW_BASE/SHA256SUMS?t=$(date +%s)" "$sums"; then
      expected=$(awk '{sub(/\r$/,"");f=$2;sub(/^\*/,"",f);if(f=="nfqws-menu.sh"){print $1;exit}}' "$sums")
      if [ -n "$expected" ] && [ "$(file_sha256 "$file")" = "$expected" ] && sh -n "$file" 2>/dev/null; then
        latest=$(sed -n 's/^SCRIPT_VERSION="\([0-9][0-9A-Za-z._-]*\)"$/\1/p' "$file" | head -1)
      fi
    fi
    case "$latest" in ''|'?') rc=1; latest="?" ;; esac
  else
    latest="свой URL · вручную"
  fi
  printf 'Меню · %s → %s\n' "$SCRIPT_VERSION" "$latest"
  tag=""
  if command -v jsonfilter >/dev/null 2>&1 &&
     download_file https://api.github.com/repos/Dushnilin/zapret2-openwrt/releases/latest "$file"; then
    tag=$(jsonfilter -i "$file" -e '@.tag_name' 2>/dev/null | grep -E '^v[0-9]+(\.[0-9]+){2,3}$' | head -1)
  fi
  [ -n "$tag" ] || rc=1
  for p in zapret2 luci-app-zapret2; do
    current=$(pkg_version "$p" 2>/dev/null || true)
    printf '%s · %s → релиз %s\n' "$p" "${current:-—}" "${tag:-?}"
  done
  echo "NFQWS · локальный индекс пакетов"
  case "$PKG_MGR" in
    apk) apk list --upgradable > "$rows" 2>/dev/null && feed_ok=1 ;;
    opkg) opkg list-upgradable > "$rows" 2>/dev/null && feed_ok=1 ;;
  esac
  if [ "$feed_ok" != 1 ]; then echo "Индекс недоступен"; rc=1; fi
  for p in nfqws-keenetic nfqws2-keenetic nfqws-keenetic-web; do
    current=$(pkg_version "$p" 2>/dev/null || true)
    [ -n "$current" ] || continue
    candidate="?"
    if [ "$feed_ok" = 1 ]; then
      candidate=$(awk -v p="$p" '$1==p && $2=="-" {print $NF;exit}
        index($1,p "-")==1 && substr($1,length(p)+2,1)~/[0-9]/ {print substr($1,length(p)+2);exit}' "$rows")
    fi
    printf '%s · %s → %s\n' "$p" "$current" "${candidate:-нет в списке обновлений}"
  done
  return "$rc"
}

update_scan() {
  local report="$MENU_TMPDIR/versions" rc=0
  [ ! -f "$MENU_DIR/self_update_url" ] || SELF_UPDATE_URL=$(tr -d '\r\n' < "$MENU_DIR/self_update_url")
  info "Проверка версий без установки…"
  update_versions > "$report" || rc=1
  cat "$report"
  atomic_copy "$report" "$CACHE_DIR/versions" 600 || return 1
  if [ "$rc" = 0 ]; then update_note "Версии · OK"
  else update_note "Версии · неполные данные"; warn "Знак ? означает недоступные данные."; fi
  return "$rc"
}

update_panel() {
  local tag="" time=""
  printf '\n%sЦентр обновлений · %s · %s%s\n' "$BOLD" "$SCRIPT_VERSION" "$PKG_MGR" "$NC"
  if [ -s "$CACHE_DIR/versions" ]; then cat "$CACHE_DIR/versions"
  else echo "Версии ещё не проверялись · пункт 7"; fi
  if [ -s "$CACHE_DIR/z2-next/version" ]; then
    tag=$(head -1 "$CACHE_DIR/z2-next/version")
    printf 'В кэше zapret2 %s · установка через 5\n' "$tag"
  fi
  if [ -s "$CACHE_DIR/last-sync" ]; then
    time=$(head -1 "$CACHE_DIR/last-sync")
    echo "Последняя успешная синхронизация · $time"
  fi
}
