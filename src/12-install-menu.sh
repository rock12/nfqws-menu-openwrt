
menu_apk_sig_fix() {
  local p prof=/etc/profile pmc=/usr/libexec/package-manager-call rc=0
  [ "$PKG_MGR" = apk ] || { info "Для opkg используйте настройку репозитория при установке."; pause; return 0; }
  if grep -q '^# BEGIN nfqws-menu apk-fix$' "$prof" 2>/dev/null; then
    warn "Обнаружена старая обёртка apk, отключающая проверку доверия."
    if confirm_no "Удалить только помеченный блок nfqws-menu из /etc/profile?"; then
      awk '/^# BEGIN nfqws-menu apk-fix$/ {if (started++) exit 1; skip=1}
           /^# END nfqws-menu apk-fix$/ {if (!skip) exit 1; skip=0; next}
           !skip {print}
           END {if (skip || started!=1) exit 1}' "$prof" > "$MENU_TMPDIR/profile" &&
        backup_file "$prof" && atomic_copy "$MENU_TMPDIR/profile" "$prof" 644 || return 1
      info "Откройте новую SSH-сессию для применения."
    fi
  fi
  if grep -q -- '--allow-untrusted' "$pmc" 2>/dev/null; then
    warn "В LuCI найден --allow-untrusted. Сравните $pmc с оригиналом прошивки. Автоматически файл не меняется."
  fi
  confirm_no "Обновить три проверенных ключа NFQWS для apk?" || return 0
  mkdir -p /etc/apk/keys || return 1
  for p in nfqws-keenetic nfqws2-keenetic nfqws-keenetic-web; do
    fetch_key "https://nfqws.github.io/$p/openwrt/$p.pem" "/etc/apk/keys/$p.pem" || rc=1
  done
  [ "$rc" = 0 ] && info "Ключи NFQWS обновлены."
  pause
  return "$rc"
}

menu_install_nfqws() {
  while :; do
    echo
    printf '%s\n' "${BOLD}── ${LBL_M1} (OpenWrt / ${PKG_MGR}) ──${NC}"
    echo "  1) nfqws-keenetic     (v1)"
    echo "  2) nfqws2-keenetic    (v2, рекомендуется)"
    echo "  3) nfqws-keenetic-web (веб-интерфейс :90)"
    echo "  4) https-dns-proxy    (DNS over HTTPS)"
    echo "  0) ${LBL_BACK}"
    read_menu "${LBL_PROMPT}" || return 0
    case "$CHOICE" in
      1) install_nfqws1; pause ;;
      2) install_nfqws2; pause ;;
      3) install_web; pause ;;
      4) menu_doh_proxy ;;
      0|00|"") return 0 ;;
      *) warn "Неверный выбор."; pause ;;
    esac
  done
}
