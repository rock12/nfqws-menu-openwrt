
# ---------------------------------------------------------------------------
# 88. Удаление пакетов
# ---------------------------------------------------------------------------
menu_remove() {
  local s
  while :; do
    echo
    printf '%s\n' "${BOLD}── ${LBL_M88} ──${NC}"
    echo "  1) Удалить nfqws-keenetic (v1)"
    echo "  2) Удалить nfqws2-keenetic (v2)"
    echo "  3) Удалить nfqws-keenetic-web"
    echo "  4) Удалить warpscout"
    echo "  5) Удалить всё (nfqws + web + warpscout)"
    echo "  0) ${LBL_BACK}"
    read_menu "${LBL_PROMPT}" || return 0
    case "$CHOICE" in
      1)
        remove_installed nfqws-keenetic || { pause; continue; }
        info "nfqws-keenetic удалён."
        pause
        ;;
      2)
        remove_installed nfqws2-keenetic || { pause; continue; }
        info "nfqws2-keenetic удалён."
        pause
        ;;
      3)
        remove_installed nfqws-keenetic-web || { pause; continue; }
        info "nfqws-keenetic-web удалён."
        pause
        ;;
      4)
        rm -f /usr/bin/warpscout
        if confirm_no "Удалить данные /etc/warpscout?"; then
          rm -rf /etc/warpscout
        fi
        info "warpscout удалён."
        pause
        ;;
      5)
        confirm_no "Удалить все компоненты nfqws и warpscout?" || continue
        remove_installed nfqws-keenetic-web nfqws2-keenetic nfqws-keenetic || { pause; continue; }
        rm -f /usr/bin/warpscout
        info "Компоненты удалены."
        pause
        ;;
      0|00|"") return 0 ;;
      *) warn "Неверный выбор."; pause ;;
    esac
  done
}
