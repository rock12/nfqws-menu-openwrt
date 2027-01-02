
# ---------------------------------------------------------------------------
# 1. Установка NFQWS / NFQWS2 / Web на OpenWrt (opkg и apk)
# ---------------------------------------------------------------------------
install_deps() {
  pkg_update || return 1
  pkg_install ca-certificates curl || return 1
}

setup_nfqws_openwrt_repo() {
  local pkg="$1"
  local base_url="https://nfqws.github.io/${pkg}/openwrt"
  local mirror_url=""
  case "$pkg" in
    nfqws-keenetic)     mirror_url="https://sw.ext.io/nfqws/openwrt" ;;
    nfqws-keenetic-web) mirror_url="https://sw.ext.io/nfqws-web/openwrt" ;;
  esac

  if [ "$PKG_MGR" = "opkg" ]; then
    local pub_tmp="${MENU_TMPDIR}/${pkg}.pub"
    info "Добавление ключа и репозитория opkg для ${pkg}..."
    if ! fetch_key "${base_url}/${pkg}.pub" "$pub_tmp"; then
      if [ -n "$mirror_url" ] && fetch_key "${mirror_url}/${pkg}.pub" "$pub_tmp"; then
        base_url="$mirror_url"
        info "Используется зеркало: ${base_url}"
      else
        error "Не удалось скачать ключ ${base_url}/${pkg}.pub"
        return 1
      fi
    fi
    if command -v opkg-key >/dev/null 2>&1; then
      opkg-key add "$pub_tmp" || { rm -f "$pub_tmp" 2>/dev/null || true; error "Ошибка opkg-key add"; return 1; }
    elif command -v usign >/dev/null 2>&1; then
      local fp
      fp=$(usign -F -p "$pub_tmp" 2>/dev/null | head -1 | tr -dc '0-9a-fA-F')
      if [ -n "$fp" ]; then
        mkdir -p /etc/opkg/keys
        atomic_copy "$pub_tmp" "/etc/opkg/keys/$fp" 644 || return 1
      else
        rm -f "$pub_tmp" 2>/dev/null || true
        error "Не удалось вычислить fingerprint ключа через usign"
        return 1
      fi
    else
      error "Для импорта ключа нужен opkg-key или usign."
      return 1
    fi
    rm -f "$pub_tmp" 2>/dev/null || true
    mkdir -p /etc/opkg
    echo "src/gz $pkg $base_url" > "$MENU_TMPDIR/feed" &&
      atomic_copy "$MENU_TMPDIR/feed" "/etc/opkg/$pkg.conf" 644 || return 1
    pkg_update || return 1
  elif [ "$PKG_MGR" = "apk" ]; then
    info "Добавление ключа и репозитория apk для ${pkg}..."
    mkdir -p /etc/apk/keys /etc/apk/repositories.d
    if ! fetch_key "${base_url}/${pkg}.pem" "/etc/apk/keys/${pkg}.pem"; then
      if [ -n "$mirror_url" ] && fetch_key "${mirror_url}/${pkg}.pem" "/etc/apk/keys/${pkg}.pem"; then
        base_url="$mirror_url"
        info "Используется зеркало: ${base_url}"
      else
        error "Не удалось скачать ключ ${base_url}/${pkg}.pem"
        return 1
      fi
    fi
    echo "$base_url/packages.adb" > "$MENU_TMPDIR/feed" &&
      atomic_copy "$MENU_TMPDIR/feed" "/etc/apk/repositories.d/$pkg.list" 644 || return 1
    pkg_update || return 1
  else
    error "Неподдерживаемый пакетный менеджер: $PKG_MGR"
    return 1
  fi
}

ask_web_install() {
  echo
  if confirm_no "Установить веб-интерфейс nfqws-keenetic-web (порт 90)?"; then
    install_web
  fi
}

# Stage the target before removing a conflicting package.
stage_feed_package() {
  local name="$1" dir="$MENU_TMPDIR/feed-$1" ext
  rm -rf "$dir" 2>/dev/null || true
  mkdir -p "$dir" || return 1
  case "$PKG_MGR" in
    opkg) ext=ipk; opkg_wait && (cd "$dir" && opkg download "$name") || return 1 ;;
    apk) ext=apk; (cd "$dir" && apk fetch "$name") || return 1 ;;
    *) return 1 ;;
  esac
  set -- "$dir"/"$name"[-_]*."$ext"
  [ "$#" = 1 ] && [ -s "$1" ] || return 1
  staged_pkg="$1"
  [ "$PKG_MGR" != apk ] || apk verify "$staged_pkg"
}

switch_remove() {
  local p found=""
  for p in "$@"; do
    if pkg_is_installed "$p"; then found="$found $p"; fi
  done
  [ -n "$found" ] || return 0
  warn "Будут удалены:$found. Бэкап сохранит настройки, но не пакеты. Для возврата может потребоваться переустановка."
  confirm_no "Создать бэкап и продолжить?" || return 1
  menu_backup_all || return 1
  remove_installed "$@"
}

install_nfqws_package() {
  local target="$1" other="$2" staged_pkg=""
  check_free_space_kb 4096 || return 1
  install_deps && setup_nfqws_openwrt_repo "$target" || return 1
  if pkg_is_installed "$other" || pkg_is_installed zapret2; then
    stage_feed_package "$target" || { error "Не удалось подготовить $target. Старые пакеты сохранены."; return 1; }
    switch_remove luci-app-zapret2 zapret2 nfqws-keenetic-web "$other" || return 1
    if [ "$PKG_MGR" = apk ]; then
      apk add "$staged_pkg" || return 1
    else
      opkg_wait && opkg install "$staged_pkg" || return 1
    fi
  else
    pkg_install "$target" || return 1
  fi
  # apk extracts files with mtime=0 (1970-01-01); nfqws treats st_mtime==0 as unreadable.
  if [ "$target" = nfqws-keenetic ]; then
    touch /etc/nfqws/*.list /etc/nfqws/*.bin 2>/dev/null || true
  elif [ "$target" = nfqws2-keenetic ]; then
    touch /etc/nfqws2/lists/*.list /etc/nfqws2/blobs/*.bin /etc/nfqws2/lua/*.lua 2>/dev/null || true
  fi
  pkg_is_installed "$target" && "/etc/init.d/$target" enable &&
    service_restart "/etc/init.d/$target" || { error "Проверьте установку $target."; return 1; }
  info "$target установлен, команда перезапуска выполнена."
  ask_web_install
}

install_nfqws1() { install_nfqws_package nfqws-keenetic nfqws2-keenetic; }
install_nfqws2() { install_nfqws_package nfqws2-keenetic nfqws-keenetic; }
install_web() {
  check_free_space_kb 4096 || return 1
  info "Установка nfqws-keenetic-web для OpenWrt..."
  install_deps || return 1
  setup_nfqws_openwrt_repo "nfqws-keenetic-web" || return 1
  if pkg_install nfqws-keenetic-web; then
    local web_init=""
    if [ -x /etc/init.d/nfqws-keenetic-web ]; then
      web_init="/etc/init.d/nfqws-keenetic-web"
    elif [ -x /etc/init.d/lighttpd ]; then
      web_init="/etc/init.d/lighttpd"
    fi
    [ -n "$web_init" ] && "$web_init" enable && service_restart "$web_init" || return 1
    local lan_ip
    lan_ip=$(uci get network.lan.ipaddr 2>/dev/null | awk '{print $1}' | cut -d/ -f1)
    [ -z "$lan_ip" ] && lan_ip="<IP-роутера>"
    info "Веб-интерфейс установлен: http://${lan_ip}:90"
  else
    error "Ошибка установки nfqws-keenetic-web."
    return 1
  fi
}
