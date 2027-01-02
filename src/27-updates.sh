
# ---------------------------------------------------------------------------
# 99. Обновление (информация / проверка)
# ---------------------------------------------------------------------------
# Only refresh data. Never execute an upstream installer or replace the active strategy in cron.
sync_catalog() {
  local index="$MENU_TMPDIR/catalog" sums="$MENU_TMPDIR/blob-index" v f name digest rc=0
  download_file "$RAW_BASE/SHA256SUMS" "$index" || return 1
  awk 'length($1)==64 && $1 ~ /^[a-f0-9]+$/ {
    sub(/\r$/,""); f=$2; sub(/^\*/,"",f)
    if (f ~ /^strategies\/nfqws1\/[A-Za-z0-9_.-]+\.conf$/) a++
    if (f ~ /^strategies\/nfqws2\/[A-Za-z0-9_.-]+\.conf$/) b++
    if (f ~ /^strategies\/blobs\/[A-Za-z0-9_.-]+\.bin$/) {
      sub(/^strategies\/blobs\//,"",f); print $1 "  " f; c++
    }
  } END {if (!a || !b || !c) exit 1}' "$index" > "$sums" || return 1
  for v in 1 2; do
    [ ! -f "$MENU_DIR/skip-catalog" ] || break
    for f in "$STRAT_CACHE_DIR/nfqws$v/"*.conf; do
      [ -f "$f" ] || continue
      name=${f##*/}
      digest=$(awk -v path="strategies/nfqws$v/$name" '{sub(/\r$/,""); f=$2; sub(/^\*/,"",f); if (f==path) {print $1; exit}}' "$index")
      [ -n "$digest" ] || { warn "Больше нет в каталоге: $name"; continue; }
      [ "$(file_sha256 "$f")" != "$digest" ] || continue
      local prior
      prior=$(awk -v path="strategies/nfqws$v/$name" '{sub(/\r$/,""); f=$2; sub(/^\*/,"",f); if (f==path) {print $1; exit}}' "$REPO_SHA256SUMS_CACHE" 2>/dev/null || true)
      if [ -z "$prior" ] || [ "$(file_sha256 "$f")" != "$prior" ]; then
        warn "Локальный профиль сохранён: $name"; continue
      fi
      ( REPO_SHA256SUMS_CACHE="$index"; load_strategy "$v" "$name" "$MENU_TMPDIR/candidate" ) &&
        [ "$(file_sha256 "$f")" = "$digest" ] || rc=1
    done
  done
  [ "$rc" = 0 ] || return 1
  atomic_copy "$sums" "$BLOBS_SUMS_CACHE" 600 && atomic_copy "$index" "$REPO_SHA256SUMS_CACHE" 600
}

sync_flow_lists() {
  local name next="$MENU_TMPDIR/list.next" cache dst old new pair url rc=0
  mkdir -p "$CACHE_DIR/flowseal" || return 1
  for pair in list-google.txt:zapret-hosts-google.txt list-general.txt:zapret-hosts-user.txt list-exclude.txt:zapret-hosts-user-exclude.txt ipset-exclude.txt:zapret-ip-exclude.txt .service/ipset-service.txt:cust4.txt; do
    name=${pair%%:*}
    dst="/opt/zapret2/ipset/${pair#*:}"
    cache="$CACHE_DIR/flowseal/${name##*/}"
    case "$name" in
      .service/*) url="$FLOWSEAL_RAW/$name" ;;
      *)          url="$FLOWSEAL_RAW/lists/$name" ;;
    esac
    if ! download_file "$url" "$next" ||
       ! awk 'length>512 || /[^a-zA-Z0-9._:^*\/-]/ {exit 1} /[a-zA-Z0-9]/ {n++} END {if (!n) exit 1}' "$next"; then
      warn "Не прошёл проверку $name"; rc=1; continue
    fi
    old=$(file_sha256 "$cache" 2>/dev/null || true)
    new=$(file_sha256 "$next")
    [ -n "$new" ] || return 1
    [ "$new" != "$old" ] || continue
    if [ -n "$old" ] && [ -f "$dst" ] && [ "$(file_sha256 "$dst")" = "$old" ]; then
      backup_file "$dst" && atomic_copy "$next" "$dst" 644 || { rc=1; continue; }
      info "Обновлён $dst. Применится при следующем перезапуске."
    else
      info "$name сохранён только в кэше. Локальный список не изменён."
    fi
    atomic_copy "$next" "$cache" 600 || rc=1
  done
  return "$rc"
}

# Fetch only a matching OpenWrt release, never Entware packages or a whole system upgrade.
stage_z2_release() {
  local json="$MENU_TMPDIR/z2.json" arch ext tag file digest dir current have idx
  command -v jsonfilter >/dev/null 2>&1 || { warn "Для проверки релиза zapret2 нужен jsonfilter."; return 1; }
  case "$PKG_MGR" in apk) ext=apk ;; opkg) ext=ipk ;; *) return 1 ;; esac
  arch=$(_zapret2_owrt_arch)
  _safe_filename "$arch" >/dev/null || return 1
  download_file "https://api.github.com/repos/Dushnilin/zapret2-openwrt/releases/latest" "$json" || return 1
  tag=$(jsonfilter -i "$json" -e '@.tag_name')
  printf '%s\n' "$tag" | grep -Eq '^v[0-9]+(\.[0-9]+){2,3}$' || return 1
  current=$(pkg_version zapret2)
  current=${current%%-*}
  printf '%s\n' "zapret2: ${current:-?} → $tag ($arch, $ext)"
  [ -n "$current" ] || return 1
  if [ "$current" = "${tag#v}" ]; then rm -f "$CACHE_DIR/z2-next/version"; return 0; fi
  awk -v a="$current" -v b="${tag#v}" 'BEGIN {
    if (a !~ /^[0-9.]+$/) exit 1
    split(a,x,"[.]"); split(b,y,"[.]")
    for(i=1;i<=4;i++) if (x[i]+0!=y[i]+0) exit !(y[i]+0>x[i]+0)
    exit 1
  }' || { rm -f "$CACHE_DIR/z2-next/version"; return 0; }
  dir="$CACHE_DIR/z2-next"
  mkdir -p "$dir" || return 1
  : > "$MENU_TMPDIR/z2.next" || return 1
  rm -f "$dir/version"
  for file in "zapret2_$arch.$ext" "luci-app-zapret2.$ext"; do
    idx=$(jsonfilter -i "$json" -e '@.assets[*].name' | awk -v file="$file" '$0==file {print NR-1; exit}')
    case "$idx" in ''|*[!0-9]*) warn "Нет файла $file"; return 1 ;; esac
    digest=$(jsonfilter -i "$json" -e "@.assets[$idx].digest")
    digest=${digest#sha256:}
    printf '%s\n' "$digest" | grep -Eq '^[0-9a-f]{64}$' || { warn "Нет SHA256 для $file"; return 1; }
    have=$(file_sha256 "$dir/$file" 2>/dev/null || true)
    if [ "$have" != "$digest" ]; then
      download_file "https://github.com/Dushnilin/zapret2-openwrt/releases/download/$tag/$file" "$MENU_TMPDIR/package" &&
        [ "$(file_sha256 "$MENU_TMPDIR/package")" = "$digest" ] &&
        atomic_copy "$MENU_TMPDIR/package" "$dir/$file" 600 || return 1
    fi
    printf '%s  %s\n' "$digest" "$file" >> "$MENU_TMPDIR/z2.next" || return 1
  done
  atomic_copy "$MENU_TMPDIR/z2.next" "$dir/SHA256SUMS" 600 || return 1
  printf '%s\n' "$tag" > "$dir/version"
  info "Загружен $tag. Для установки используйте 99 → 5."
}

install_staged_z2() {
  local dir="$CACHE_DIR/z2-next" tag ext base ui
  pkg_is_installed zapret2 || { warn "Для первой установки используйте 2 → 1."; return 1; }
  [ -s "$dir/version" ] || { warn "Нет подготовленного обновления."; return 1; }
  [ ! -d /tmp/nfqws-upstream.lock ] || { warn "Дождитесь окончания синхронизации."; return 1; }
  tag=$(cat "$dir/version")
  case "$PKG_MGR" in apk) ext=apk ;; opkg) ext=ipk ;; *) return 1 ;; esac
  base="zapret2_$(_zapret2_owrt_arch).$ext"
  ui="luci-app-zapret2.$ext"
  [ -s "$dir/$base" ] && [ -s "$dir/$ui" ] &&
    grep -Fqx "$(file_sha256 "$dir/$base")  $base" "$dir/SHA256SUMS" &&
    grep -Fqx "$(file_sha256 "$dir/$ui")  $ui" "$dir/SHA256SUMS" || { error "Суммы или архитектура не совпадают."; return 1; }
  set -- "$dir/$base"
  if pkg_is_installed luci-app-zapret2; then set -- "$@" "$dir/$ui"; fi
  if [ "$PKG_MGR" = apk ]; then
    apk verify "$@" || { error "Для новой версии нужна доверенная подпись APK."; return 1; }
  fi
  confirm_no "Обновить zapret2 до $tag из релиза Dushnilin после бэкапа?" || return 0
  menu_backup_all && pkg_update || return 1
  if [ "$PKG_MGR" = apk ]; then
    apk add "$@" || return 1
  else
    opkg_wait && opkg install "$@" || return 1
  fi
  rm -f "$dir/version"
  rm -f "$CACHE_DIR/versions"
  update_note "zapret2 · установлен $tag"
  info "Проверьте конфигурацию после обновления $tag."
}
upgrade_openwrt_feeds() {
  local p names="" available="$MENU_TMPDIR/available"
  for p in nfqws-keenetic nfqws2-keenetic nfqws-keenetic-web; do
    if [ ! -f "$MENU_DIR/skip-$p" ] && pkg_is_installed "$p"; then names="$names $p"; fi
  done
  [ -n "$names" ] || return 0
  pkg_update || return 1
  case "$PKG_MGR" in
    opkg) opkg_wait && opkg list-upgradable > "$available" || return 1 ;;
    apk) apk list --upgradable > "$available" || return 1 ;;
    *) return 1 ;;
  esac
  set --
  for p in $names; do
    if awk -v p="$p" '$1==p || (index($1,p "-")==1 && substr($1,length(p)+2,1) ~ /[0-9]/) {found=1} END {exit !found}' "$available"; then
      set -- "$@" "$p"
    fi
  done
  [ "$#" -gt 0 ] || return 0
  menu_backup_all || return 1
  case "$PKG_MGR" in
    opkg) opkg_wait && opkg upgrade "$@" || return 1 ;;
    apk) apk add --upgrade "$@" || return 1 ;;
  esac
  rm -f "$CACHE_DIR/versions"
  update_note "Пакеты · $*"
}
update_asset() {
  local dst="$1" cache="$2" url="$3" tmp="$MENU_TMPDIR/asset.next" old cur new
  [ -f "$dst" ] || return 0
  [ ! -L "$dst" ] || { warn "Ссылка пропущена: $dst"; return 0; }
  old=$(file_sha256 "$cache" 2>/dev/null || true)
  cur=$(file_sha256 "$dst") && [ -n "$cur" ] || return 1
  if [ -n "$old" ] && [ "$cur" != "$old" ]; then
    warn "Сохранён локальный файл: $dst"
    return 0
  fi
  if ! download_file "$url" "$tmp" || [ ! -s "$tmp" ] || grep -Eiq '<html|<!doctype html' "$tmp"; then
    warn "Не удалось получить $dst"; return 1
  fi
  new=$(file_sha256 "$tmp") && [ -n "$new" ] || return 1
  if [ -n "$old" ] && [ "$cur" != "$new" ]; then
    backup_file "$dst" && atomic_copy "$tmp" "$dst" 644 || return 1
    info "Обновлён $dst"
    update_note "Обновлён $dst" || true
  fi
  [ "$old" = "$new" ] || atomic_copy "$tmp" "$cache" 600
}

_sync_extra_assets() {
  local v bdir ldir f bname exp cur tmp="$MENU_TMPDIR/blob.next" lst cache old rc=0 group="${1:-all}"
  for v in 1 2; do
    bdir=$(nfqws_blobs_dir "$v")
    if [ "$group" != lists ] && [ "$group" != lua ] && [ -d "$bdir" ] && [ -s "$BLOBS_SUMS_CACHE" ]; then
      mkdir -p "$CACHE_DIR/blob-state" || return 1
      for f in "$bdir/"*.bin; do
        [ -f "$f" ] && [ ! -L "$f" ] || continue
        bname=${f##*/}
        exp=$(awk -v n="$bname" '{sub(/\r$/,""); f=$2; sub(/^\*/,"",f); if (f==n) {print $1; exit}}' "$BLOBS_SUMS_CACHE")
        [ -n "$exp" ] || continue
        cur=$(file_sha256 "$f") && [ -n "$cur" ] || { rc=1; continue; }
        cache="$CACHE_DIR/blob-state/$v-$bname"
        old=""
        if [ -s "$cache" ]; then old=$(head -1 "$cache"); fi
        if [ "$cur" != "$exp" ]; then
          if [ "$cur" != "$old" ]; then warn "Сохранён локальный blob: $bname"; continue; fi
          if ! download_file "$RAW_BASE/strategies/blobs/$bname" "$tmp" ||
             [ "$(file_sha256 "$tmp")" != "$exp" ] ||
             ! backup_file "$f" || ! atomic_copy "$tmp" "$f" 644; then
            warn "Не удалось обновить $bname"; rc=1; continue
          fi
          update_note "Обновлён blob nfqws$v · $bname" || true
        fi
        if [ "$old" != "$exp" ]; then
          printf '%s\n' "$exp" > "$tmp" && atomic_copy "$tmp" "$cache" 600 || rc=1
        fi
      done
    fi
    ldir=$(nfqws_lists_dir "$v")
    if [ "$group" != blobs ] && [ "$group" != lua ] && [ -d "$ldir" ]; then
      mkdir -p "$CACHE_DIR/nfqws-lists" || return 1
      for lst in ipset.list ipset_exclude.list google.list; do
        update_asset "$ldir/$lst" "$CACHE_DIR/nfqws-lists/nfqws$v-$lst" "$RAW_BASE/strategies/lists/$lst" || rc=1
      done
    fi
  done
  if [ "$group" != blobs ] && [ "$group" != lists ] && [ -d /opt/zapret2/lua ]; then
    mkdir -p "$CACHE_DIR/openwrt-lua" || return 1
    for lst in quic-upgrade.lua wssize-compensate.lua wssize-retry.lua tls-watchdog.lua yt-cdn-observe.lua; do
      update_asset "/opt/zapret2/lua/$lst" "$CACHE_DIR/openwrt-lua/$lst" "$OPENWRT_RAW_BASE/$lst" || rc=1
    done
  fi
  return "$rc"
}

sync_upstreams() (
  lock=/tmp/nfqws-upstream.lock rc=0
  mkdir "$lock" 2>/dev/null || { warn "Синхронизация уже запущена."; exit 1; }
  trap 'rmdir "$lock" 2>/dev/null || true' EXIT
  [ ! -d /tmp/nfqws-restore.lock ] || { error "Выполняется восстановление."; exit 1; }
  trap 'exit 1' INT TERM HUP
  [ "$(overlay_free_kb)" -ge 2048 ] || { error "Недостаточно места в overlay."; exit 1; }
  catalog_ok=1 group="" any=0
  if [ ! -f "$MENU_DIR/skip-catalog" ] || [ ! -f "$MENU_DIR/skip-blobs" ]; then
    any=1
    update_step "Каталог SHA-256" sync_catalog || { catalog_ok=0; rc=1; }
  fi
  if [ ! -f "$MENU_DIR/skip-flow" ] && [ -d /opt/zapret2/ipset ]; then
    any=1; update_step Flowseal sync_flow_lists || rc=1
  fi
  for group in blobs lists lua; do
    [ ! -f "$MENU_DIR/skip-$group" ] || continue
    if [ "$group" = blobs ] && [ "$catalog_ok" = 0 ]; then continue; fi
    any=1
    update_step "$group" _sync_extra_assets "$group" || rc=1
  done
  if [ ! -f "$MENU_DIR/skip-z2" ] && pkg_is_installed zapret2; then
    any=1; update_step "zapret2 + LuCI" stage_z2_release || rc=1
  fi
  if [ -f "$MENU_DIR/auto-feeds" ]; then
    any=1; update_step "NFQWS · $PKG_MGR" upgrade_openwrt_feeds || rc=1
  fi
  if [ "$any" = 0 ]; then warn "Нет включённых источников."; exit 1; fi
  if [ "$rc" = 0 ]; then
    date > "$MENU_TMPDIR/last-sync" && atomic_copy "$MENU_TMPDIR/last-sync" "$CACHE_DIR/last-sync" 600 || rc=1
  fi
  if [ "$rc" = 0 ]; then info "Синхронизация завершена."; fi
  exit "$rc"
)

sync_schedule() {
  local cron=/etc/crontabs/root out="$MENU_TMPDIR/root.cron" marker="# nfqws-menu-upstream" self
  self=$(_resolve_self_path)
  case "$self" in /etc/*|/root/*|/usr/*) ;; *) error "Установите меню в постоянную память."; return 1 ;; esac
  case "$self" in *[!A-Za-z0-9_./-]*) return 1 ;; esac
  [ -x /etc/init.d/cron ] || { error "Нет службы cron."; return 1; }
  mkdir -p /etc/crontabs || return 1
  if [ -f "$cron" ]; then
    atomic_copy "$cron" "$MENU_DIR/cron-before-sync.bak" 600 || return 1
    awk '!/ # nfqws-menu-upstream$/' "$cron" > "$out" || return 1
  else
    : > "$out"
  fi
  if ! grep -q ' # nfqws-menu-upstream$' "$cron" 2>/dev/null; then
    confirm_no "Ежедневно в 04:17 обновлять каталог, кэш и неизменённые списки Flowseal (пакеты по настройке 6)?" || return 0
    echo "17 4 * * * /bin/sh $self sync 2>&1 | logger -t nfqws-sync $marker" >> "$out"
    /etc/init.d/cron enable || return 1
  fi
  atomic_copy "$out" "$cron" 600 && /etc/init.d/cron restart
}
menu_update_self() {
  local url_file="${MENU_DIR}/self_update_url" self_path tmp_self
  [ -f "$url_file" ] && SELF_UPDATE_URL=$(tr -d ' \t\r\n' < "$url_file" 2>/dev/null)
  while :; do
    echo
    update_panel
    echo "  1) Очистить кэш"
    echo "  2) Обновить меню"
    echo "  3) Синхронизировать выбранные источники"
    if grep -q ' # nfqws-menu-upstream$' /etc/crontabs/root 2>/dev/null; then
      echo "  4) Ежедневно в 04:17 · ON"
    else
      echo "  4) Ежедневно в 04:17 · OFF"
    fi
    echo "  5) Установить скачанный zapret2 / LuCI"
    if [ -f "$MENU_DIR/auto-feeds" ]; then echo "  6) Автоустановка пакетов NFQWS · ON"; else echo "  6) Автоустановка пакетов NFQWS · OFF"; fi
    echo "  7) Проверить версии без установки"
    echo "  8) Настроить источники"
    echo "  9) Журнал обновлений"
    echo " 10) Сравнить Lua, blobs и списки с кэшем"
    echo "  0) ${LBL_BACK}"
    read_menu "${LBL_PROMPT}" || return 0
    case "$CHOICE" in
      7) update_scan; pause ;;
      8) update_options ;;
      9) if [ -s "$CACHE_DIR/updates.log" ]; then cat "$CACHE_DIR/updates.log"; else info "Журнал пока пуст."; fi; pause ;;
      10) update_inventory; pause ;;
      6)
        if [ -f "$MENU_DIR/auto-feeds" ]; then
          rm -f "$MENU_DIR/auto-feeds"
        elif confirm_no "Обновлять установленные NFQWS и Web через $PKG_MGR при синхронизации? Возможен перезапуск служб. Откат пакетов вручную."; then
          touch "$MENU_DIR/auto-feeds" || error "Настройка не сохранена."
        fi
        ;;
      3) sync_upstreams || warn "Не все источники обновлены."; pause ;;
      5) install_staged_z2 || error "Обновление zapret2 не выполнено."; pause ;;
      4) sync_schedule || error "Ошибка настройки cron."; pause ;;
      1)
        rm -f "$REPO_SHA256SUMS_CACHE" "$BLOBS_SUMS_CACHE" 2>/dev/null || true
        if [ -d "$STRAT_CACHE_DIR" ] && confirm_yes "Очистить также оффлайн-кэш стратегий (${STRAT_CACHE_DIR})?"; then
          rm -rf "${STRAT_CACHE_DIR:?}/"* 2>/dev/null || true
          info "Кэш SHA256SUMS и стратегий очищен."
        else
          info "Кэш SHA256SUMS очищен."
        fi
        pause
        ;;
      2)
        if [ -z "$SELF_UPDATE_URL" ]; then
          read_menu "Введите raw-URL скрипта nfqws-menu.sh: " || return 0
          [ -z "$CHOICE" ] && continue
          SELF_UPDATE_URL="$CHOICE"
          printf '%s\n' "$SELF_UPDATE_URL" > "$url_file"
        fi
        self_path=$(_resolve_self_path)
        if [ -z "$self_path" ] || [ ! -f "$self_path" ]; then
          error "Не удалось определить путь к текущему скрипту."
          pause
          continue
        fi
        tmp_self="${MENU_TMPDIR}/nfqws-menu.new.sh"
        local upd_url="$SELF_UPDATE_URL"
        case "$upd_url" in
          *\?*) upd_url="${upd_url}&t=$(date +%s)" ;;
          *)    upd_url="${upd_url}?t=$(date +%s)" ;;
        esac
        info "Скачивание ${SELF_UPDATE_URL}..."
        if ! download_file "$upd_url" "$tmp_self"; then
          error "Не удалось скачать обновление."
          pause
          continue
        fi
        tr -d '\r' < "$tmp_self" > "${tmp_self}.lf" && mv -f "${tmp_self}.lf" "$tmp_self"
        if ! sh -n "$tmp_self" 2>/dev/null || ! grep -q 'SCRIPT_VERSION=' "$tmp_self" 2>/dev/null; then
          error "Скачанный файл не прошёл проверку синтаксиса/целостности!"
          pause
          continue
        fi
        if [ "$SELF_UPDATE_URL" = "$OPENWRT_RAW_BASE/nfqws-menu.sh" ]; then
          local sums="$MENU_TMPDIR/menu.sums" expected
          download_file "${OPENWRT_RAW_BASE}/SHA256SUMS?t=$(date +%s)" "$sums" || { error "Нет манифеста обновления."; pause; continue; }
          expected=$(awk '{sub(/\r$/,""); f=$2; sub(/^\*/,"",f); if (f=="nfqws-menu.sh") {print $1; exit}}' "$sums")
          [ -n "$expected" ] && [ "$(file_sha256 "$tmp_self")" = "$expected" ] || { error "SHA256 не совпадает."; pause; continue; }
        else
          confirm_no "Пользовательский URL без проверки SHA256. Продолжить?" || continue
        fi
        if ! backup_file "$self_path" || ! atomic_copy "$tmp_self" "$self_path" 755; then
          error "Не удалось записать обновление в ${self_path} (проверьте свободное место)."
          pause
          continue
        fi

        rm -f "$CACHE_DIR/versions"
        update_note "Меню · обновлено с $SCRIPT_VERSION"
        info "Скрипт обновлён."
        if [ "${CLI_MODE:-0}" -eq 1 ]; then
          _cleanup_tmpdir
          return 0
        fi
        info "Перезапуск..."
        _cleanup_tmpdir
        exec sh "$self_path"
        ;;
      0|00|"") return 0 ;;
      *) warn "Неверный выбор."; pause ;;
    esac
  done
}
