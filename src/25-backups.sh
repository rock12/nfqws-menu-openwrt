
# Archives contain managed application data, not a sysupgrade image.
backup_list() {
  local file
  for file in "$MENU_DIR"/backup-*.tar.gz; do
    [ -f "$file" ] && [ ! -L "$file" ] || continue
    case "${file##*/}" in *[!A-Za-z0-9._-]*) continue ;; esac
    printf '%s\n' "$file"
  done | sort -r
}

backup_store() {
  local src="$1" tmp sum name file n=1 kb free
  kb=$(du -k "$src" | awk 'NR==1 {print $1}')
  free=$(overlay_free_kb)
  case "$kb:$free" in *[!0-9:]*|:*|*:) return 1 ;; esac
  [ "$free" -ge $((kb+1024)) ] || { error "Недостаточно места для архива и резерва 1 МиБ."; return 1; }
  sum=$(file_sha256 "$src") && [ -n "$sum" ] || return 1
  tmp=$(mktemp "$MENU_DIR/backup-$(date +%Y%m%d-%H%M%S)-XXXXXX") || return 1
  name="$tmp.tar.gz"
  if ! cat "$src" > "$tmp" || [ "$(file_sha256 "$tmp")" != "$sum" ] ||
     ! (umask 077; printf '%s\n' "$sum" > "$name.sha256") || ! mv "$tmp" "$name"; then
    rm -f "$tmp" "$name.sha256"
    return 1
  fi
  info "Сохранён ${name##*/} ($kb КиБ)"
  backup_list | while IFS= read -r file; do
    [ "$file" = "$name" ] && continue
    n=$((n+1))
    if [ "$n" -gt 5 ]; then rm -f "$file" "$file.sha256"; fi
  done
}

backup_tmp_space() {
  local avail
  avail=$(df -kP /tmp 2>/dev/null | awk 'NR==2 {print $4}')
  case "$avail" in ''|*[!0-9]*) return 1 ;; esac
  [ "$avail" -ge $(($1+2048)) ] || { error "Недостаточно места в /tmp."; return 1; }
}

menu_backup_all() {
  local tmp="$MENU_TMPDIR/snapshot.tar.gz" items="" d needed
  for d in etc/nfqws etc/nfqws2 etc/warpscout etc/tg-ws-proxy etc/hosts etc/nfqws-menu/lang etc/config/zapret2 opt/zapret2/ipset; do
    [ -e "/$d" ] && items="$items $d"
  done
  [ -n "$items" ] || { error "Нет файлов для копирования."; return 1; }
  # The list is fixed and contains no spaces or shell patterns.
  needed=$(cd / && du -sk $items | awk '{n+=$1} END {print n+0}') || return 1
  backup_tmp_space "$needed" || return 1
  (umask 077; cd / || exit 1
    if tar --help 2>&1 | grep -q -- '--exclude'; then
      tar --exclude='*.bak.*' -czf "$tmp" $items
    else
      tar -czf "$tmp" $items
    fi) && validate_archive "$tmp" && backup_store "$tmp" || {
      error "Копия не создана. Проверьте место, имена файлов и символические ссылки."; return 1
    }
}

validate_archive() {
  local names="$MENU_TMPDIR/restore.names"
  tar -tzf "$1" > "$names" && [ -s "$names" ] &&
  awk 'NR>4096 || length>512 || /[^A-Za-z0-9_@.+:\/-]/ || /\/\// || /(^|\/)\.\.?(\/|$)/ || seen[$0]++ {exit 1}
       /^(etc\/(nfqws2?|warpscout|tg-ws-proxy)|opt\/zapret2\/ipset)(\/|$)/ {next}
       /^etc\/(hosts|nfqws-menu\/lang|config\/zapret2)$/ {next}
       {exit 1}' "$names" || return 1
  tar -tvzf "$1" > "$names" && awk '!/^[-d]/ {exit 1}
    $3 !~ /^[0-9]+$/ {exit 1}
    {size+=$3; if(size>33554432) exit 1}' "$names"
}

backup_pick() {
  local file i=0 list="$MENU_TMPDIR/archives"
  backup_list > "$list"
  while IFS= read -r file; do
    i=$((i+1))
    printf ' %d) %s  %s\n' "$i" "${file##*/}" "$(du -h "$file" | awk '{print $1}')"
  done < "$list"
  [ "$i" -gt 0 ] || { warn "Архивов пока нет."; return 1; }
  read_menu "Номер архива (0 — назад): " || return 1
  case "$CHOICE" in ''|0|00|*[!0-9]*) return 1 ;; esac
  picked=$(awk -v n="$CHOICE" 'NR==n {print;exit}' "$list")
  [ -f "$picked" ] && [ ! -L "$picked" ]
}

backup_verify() {
  local src="$1" dst="$MENU_TMPDIR/selected.tar.gz" sum
  [ -f "$src" ] && [ ! -L "$src" ] || return 1
  local bytes
  bytes=$(wc -c < "$src") || return 1
  [ "$bytes" -le 35651584 ] && backup_tmp_space $((bytes/1024+1)) || return 1
  (umask 077; cat "$src" > "$dst") || return 1
  if [ -f "$src.sha256" ] && [ ! -L "$src.sha256" ]; then
    sum=$(awk 'NR==1 {print $1; exit}' "$src.sha256")
    [ -n "$sum" ] && [ "$(file_sha256 "$dst")" = "$sum" ] || { error "SHA-256 не совпадает."; return 1; }
  else
    warn "Нет исходной суммы SHA-256. Используйте только свою доверенную копию."
  fi
  validate_archive "$dst" || { error "Повреждённый архив или неподдерживаемые файлы."; return 1; }
}

restore_path_ok() {
  local path="$1"
  while [ "$path" != / ] && [ -n "$path" ]; do
    [ ! -L "$path" ] || return 1
    case "$path" in */*) ;; *) break ;; esac
    path=${path%/*}
  done
  return 0
}

restore_prepare() {
  local dir="$1" file target same=0 changed=0 added=0
  local needed
  needed=$(awk '{n+=int($3/1024)+4} END {print n+0}' "$MENU_TMPDIR/restore.names") || return 1
  backup_tmp_space "$needed" || return 1
  mkdir "$dir/new" "$dir/old" || return 1
  tar -xzf "$MENU_TMPDIR/selected.tar.gz" -C "$dir/new" || return 1
  (cd "$dir/new" && find . -type f) > "$dir/list" || return 1
  : > "$dir/plan" || return 1
  while IFS= read -r file; do
    file=${file#./}
    target="/$file"
    restore_path_ok "$target" || { error "Путь содержит ссылку: $target"; return 1; }
    if [ -f "$target" ]; then
      if cmp -s "$dir/new/$file" "$target"; then same=$((same+1)); continue; fi
      changed=$((changed+1))
      mkdir -p "$dir/old/${file%/*}" && cp -p "$target" "$dir/old/$file" || return 1
      printf ' ~ %s\n' "$target"
    elif [ ! -e "$target" ]; then
      added=$((added+1))
      printf ' + %s\n' "$target"
    else
      error "Необычный тип файла: $target"; return 1
    fi
    printf '%s\n' "$file" >> "$dir/plan" || return 1
  done < "$dir/list"
  info "Изменятся $changed · добавятся $added · совпадают $same"
}

restore_write() {
  local src="$1" dest="$2" tmp mode=600
  restore_path_ok "$dest" || return 1
  mkdir -p "${dest%/*}" || return 1
  tmp=$(mktemp "$dest.restore.XXXXXX") || return 1
  if [ -f "$dest" ]; then
    cp -p "$dest" "$tmp" || { rm -f "$tmp"; return 1; }
  else
    case "$dest" in /etc/hosts|*/lists/*|*/ipset/*|*.bin|*.lua) mode=644 ;; esac
    chmod "$mode" "$tmp" || { rm -f "$tmp"; return 1; }
  fi
  if cat "$src" > "$tmp" && mv -f "$tmp" "$dest"; then return 0; fi
  rm -f "$tmp"
  return 1
}

restore_services() {
  local s rc=0
  for s in $running; do
    timeout 20 "/etc/init.d/$s" restart && timeout 5 "/etc/init.d/$s" running || rc=1
  done
  return "$rc"
}

restore_undo() {
  local dir="$1" file rc=0
  while IFS= read -r file; do
    if [ -f "$dir/old/$file" ]; then
      restore_write "$dir/old/$file" "/$file" || rc=1
    else
      restore_path_ok "/$file" && rm -f "/$file" || rc=1
    fi
  done < "$dir/touched"
  restore_services || rc=1
  return "$rc"
}

restore_worker() {
  local dir="$1" seconds="$2" file rc=0
  : > "$dir/touched" || return 1
  while IFS= read -r file; do
    if [ -f "$dir/old/$file" ]; then
      cmp -s "$dir/old/$file" "/$file" || { rc=1; break; }
    elif [ -e "/$file" ]; then
      rc=1; break
    fi
    printf '%s\n' "$file" >> "$dir/touched" &&
      restore_write "$dir/new/$file" "/$file" || { rc=1; break; }
  done < "$dir/plan"
  if [ "$rc" = 0 ] && restore_services && touch "$dir/ready"; then
    while [ "$seconds" -gt 0 ]; do
      [ ! -f "$dir/accept" ] || return 0
      [ ! -f "$dir/cancel" ] || break
      sleep 1
      seconds=$((seconds-1))
    done
    [ ! -f "$dir/accept" ] || return 0
  fi
  restore_undo "$dir" || return 2
  return 1
}

restore_start() {
  local dir="$1" running="" s pid answer="" rc=0 pending
  if grep -qx 'etc/config/zapret2' "$dir/plan"; then
    pending=$(uci -q changes zapret2) || return 1
    [ -z "$pending" ] || { error "Сначала завершите изменения zapret2 в LuCI."; return 1; }
  fi
  for s in nfqws-keenetic nfqws2-keenetic zapret2 dnsmasq; do
    case "$s" in
      nfqws-keenetic) grep -q '^etc/nfqws/' "$dir/plan" || continue ;;
      nfqws2-keenetic) grep -q '^etc/nfqws2/' "$dir/plan" || continue ;;
      zapret2) grep -Eq '^(etc/config/zapret2|opt/zapret2/)' "$dir/plan" || continue ;;
      dnsmasq) grep -qx 'etc/hosts' "$dir/plan" || continue ;;
    esac
    if [ -x "/etc/init.d/$s" ] && "/etc/init.d/$s" running >/dev/null 2>&1; then running="$running $s"; fi
  done
  if [ -n "$running" ] && ! command -v timeout >/dev/null 2>&1; then
    error "Для безопасного перезапуска служб нужна утилита timeout."
    return 1
  fi
  warn "Перезапуск активных служб:${running:- нет}. Файлы вне архива останутся."
  confirm_no "Записать изменения? Без подтверждения через 60 секунд произойдёт откат." || return 1
  menu_backup_all || return 1
  info "Копия сохранена. Дождитесь запроса подтверждения."
  (
    trap - EXIT
    trap '' HUP INT
    trap - TERM
    result=0
    restore_worker "$dir" 60 || result=$?
    if [ "$result" = 2 ]; then
      logger -t nfqws-restore "Rollback failed. Recovery files in $dir"
    else
      logger -t nfqws-restore "Restore result $result (0 committed, 1 reverted)"
      rm -rf "$dir"
    fi
    rmdir /tmp/nfqws-restore.lock 2>/dev/null || true
    exit "$result"
  ) </dev/null >/dev/null 2>&1 &
  pid=$!
  handed_off=1
  while [ ! -f "$dir/ready" ] && kill -0 "$pid" 2>/dev/null; do sleep 1; done
  if [ -f "$dir/ready" ]; then
    printf 'Связь работает? Сохранить изменения [y/N], 60 с: '
    read -r -t 60 answer || answer=""
    case "$answer" in
      y|Y|yes|д|Д|да) touch "$dir/accept" 2>/dev/null || true ;;
      *) touch "$dir/cancel" 2>/dev/null || true ;;
    esac
  fi
  wait "$pid" || rc=$?
  case "$rc" in
    0) info "Изменения подтверждены." ;;
    1) warn "Изменения отменены. Проверьте службы." ;;
    *) error "Откат не подтверждён. Проверьте $dir/old и logread -e nfqws-restore." ;;
  esac
  return "$rc"
}

backup_compare() (
  picked="" dir="" handed_off=0
  umask 077
  backup_pick && backup_verify "$picked" || exit 1
  mkdir /tmp/nfqws-restore.lock 2>/dev/null || { error "Восстановление уже выполняется."; exit 1; }
  dir=$(mktemp -d /tmp/nfqws-recovery.XXXXXX) || { rmdir /tmp/nfqws-restore.lock; exit 1; }
  trap 'if [ "$handed_off" = 0 ]; then rm -rf "$dir"; rmdir /tmp/nfqws-restore.lock; fi' EXIT
  trap 'exit 1' INT TERM HUP
  [ ! -d /tmp/nfqws-upstream.lock ] || { error "Дождитесь конца синхронизации."; exit 1; }
  restore_prepare "$dir" || { error "Сравнение не завершено."; exit 1; }
  if [ "$1" = restore ] && [ -s "$dir/plan" ]; then restore_start "$dir"; fi
)

menu_restore_all() {
  backup_compare restore
}

backup_schedule() {
  local cron=/etc/crontabs/root out="$MENU_TMPDIR/backup.cron" self
  self=$(_resolve_self_path)
  case "$self" in /etc/*|/root/*|/usr/*) ;; *) return 1 ;; esac
  case "$self" in *[!A-Za-z0-9_./-]*) return 1 ;; esac
  [ -x /etc/init.d/cron ] && mkdir -p /etc/crontabs || return 1
  if [ -f "$cron" ]; then
    atomic_copy "$cron" "$MENU_DIR/cron-before-backup.bak" 600 &&
      awk '!/ # nfqws-daily-backup$/' "$cron" > "$out" || return 1
  else
    : > "$out" || return 1
  fi
  if grep -q ' # nfqws-daily-backup$' "$cron" 2>/dev/null; then
    confirm_no "Выключить ежедневную копию?" || return 0
  else
    confirm_no "Создавать копию ежедневно в 03:40 и включить cron?" || return 0
    echo "40 3 * * * /bin/sh $self backup 2>&1 | logger -t nfqws-backup # nfqws-daily-backup" >> "$out" || return 1
    /etc/init.d/cron enable || return 1
  fi
  atomic_copy "$out" "$cron" 600 && /etc/init.d/cron restart
}

backup_export() {
  local picked="" out
  backup_pick && backup_verify "$picked" || return 1
  out=$(mktemp -d /tmp/nfqws-export.XXXXXX) || return 1
  if ! atomic_copy "$MENU_TMPDIR/selected.tar.gz" "$out/config.tar.gz" 600 ||
     ! (cd "$out" && umask 077 && sha256sum config.tar.gz > config.tar.gz.sha256); then
    rm -rf "$out"
    return 1
  fi
  info "Скачайте архив и сумму по SCP из $out. Архив содержит частные данные."
}

menu_backups() {
  local picked="" src=/tmp/nfqws-import.tar.gz auto
  while :; do
    auto=off
    if grep -q ' # nfqws-daily-backup$' /etc/crontabs/root 2>/dev/null; then auto=on; fi
    printf '\nКопии приложений · последние 5 · cron %s\n' "$auto"
    echo " 1) Создать копию"
    echo " 2) Список архивов"
    echo " 3) Сравнить с текущими файлами"
    echo " 4) Восстановить с таймером 60 с"
    echo " 5) Экспортировать в /tmp"
    echo " 6) Импортировать $src"
    echo " 7) Ежедневная копия в 03:40"
    echo " 8) Удалить выбранный архив"
    echo " 0) Назад"
    read_menu "$LBL_PROMPT" || return 0
    case "$CHOICE" in
      1) menu_backup_all ;;
      2) if [ -n "$(backup_list)" ]; then
           backup_list | while IFS= read -r picked; do du -h "$picked"; done
         else info "Архивов пока нет."; fi ;;
      3) backup_compare compare ;;
      4) menu_restore_all ;;
      5) backup_export || warn "Экспорт не выполнен." ;;
      6)
        warn "Только собственные архивы. Конфигурации могут содержать исполняемые команды."
        if confirm_no "Импортировать доверенный архив без применения?"; then
          backup_verify "$src" && backup_store "$MENU_TMPDIR/selected.tar.gz" || error "Импорт не выполнен."
        fi ;;
      7) backup_schedule || error "Не удалось изменить расписание." ;;
      8) if backup_pick && confirm_no "Удалить ${picked##*/}?"; then rm -f "$picked" "$picked.sha256" || error "Ошибка удаления."; fi ;;
      0|00|"") return 0 ;;
      *) warn "Неверный выбор." ;;
    esac
    pause
  done
}
