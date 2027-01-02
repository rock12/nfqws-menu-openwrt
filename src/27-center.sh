
# Read-only version checks never invoke installers or source downloaded files.
update_note() {
  local log="$CACHE_DIR/updates.log" tmp
  tmp=$(mktemp "$CACHE_DIR/.log.XXXXXX") || return 1
  if [ -f "$log" ] && [ ! -L "$log" ]; then tail -n 79 "$log" > "$tmp"; fi
  printf '%s  %s\n' "$(date '+%Y-%m-%d %H:%M')" "$*" >> "$tmp" && mv -f "$tmp" "$log" || {
    rm -f "$tmp"; return 1
  }
}

normalize_menu_script() {
  local input="$1"
  sed 's/\r$//' "$input" > "$input.lf" && sh -n "$input.lf" 2>/dev/null &&
    grep -Eq '^SCRIPT_VERSION="[0-9][0-9A-Za-z._-]*"$' "$input.lf" &&
    mv -f "$input.lf" "$input"
}

inventory_file() {
  local file="$1" ref="$2" url="${3:-}" name sum="" cur="" color="" state="" source=""
  [ -f "$file" ] || return 0
  name=${file##*/}
  count=$((count+1))
  if [ "$mode" = fetch ]; then
    [ -n "$url" ] || return 0
    printf '  %s\n' "$name"
    if [ "$url" = manifest ]; then
      [ -s "$index" ] || { failed=$((failed+1)); return 0; }
      sum=$(awk -v path="strategies/blobs/$name" '{sub(/\r$/,"");f=$2;sub(/^\*/,"",f);if(f==path && length($1)==64 && $1~/^[0-9a-f]+$/){print $1;exit}}' "$index")
      [ -n "$sum" ] || { warn "В каталоге нет $name"; return 0; }
    elif download_file "$url" "$scratch" && [ -s "$scratch" ] &&
         ! head -c 512 "$scratch" | grep -Eiq '<html|<!doctype html'; then
      sum=$(file_sha256 "$scratch" || true)
    fi
    if [ -n "$sum" ] && printf '%s  %s\n' "$sum" "$file" >> "$next"; then
      matched=$((matched+1))
    else
      warn "Не получен эталон $name"
      failed=$((failed+1))
    fi
    return 0
  fi
  if [ "$url" = manifest ]; then ref=$BLOBS_SUMS_CACHE; fi
  if [ -n "$url" ] && [ -s "$refs" ] && [ ! "$ref" -nt "$refs" ]; then
    sum=$(awk -v path="$file" '$2==path {print $1;exit}' "$refs")
    [ -z "$sum" ] || source="снимок"
  fi
  if [ -z "$sum" ]; then
    if [ "$url" = manifest ]; then
      sum=$(blob_expected_sha256 "$name" 2>/dev/null || true)
    elif [ -n "$ref" ] && [ -f "$ref" ]; then sum=$(file_sha256 "$ref" || true); fi
    [ -z "$sum" ] || source="кэш"
  fi
  if [ ! -r "$file" ] || { [ ! -s "$file" ] && [ "${file##*.}" != txt ] && [ "${file##*.}" != list ]; }; then
    state='пуст или недоступен'; color=$RED; failed=$((failed+1))
  elif [ -z "$url" ]; then
    state='установлен'; color=$DIM; installed=$((installed+1))
  elif [ -z "$sum" ]; then
    state='нет эталона'; color=$YELLOW; missing=$((missing+1))
  else
    cur=$(file_sha256 "$file" || true)
    if [ -z "$cur" ]; then state='ошибка SHA-256'; color=$RED; failed=$((failed+1))
    elif [ "$cur" = "$sum" ]; then state='совпадает'; color=$GREEN; matched=$((matched+1))
    else state='отличается'; color=$YELLOW; changed=$((changed+1)); fi
  fi
  if [ "$heading" != "$section" ]; then printf '\n%s[%s]%s\n' "$CYAN" "$section" "$NC"; heading=$section; fi
  printf ' %s%s%s · %s\n' "$color" "$state" "$NC" "$name"
  if [ "$mode" = detail ]; then
    if [ -z "$cur" ]; then cur=$(file_sha256 "$file" 2>/dev/null || true); fi
    if [ "$url" = manifest ]; then url="$RAW_BASE/SHA256SUMS"; fi
    printf '   %s\n' "$file"
    [ -z "$url" ] || printf '   Источник · %s\n' "$url"
    [ -z "$sum" ] || printf '   %s SHA-256 · %s\n' "$source" "$sum"
    [ -z "$cur" ] || printf '   Файл SHA-256 · %s\n' "$cur"
  fi
}

update_inventory() {
  local mode="${1:-summary}" count=0 matched=0 missing=0 changed=0 installed=0 failed=0
  local v dir file key pair name url section heading="" zdir=/opt/zapret2
  local refs="$CACHE_DIR/inventory.sha256" next="$MENU_TMPDIR/inventory.next"
  local scratch="$MENU_TMPDIR/inventory.item" index="$MENU_TMPDIR/inventory.index"
  if [ "$mode" = fetch ]; then
    : > "$next" || return 1
    : > "$index" || return 1
    if [ -d /etc/nfqws ] || [ -d /etc/nfqws2 ]; then
      if ! download_file "$RAW_BASE/SHA256SUMS" "$index" ||
         ! grep -Eq '^[0-9a-f]{64}[[:space:]]+\*?strategies/blobs/' "$index"; then : > "$index"; fi
    fi
  else
    printf '%sИнвентаризация · локальная проверка%s\n' "$BOLD" "$NC"
    if [ -s "$refs" ]; then printf 'Снимок · %s\n' "$(date -r "$refs" '+%d.%m.%Y %H:%M' 2>/dev/null || echo '?')"; fi
  fi
  section="IPSET · zapret2"
  for pair in list-google.txt:zapret-hosts-google.txt list-general.txt:zapret-hosts-user.txt list-exclude.txt:zapret-hosts-user-exclude.txt ipset-exclude.txt:zapret-ip-exclude.txt ipset-service.txt:cust4.txt; do
    key=${pair%%:*}
    url="$FLOWSEAL_RAW/lists/$key"
    [ "$key" != ipset-service.txt ] || url="$FLOWSEAL_RAW/.service/$key"
    inventory_file "$zdir/ipset/${pair#*:}" "$CACHE_DIR/flowseal/$key" "$url"
  done
  for file in "$zdir/ipset/"*.txt; do
    case "${file##*/}" in zapret-hosts-google.txt|zapret-hosts-user.txt|zapret-hosts-user-exclude.txt|zapret-ip-exclude.txt|cust4.txt) continue ;; esac
    inventory_file "$file" ""
  done
  section="LUA · zapret2"
  for file in "$zdir/lua/"*.lua; do
    name=${file##*/}
    case "$name" in
      quic-upgrade.lua|wssize-compensate.lua|wssize-retry.lua|tls-watchdog.lua|yt-cdn-observe.lua)
        inventory_file "$file" "$CACHE_DIR/openwrt-lua/$name" "$OPENWRT_RAW_BASE/$name" ;;
      *) inventory_file "$file" "" ;;
    esac
  done
  section="BLOBS · zapret2"
  for file in "$zdir/files/fake/"*.bin; do
    name=${file##*/}
    case "$name" in
      tls_clienthello_custom.bin) inventory_file "$file" "" "$OPENWRT_RAW_BASE/$name" ;;
      *) inventory_file "$file" "" ;;
    esac
  done
  for v in 1 2; do
    section="IPSET · nfqws$v"
    dir=$(nfqws_lists_dir "$v")
    for key in ipset.list ipset_exclude.list google.list; do
      inventory_file "$dir/$key" "$CACHE_DIR/nfqws-lists/nfqws$v-$key" "$RAW_BASE/strategies/lists/$key"
    done
    section="BLOBS · nfqws$v"
    dir=$(nfqws_blobs_dir "$v")
    for file in "$dir/"*.bin; do inventory_file "$file" "" manifest; done
  done
  section="LUA · nfqws2"
  for file in /etc/nfqws2/lua/*.lua; do inventory_file "$file" ""; done
  section="BLOBS · nfqws1"
  for file in /etc/nfqws/blobs/*.bin; do inventory_file "$file" ""; done
  if [ "$mode" = fetch ]; then
    if [ "$matched" -eq 0 ] || [ "$failed" -ne 0 ]; then
      warn "Снимок не обновлён. Получено $matched, ошибок $failed. Прежние эталоны сохранены."
      return 1
    fi
    atomic_copy "$next" "$refs" 600 || { error "Снимок не сохранён."; return 1; }
    info "Получено эталонов — $matched. Рабочие файлы не менялись."
    return 0
  fi
  printf '\nФайлов проверено — %s\n' "$count"
  printf 'Совпадает %d · отличается %d · ошибок %d\n' "$matched" "$changed" "$failed"
  printf 'Нет эталона %d · только наличие %d\n' "$missing" "$installed"
  if [ "$missing" -gt 0 ]; then echo "Нажмите 1 для загрузки эталонов."; fi
  if [ "$installed" -gt 0 ]; then echo "Установлен — без известного эталона."; fi
  return 0
}

inventory_menu() {
  local mode=summary
  while :; do
    screen_clear
    update_inventory "$mode"
    echo " 1) Получить эталоны без установки"
    if [ "$mode" = summary ]; then echo " 2) Пути и контрольные суммы"; else echo " 2) Краткий вид"; fi
    echo " 0) Назад"
    read_menu "$LBL_PROMPT" || return 0
    case "$CHOICE" in
      1) update_inventory fetch; pause ;;
      2) if [ "$mode" = summary ]; then mode=detail; else mode=summary; fi ;;
      0|00|"") return 0 ;;
    esac
  done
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
    screen_clear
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
      if [ -n "$expected" ] && [ "$(file_sha256 "$file")" = "$expected" ] && normalize_menu_script "$file"; then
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
