
# ---------------------------------------------------------------------------
# 99. Обновление (информация / проверка)
# ---------------------------------------------------------------------------
# Only refresh data. Never execute an upstream installer or replace the active strategy in cron.
sync_catalog() {
  local index="$MENU_TMPDIR/catalog" sums="$MENU_TMPDIR/blob-index" v f name digest rc=0
  download_file "$RAW_BASE/SHA256SUMS" "$index" || return 1
  awk 'length($1)==64 && $1 ~ /^[a-f0-9]+$/ {
    if ($2 ~ /^strategies\/nfqws1\/[A-Za-z0-9_.-]+\.conf$/) a++
    if ($2 ~ /^strategies\/nfqws2\/[A-Za-z0-9_.-]+\.conf$/) b++
    if ($2 ~ /^strategies\/blobs\/[A-Za-z0-9_.-]+\.bin$/) {
      sub(/^strategies\/blobs\//,"",$2); print $1 "  " $2; c++
    }
  } END {if (!a || !b || !c) exit 1}' "$index" > "$sums" || return 1
  for v in 1 2; do
    for f in "$STRAT_CACHE_DIR/nfqws$v/"*.conf; do
      [ -f "$f" ] || continue
      name=${f##*/}
      digest=$(awk -v path="strategies/nfqws$v/$name" '$2==path {print $1; exit}' "$index")
      [ -n "$digest" ] || { warn "Больше нет в каталоге: $name"; continue; }
      [ "$(file_sha256 "$f")" != "$digest" ] || continue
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
  }' || return 0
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
  info "Проверьте конфигурацию после обновления $tag."
}
upgrade_openwrt_feeds() {
  local p names="" available="$MENU_TMPDIR/available"
  for p in nfqws-keenetic nfqws2-keenetic nfqws-keenetic-web; do
    if pkg_is_installed "$p"; then names="$names $p"; fi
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
    opkg) opkg_wait && opkg upgrade "$@" ;;
    apk) apk add --upgrade "$@" ;;
  esac
}
_sync_extra_assets() {
  local v bdir ldir f bname exp cur tmp="$MENU_TMPDIR/asset.next" lst cache old new rc=0
  for v in 1 2; do
    bdir=$(nfqws_blobs_dir "$v")
    if [ -d "$bdir" ] && [ -s "$BLOBS_SUMS_CACHE" ]; then
      for f in "$bdir/"*.bin; do
        [ -f "$f" ] || continue
        bname=${f##*/}
        exp=$(awk -v n="$bname" '$2==n {print $1; exit}' "$BLOBS_SUMS_CACHE" 2>/dev/null || true)
        [ -n "$exp" ] || continue
        cur=$(file_sha256 "$f" 2>/dev/null || true)
        [ "$cur" != "$exp" ] || continue
        if download_file "${RAW_BASE}/strategies/blobs/${bname}" "$tmp" &&
           [ "$(file_sha256 "$tmp" 2>/dev/null || true)" = "$exp" ] &&
           backup_file "$f" && atomic_copy "$tmp" "$f" 644; then
          info "Обновлён blob nfqws${v}: ${bname}"
        else
          warn "Не удалось обновить blob ${bname}"; rc=1
        fi
      done
    fi
    ldir=$(nfqws_lists_dir "$v")
    if [ -d "$ldir" ]; then
      mkdir -p "$CACHE_DIR/nfqws-lists" 2>/dev/null || true
      for lst in ipset.list ipset_exclude.list google.list; do
        [ -f "$ldir/$lst" ] || continue
        cache="$CACHE_DIR/nfqws-lists/nfqws${v}-${lst}"
        old=$(file_sha256 "$cache" 2>/dev/null || true)
        [ -z "$old" ] || [ "$(file_sha256 "$ldir/$lst" 2>/dev/null || true)" = "$old" ] || continue
        if download_file "${RAW_BASE}/strategies/lists/${lst}" "$tmp" && [ -s "$tmp" ] && ! grep -qi '<html' "$tmp" 2>/dev/null; then
          new=$(file_sha256 "$tmp" 2>/dev/null || true)
          if [ -n "$old" ] && [ -n "$new" ] && [ "$new" != "$(file_sha256 "$ldir/$lst" 2>/dev/null || rc=1)" ]; then
            backup_file "$ldir/$lst" && atomic_copy "$tmp" "$ldir/$lst" 644 && info "Обновлён список nfqws${v}: ${lst}" || { rc=1; continue; }
          fi
          atomic_copy "$tmp" "$cache" 600 || true
        fi
      done
    fi
  done
  if [ -d /opt/zapret2/lua ]; then
    mkdir -p "$CACHE_DIR/openwrt-lua" 2>/dev/null || true
    for lst in quic-upgrade.lua wssize-compensate.lua wssize-retry.lua tls-watchdog.lua yt-cdn-observe.lua; do
      [ -f "/opt/zapret2/lua/$lst" ] || continue
      cache="$CACHE_DIR/openwrt-lua/$lst"
      old=$(file_sha256 "$cache" 2>/dev/null || true)
      [ -z "$old" ] || [ "$(file_sha256 "/opt/zapret2/lua/$lst" 2>/dev/null || true)" = "$old" ] || continue
      if download_file "${OPENWRT_RAW_BASE}/${lst}" "$tmp" && [ -s "$tmp" ] && ! grep -qi '<html' "$tmp" 2>/dev/null; then
        new=$(file_sha256 "$tmp" 2>/dev/null || true)
        if [ -n "$old" ] && [ -n "$new" ] && [ "$new" != "$(file_sha256 "/opt/zapret2/lua/$lst" 2>/dev/null || rc=1)" ]; then
          backup_file "/opt/zapret2/lua/$lst" && atomic_copy "$tmp" "/opt/zapret2/lua/$lst" 644 && info "Обновлён Lua (OpenWrt): ${lst}" || { rc=1; continue; }
        fi
        atomic_copy "$tmp" "$cache" 600 || true
      fi
    done
  fi
  return "$rc"
}

sync_upstreams() (
  local lock=/tmp/nfqws-upstream.lock rc=0
  mkdir "$lock" 2>/dev/null || { warn "Синхронизация уже запущена."; exit 1; }
  trap 'rmdir "$lock" 2>/dev/null || true' EXIT
  [ ! -d /tmp/nfqws-restore.lock ] || { error "Выполняется восстановление."; exit 1; }
  trap 'exit 1' INT TERM HUP
  [ "$(overlay_free_kb)" -ge 2048 ] || { error "Недостаточно места в overlay."; exit 1; }
  sync_catalog && info "Каталог NFQWS и кэш стратегий обновлены." || { error "Ошибка синхронизации NFQWS."; rc=1; }
  if [ -d /opt/zapret2/ipset ]; then sync_flow_lists || rc=1; fi
  _sync_extra_assets || rc=1
  if pkg_is_installed zapret2; then stage_z2_release || rc=1; fi
  if [ -f "$MENU_DIR/auto-feeds" ]; then upgrade_openwrt_feeds || { error "Ошибка обновления NFQWS."; rc=1; }; fi
  [ "$rc" = 0 ] && date > "$CACHE_DIR/last-sync"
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
    info "Текущая версия меню: ${SCRIPT_VERSION} (OpenWrt)"
    info "Списки стратегий, blobs и hosts синхронизируются напрямую с ${REPO} (${BRANCH})."
    echo
    echo "  1) Сбросить локальный кэш SHA256SUMS и стратегий"
    if [ -n "$SELF_UPDATE_URL" ]; then
      echo "  2) Обновить nfqws-menu.sh из ${SELF_UPDATE_URL}"
    else
      echo "  2) Задать URL для самообновления nfqws-menu.sh"
    fi
    echo "  3) Обновить каталог, кэш стратегий и списки Flowseal сейчас"
    if grep -q ' # nfqws-menu-upstream$' /etc/crontabs/root 2>/dev/null; then
      echo "  4) Выключить ежедневное обновление в 04:17"
    else
      echo "  4) Включить ежедневное обновление в 04:17"
    fi
    echo "  5) Установить загруженное обновление zapret2 для OpenWrt"
    if [ -f "$MENU_DIR/auto-feeds" ]; then echo "  6) Выключить автообновление пакетов NFQWS"; else echo "  6) Включить автообновление пакетов NFQWS ($PKG_MGR)"; fi
    [ ! -s "$CACHE_DIR/last-sync" ] || info "Последняя успешная синхронизация: $(cat "$CACHE_DIR/last-sync")"
    echo "  0) ${LBL_BACK}"
    read_menu "${LBL_PROMPT}" || return 0
    case "$CHOICE" in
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
          expected=$(awk '{f=$2; sub(/^\*/,"",f); if (f=="nfqws-menu.sh") {print $1; exit}}' "$sums")
          [ -n "$expected" ] && [ "$(file_sha256 "$tmp_self")" = "$expected" ] || { error "SHA256 не совпадает."; pause; continue; }
        else
          confirm_no "Пользовательский URL без проверки SHA256. Продолжить?" || continue
        fi
        if ! backup_file "$self_path" || ! atomic_copy "$tmp_self" "$self_path" 755; then
          error "Не удалось записать обновление в ${self_path} (проверьте свободное место)."
          pause
          continue
        fi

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
