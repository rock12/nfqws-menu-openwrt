
menu_diag() {
  while :; do
    echo
    printf '%s\n' "${BOLD}── ${LBL_M13} ──${NC}"
    echo "  1) Быстрая проверка сайтов и служб (статус nfqws / zapret2 / DoH + 5 ключевых сайтов)"
    echo "  2) Тест текущей стратегии (22 сервиса + 20 узлов YouTube/CDN с разбором [OK]/[FAIL])"
    echo "  3) Автоподбор стратегии (YouTube, Discord, X, Meta, торренты, форумы + контрольный тест)"
    echo "  4) Автоподбор стратегии по своему домену (подбор под конкретные сайты/приложения)"
    echo "  5) Автоподбор стратегии для YouTube (веб + превью + API + googlevideo CDN)"
    echo "  6) Сеть · DNS, TCP, TLS, IPv4/6, MTU, потери"
    echo "  7) История пяти замеров сети"
    echo "  0) ${LBL_BACK}"
    read_menu "${LBL_PROMPT}" || return 0
    case "$CHOICE" in
      1) diag_quick_check; pause ;;
      2) diag_test_current; pause ;;
      3) diag_auto_benchmark "full"; pause ;;
      4) diag_auto_benchmark "domain"; pause ;;
      5) diag_auto_benchmark "youtube"; pause ;;
      6) net_run; pause ;;
      7) net_history; pause ;;
      0|00|"") return 0 ;;
      *) warn "Неверный выбор."; pause ;;
    esac
  done
}
