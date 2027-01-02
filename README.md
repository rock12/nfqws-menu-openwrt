# NFQWS-MENU (OpenWrt Edition)

Порт интерактивного меню [rndnaame/nfqws-menu](https://github.com/rndnaame/nfqws-menu) под **OpenWrt** в одном автономном скрипте `nfqws-menu.sh` (поддерживаются `opkg` для OpenWrt ≤ 24.10 и `apk` для OpenWrt 25.xx / Snapshot).

Изменения и ограничения 1.0.88 описаны в [CHANGELOG.md](CHANGELOG.md).

## Доктор OpenWrt

Нажмите **D** в главном меню, откройте **21 → 12** или выполните `menu doctor`. Доктор проверяет локальное состояние роутера без запросов к внешним сайтам, перезапуска служб и применения исправлений. В конце выводит рекомендации по найденным проблемам. **21 → 13** или `menu doctor-report` открывает последний отчёт из `/tmp/nfqws-doctor.txt`. При перезагрузке он удаляется.

В отчёте ERR означает ошибку, WARN — повод проверить настройку, INFO — справочную информацию. Код возврата команды равен 1 при ошибке проверки или записи отчёта. Одни предупреждения не меняют код возврата. Порог предупреждений для /overlay и /tmp составляет 2 МиБ, для доступной RAM — 8 МиБ.

Доктор проверяет правдоподобие года системных часов и наличие DNS в resolv.conf. Повторы правил queue ищутся в одной таблице и цепочке без учёта значений счётчиков и комментариев. Совпадение требует проверки вручную. Для проверки конкретной стратегии используйте **18**, для сетевых измерений — **13 → 6**.

## Центр обновлений

Откройте **25** или `menu updates`. Прежняя команда `menu 99` работает. При входе отображается сохранённый результат последней проверки с датой. Данные не запрашиваются в фоне при каждом открытии.

| Пункт | Действие |
|---|---|
| 7 | Проверить версии без установки. Команда SSH — `menu versions`. Для меню сверяется SHA-256 тестовой ветки, для zapret2 и LuCI отображается общий тег релиза Dushnilin. Наличие пакета под архитектуру проверяется при скачивании. Для NFQWS используется локальный индекс apk или opkg. Обновить индекс можно через 21 → 2. |
| 8 | Выбрать кэш стратегий, Flowseal, списки nfqws, Lua zapret2, blobs, подготовку zapret2 с LuCI и по отдельности три пакета NFQWS. Настройки действуют и при ручной синхронизации, и по расписанию. Каталог SHA-256 нужен также для blobs. |
| 9 | Посмотреть последние 80 записей журнала в `/etc/nfqws-menu/cache/updates.log`. |
| 10 | Сравнить существующие Lua, blobs и списки с последним локальным кэшем. Отличие само по себе не означает, что файл устарел. |

Проверка версий не устанавливает пакеты и не меняет стратегии. Знак ? означает, что данные получить не удалось. Для собственного URL меню остаётся ручное обновление. Установка меню и подготовленного zapret2 требует отдельного действия. Пакеты NFQWS обновляются при синхронизации только с включённым пунктом 6 и соответствующим переключателем в пункте 8.

При первом запуске файлы blobs, не совпадающие с текущим манифестом, остаются на месте. После подтверждённого совпадения следующие версии обновляются автоматически, пока локальный файл не изменён. Для списков и Lua эталоном служит сохранённая копия источника. Ручные команды установки и применения профилей работают отдельно от фоновой синхронизации.

## Резервные копии приложений

Откройте **21 → 11** или `menu backups`. Быстрые команды **21 → 6** и `menu backup` создают архив, **21 → 7** открывает восстановление.

В архив входят существующие `/etc/nfqws`, `/etc/nfqws2`, `/etc/warpscout`, `/etc/tg-ws-proxy`, `/etc/hosts`, `/etc/nfqws-menu/lang`, `/etc/config/zapret2` и `/opt/zapret2/ipset`. Для прошивки, сетевых настроек, пакетов и прочих файлов используйте средства резервного копирования OpenWrt.

1. Создайте копию. Меню хранит до пяти архивов в `/etc/nfqws-menu` вместе с SHA-256. Импорт и страховочная копия перед восстановлением тоже занимают место в этой пятёрке.
2. Через пункт 3 проверьте список изменённых и новых файлов. Пункт 4 применяет их после подтверждения. Файлы, отсутствующие в архиве, сохраняются.
3. Проверьте доступ по SSH. Введите **y** в течение 60 секунд после применения, чтобы оставить изменения. При отказе, тайм-ауте или ошибке запуска запрошенных служб фоновый процесс пытается вернуть прежние файлы. Журнал доступен через `logread -e nfqws-restore`. Во время операции избегайте перезагрузки и параллельной правки конфигов.

Перезапускаются только затронутые активные службы nfqws, nfqws2, zapret2 и dnsmasq с поддержкой `running`. Для этого требуется `timeout`. Остальные службы проверьте вручную. Таймер относится к восстановлению архивов. Он не защищает от отключения питания или перезагрузки.

Пункт 5 готовит архив и сумму для скачивания через SCP. Сохраните их вне роутера. Архив не зашифрован и может содержать секреты. Для импорта загрузите свои файлы как `/tmp/nfqws-import.tar.gz` и `/tmp/nfqws-import.tar.gz.sha256`, затем выберите пункт 6. Импорт не применяет настройки. Проверка суммы выявляет повреждение, но не подтверждает происхождение. Используйте только доверенные архивы. Ограничения — 32 МиБ распакованных данных, 4096 записей, без ссылок и специальных файлов.

Пункт 7 включает или отключает задание cron на 03:40 местного времени. По умолчанию расписание выключено. Пункт 8 удаляет выбранную копию после подтверждения.

## Диагностика сети

**13 → 6** или `menu network` запускает DNS, HTTPS и ICMP для openwrt.org через текущую конфигурацию. Проверка не перезапускает службы. Для раздельных замеров IPv4 и IPv6 нужен curl. Время DNS, установки TCP и TLS указано по этапам, общее время включает загрузку. Отображается MTU интерфейса основного маршрута. Потери ICMP не доказывают сбой HTTPS.

**13 → 7** или `menu history` показывает до пяти последних отчётов в `/tmp/nfqws-network.log`. История сбрасывается при перезагрузке. Для проверки конфигураций по-прежнему используются пункты 18 и 19.

## Главный экран

**R** обновляет показания, **I** открывает полный список установленных компонентов. Из SSH доступны `menu status` и `menu info`. Показания обновляются при открытии главного меню. Запросов к GitHub при этом нет.

RAM показывает занятую и общую память в МиБ, свободное место относится к /overlay. NFQUEUE показывает число зарегистрированных очередей. Знак + для IPv6 означает наличие адреса глобальной области видимости, для fw4 — наличие таблицы inet fw4, для DoH — запущенный https-dns-proxy. Знак − означает отсутствие признака, вопросительный знак — недоступные данные. Эти индикаторы не проверяют доступ в интернет.

«Синхр.» и «Тест» показывают время последней успешной синхронизации и записи отчёта проверки конфигурации соответственно. Подготовленный пакет zapret2 отображается по локальному кэшу, установить его можно через **25 → 5**.

## Проверка до применения

Начните с **18** (`menu check`). Меню проверит найденные конфигурации без перезапуска. **19** (`menu report`) показывает последний отчёт одного движка из `/tmp/nfqws-diagnosis.txt`. После перезагрузки отчёт исчезнет.

При ручном выборе стратегии в разделах 2 и 5 и профиля YouTube в разделе 6 проверяется подготовленный конфиг. Ошибки блокируют запись. Предупреждения, в том числе отсутствие флага в справке движка, требуют внимания. Enter отменяет применение. Загрузка вспомогательных файлов возможна до подтверждения. Откат касается конфигурации, загруженные файлы остаются. Если установлены два движка, профиль YouTube проверяется и применяется отдельно для каждого.

Проверка статическая. Она распознаёт явные пути к файлам, не исполняет Lua и не оценивает качество соединения. Для тестов сайтов используйте **13**. Автоподбор временно меняет конфиг и перезапускает службу после общего подтверждения.

Пункты **20–25** открывают DNS over HTTPS, сервис, обновление пакетов, выбор языка, удаление и обновление меню соответственно. Прежние команды `hdp`, `S`, `u`, `77`, `88`, `99` работают.

## Сборка из модулей

На роутере по-прежнему нужен только `nfqws-menu.sh`. Установка, команда `menu` и обновления не меняются.

Для разработки редактируйте файлы в `src/`. Например, главное меню находится в `28-interface.sh`, проверка конфигураций в `09-preflight.sh`, сетевые тесты в `17-diagnostics.sh`, обновления в `27-updates.sh`. Модули используют общие функции и переменные. Запускать их по отдельности не следует.

Из корня репозитория в Linux, Git Bash или BusyBox выполните

```sh
sh build.sh
sh build.sh --check
```

Сборка проверяет синтаксис и соединяет файлы в порядке имён при `LC_ALL=C`. При добавлении, удалении или переименовании модуля обновите список `src/modules.txt` в том же порядке. Используйте UTF-8 без BOM и окончания строк LF.

Включите в коммит исходники, собранный `nfqws-menu.sh` и `SHA256SUMS`. GitHub Actions повторяет сборку во временной папке и проверяет совпадение обоих файлов. Режим `--check` ничего не перезаписывает.

## Синхронизация OpenWrt с внешними репозиториями

Установка самого меню не устанавливает движок. Для первичной установки zapret2 выберите **2 → 1**. Если оба пакета уже установлены, повторять установку перед выбором профиля не нужно.

| Пункт | Действие |
|---|---|
| 99 → 2 | Обновить скрипт меню из тестовой ветки |
| 99 → 3 | Запустить синхронизацию сейчас. В командной строке доступна команда `menu sync` |
| 99 → 4 | Включить или выключить cron на 04:17 по часам роутера. Журнал доступен через `logread -e nfqws-sync` |
| 99 → 5 | Подтвердить установку подготовленного обновления zapret2. Для нового APK нужна доверенная подпись |
| 99 → 6 | Разрешить или запретить обновление установленных NFQWS, NFQWS2 и Web из фидов OpenWrt во время любой синхронизации |

Расписание и установка обновлений из фидов изначально выключены. Пункт 6 отдельно от расписания действует и при ручной синхронизации. Перед обновлением пакетов меню сохраняет конфигурации. Менеджер пакетов может обновить зависимости и перезапустить службы. Для возврата старой версии пакета может потребоваться переустановка.

Синхронизация обновляет каталог rndnaame, суммы blobs и ранее загруженные конфиги в кэше. Рабочая стратегия сохраняется. Меню адаптирует конфиг при применении. На установленном zapret2 первый запуск сохраняет четыре списка Flowseal в кэш. В дальнейшем рабочий список обновляется, только если он совпадает с предыдущей копией. Ручные изменения сохраняются. Новые списки вступят в силу при следующем перезапуске. Синхронизация не запускает скрипты Keenetic или Windows.

Если установлен zapret2, меню проверяет последний стабильный релиз Dushnilin через GitHub API и jsonfilter. Для более новой версии скачиваются два файла под архитектуру OpenWrt и проверяются их SHA-256 по метаданным релиза. Релиз без подходящей архитектуры или контрольных сумм пропускается с ошибкой. Проверка подписей новых APK не отключается. Начальная установка через 2 → 1 использует проверенный набор 1.0.9. Сторонние установщики, само меню и Lua по расписанию не заменяются.

## Возможности

### Установка и система (`1..4`)
- **`1. Установка NFQWS / NFQWS2 / Web / DoH`** — установка и управление `nfqws-keenetic` (v1), `nfqws2-keenetic` (v2), `nfqws-keenetic-web` (порт `:90`) и `https-dns-proxy` (DNS over HTTPS с 14 пресетами из `Zapret-Manager`)
- **`2. zapret2 + LuCI и стратегии Flowseal`** — установка и управление [Dushnilin/zapret2-openwrt](https://github.com/Dushnilin/zapret2-openwrt) (`.apk` с проверкой подписи и отдельным подтверждением для локальных APK v1.0.9 с закреплёнными SHA-256 и `.ipk`) со взаимным исключением с `nfqws*-keenetic`:
  - Загрузка `blobs`, `lua` и списков из [Flowseal/zapret-discord-youtube](https://github.com/Flowseal/zapret-discord-youtube) с маппингом на файлы LuCI:
    - `list-google.txt` → `zapret-hosts-google.txt` (*Google hostname entries*)
    - `list-general.txt` → `zapret-hosts-user.txt` (*User hostname entries*)
    - `list-exclude.txt` → `zapret-hosts-user-exclude.txt` (*User excluded hostname entries*)
    - `ipset-exclude.txt` → `zapret-ip-exclude.txt` (*Excluded IP entries*)
    - `.service/ipset-service.txt` (~530 КБ) → `cust4.txt` (*Custom file #4*, чтобы `User IP entries` оставался лёгким для ручных IP)
    - `list-general-user.txt` / `list-exclude-user.txt` → `cust1.txt` / `cust2.txt`
  - Автоконвертация Windows `.bat`-стратегий Flowseal в OpenWrt UCI (`NFQWS2_PORTS_TCP`, `NFQWS2_PORTS_UDP`, `NFQWS2_OPT`) с поддержкой Game Filter и автоматической синхронизацией `/opt/zapret2/sync_config.sh`
  - **Готовый сбалансированный конфиг (`2 → 10` / `menu z2-auto`)**: полностью автоматическая настройка — раздельные профили без дублей:
    - `googlevideo.com,gvt1.com`: `yt_cdn_observe` + `tls_watchdog` (`750 мс` по умолчанию, настраивается) + `fake` с реальным 665B `tls_clienthello_custom.bin` (`yt_google`, `badsum`, `repeats=2`) + `multidisorder:pos=midsld` + `NFQWS2_PORTS_TCP_KEEPALIVE="443"`
    - `zapret-hosts-google.txt`: `stun_fake` + `tls_max` + `multisplit:pos=1:seqovl=664` и точечный `drop` на YouTube QUIC (`UDP 443`)
    - `<HOSTLIST>` / `<HOSTLIST_NOAUTO>`: обход TCP `80,443` (`stun_fake` + `tls_max`), QUIC (`quic_google`), порты `2053,2083,2087,2096,8443` (`tls_google` + `seqovl=681`) и Discord Voice/STUN (`19294-19344,50000-50100`, `discord_udp`)
  - Встроенный **редактор списков (`2 → 7`)**: поиск, добавление, удаление, просмотр целиком / через `less` и редактирование в **`nano`** (с автоустановкой)
  - Быстрый доступ к **`https-dns-proxy` (`2 → 8`)** и **`Fix YouTube` (`2 → 9`)**
- **`3. Ключи apk (OpenWrt 25.xx)`** — проверка SHA-256 трёх ключей NFQWS, обновление и удаление старой обёртки из /etc/profile по подтверждению. LuCI автоматически не изменяется.
- **`4. Зеркала OpenWrt (opkg / apk)`** — переключение официальных фидов (`distfeeds`) на зеркала (`downloads.openwrt.org`, `mirror.ps.kz`, `ftp.gwdg.de`, `TUNA`, `Aliyun`, `BFSU`, `SJTU` или свой URL) с бэкапом и проверкой индекса

### Стратегии, списки и YouTube (`5..12`)
- **`5. Выбор стратегии (nfqws / nfqws2)`** — выбор любой из 51+ стратегий с автоадаптацией путей `/opt/etc/...` → `/etc/...`, определением `ISP_INTERFACE` / `IPV6_ENABLED` и автозагрузкой всех `.bin`, `.lua` и `.list`
- **`6. Fix YouTube (GGC / QUIC / Circular / WSSize / Без fake)`** — комплексный обход проблем с загрузкой видео и застрявшими кэшами GGC (адаптировано отдельно под `nfqws2-keenetic` и `zapret2` с очисткой дублей и приоритетом профиля):
  - Блокировка QUIC (`UDP/443 → reject` в `nftables`) для принудительного отката на TCP *(для телефонов лучше оставлять выключенной)*
  - Блокировка проблемных GGC-кэшей через `NXDOMAIN` в `dnsmasq`
  - Профиль **`Circular Lite`** (`6 → 9`): `--in-range=-d50 --out-range=-d50`, `seqovl=1`, `ip_autottl` и дамп `tls_clienthello_www_google_com.bin`
  - Профиль **`Circular`** (`6 → 6`): 6 вариантов `hostfakesplit` с автоперебором при сбое
  - Профиль **`WSSize / wssize_fixer`** (`6 → 8`): `wssize_fixer:wsize=1:scale=1` + `NFQWS2_PORTS_TCP_KEEPALIVE="443"` в `zapret2`
  - Профиль **`GooglevideoWS`** (`6 → 15`): связка `wssize-compensate.lua` + `wssize-retry.lua` из Flowseal 2.0 (для провайдеров, где режется окно/первые пакеты `googlevideo.com`)
  - Профиль **`Zero64`** (`6 → 16`): лёгкий профиль с 64-байтным нулевым фейком (`zero64`, `badsum`, `ip_id=rnd`) + `multidisorder:pos=midsld` без троттлинга окна
  - Профиль **`Без fake`** (`6 → 7`): `multidisorder` + `quic drop`
  - **Отключение IPv6 в LAN (`6 → 11`)** (`RA` / `DHCPv6` / `NDP-Proxy` с сохранением бэкапа) — устраняет обрывы длинных видео на Smart TV
  - **Автонаблюдатель YouTube CDN (`6 → 12`, `yt-cdn-observe.lua`)** — в реальном времени отслеживает зависающие `*.googlevideo.com` и добавляет их IP в `youtube-cdn-ip.list`
  - **Fail-fast для зависших GGC (`6 → 13`, `tls-watchdog.lua`)** — принудительно сбрасывает зависший кэш (`TCP RST`) через заданный таймер (`300 / 500 / 750 / 1000 / 1100 мс` или автоподбор по `curl time_appconnect`)
  - **Блокировка мёртвых GGC IP в `nftables` (`6 → 14`, `99-ggc-block.nft`)** — мгновенный `TCP RST` / `ICMP unreachable` для конкретных IP из `events.log` или введённых вручную
  - **Зарубежные GGC через WARP + Watchdog (`6 → 17` / `14 → 7`)** — полная автонастройка WARP (проверка модулей, `/lib/netifd/proto/*.sh` и утилит `awg`/`wg`, установка `kmod-amneziawg` + `amneziawg-tools` или fallback на WireGuard, `warpscout`, регистрация аккаунта, создание UCI-интерфейса с `route_allowed_ips=0`, добавление в firewall `wan`, безопасный `ubus call network reload` без сброса `br-lan`/`wan`, автоподъём `DOWN`-интерфейса, проверка туннеля и прерывание без включения маршрутов/Watchdog при недоступности endpoint), автоопределение зарубежных подсетей GGC (`ip-api.com` → `ipinfo.io` → `api.country.is` → офлайн-фильтр Google) и `cron`-мониторинг (`/usr/bin/warp-watchdog.sh`)
- **`7. Game Filter (1024-65535)`** для `nfqws2` (`menu 7` / `menu game`)
- **`8. Обновить IPSet List`** (Flowseal, стандартный `nfqws-keenetic`, `rndnaame/nfqws-menu`, `ggc.list`, `ipset_as.list`, `ipset_cf_full.list`, `ipset_discord.list`)
- **`9. Загрузить rkn.list (125k+)`** и **`10. Обход блокировки DoT/DoH`** в `NFQWS_ARGS_CUSTOM`
- **`11. Смена активных fake:blob`**
- **`12. Обновление /etc/hosts (+ превью YT)`** — обновление по секциям (`#githubusercontent`, `#telegram` и др.) с перезагрузкой `dnsmasq`, а также **подбор и закрепление живого IP для превью YouTube (`i.ytimg.com`..`i9.ytimg.com`)** по DNS и резервному пулу `youtube.com` (`12 → 55` / `66`)

### Проверка и автоподбор (`13`)
- **`13. Тест сайтов, YouTube CDN и автоподбор стратегий`** (`menu 13` / `menu diag`):
  - **Быстрая проверка (`13 → 1`)**: статус `nfqws` / `nfqws2`, `zapret2`, `https-dns-proxy (DoH)`, модулей `NFQUEUE`, тест доступности сайтов (YouTube, GoogleVideo, Discord, Cloudflare, GitHub и др.) и тест YouTube CDN
  - **Автоподбор (`13 → 2`)**: работает для **обоих движков** — перебирает стратегии `rndnaame/nfqws-menu` для `nfqws`/`nfqws2` и автоматически адаптирует `.bat`-стратегии `Flowseal` для `zapret2` (с сохранением и откатом исходного UCI при отмене или неудаче)

### Утилиты (`14..17`) и Сервис (`S`, `77`, `88`, `99`)
- **`14. warpscout`** — установка, регистрация WARP, сканирование эндпоинтов, `find-junk`, применение в OpenWrt UCI (`wireguard` / `amneziawg` + `firewall`), проверка туннеля, а также **маршрутизация зарубежных GGC через WARP + Watchdog (`14 → 7`)**
- **`15. TG WS Proxy`** из `Zapret-Manager` — `sTGWS` (beta), `SOCKS5 (Go, :2080)`, `Rust (:2443)`, `MTProto (:1443)`
- **`16. dpi-detector`** — установка, запуск, обновление и удаление
- **`17. AmneziaWG`** — установка `kmod-amneziawg`, `amneziawg-tools`, `luci-proto-amneziawg`
- **`S` (Сервис):** обновление пакетов, починка `opkg`/`apk`, проверка `kmod` NFQUEUE, рестарт служб, **FIX для Flow Offloading (`firewall4`)** (`S → 5`), бэкап/восстановление конфигов в `tar.gz` (`S → 6/7`), очистка логов `/var/log/nfqws*.log` (`S → 8`), смена зеркал OpenWrt (`S → 9`), настройка зеркал GitHub (`S → 10`)
- **`77`:** смена языка интерфейса (`RU` / `EN`)
- **`88`:** удаление пакетов
- **`99`:** сброс кэша и самообновление скрипта из `rock12/nfqws-menu-openwrt` с проверкой синтаксиса `sh -n` и целостности

---

## Зависимости на OpenWrt

### OpenWrt ≤ 24.10 (`opkg`)
```sh
opkg update
opkg install curl wget-ssl ca-certificates
opkg remove wget-nossl 2>/dev/null || true
```

### OpenWrt 25.xx / Snapshot (`apk`)
```sh
apk update
apk add curl wget-ssl ca-certificates
apk del wget-nossl 2>/dev/null || true
```

---

## Установка и запуск тестовой версии 1.0.80

Команды ниже используют ветку `openwrt-reliability`. Ветка `main` остаётся стабильной. Пункт 99 в старой версии не переключает ветку.

**Универсальная команда с авто-перебором зеркал (если GitHub заблокирован):**
```sh
mkdir -p /etc/nfqws-menu && for u in "https://cdn.jsdelivr.net/gh/rock12/nfqws-menu-openwrt@openwrt-reliability/nfqws-menu.sh" "https://gcore.jsdelivr.net/gh/rock12/nfqws-menu-openwrt@openwrt-reliability/nfqws-menu.sh" "https://fastly.jsdelivr.net/gh/rock12/nfqws-menu-openwrt@openwrt-reliability/nfqws-menu.sh" "https://ghproxy.net/https://raw.githubusercontent.com/rock12/nfqws-menu-openwrt/openwrt-reliability/nfqws-menu.sh" "https://raw.githubusercontent.com/rock12/nfqws-menu-openwrt/openwrt-reliability/nfqws-menu.sh"; do wget -O /etc/nfqws-menu/nfqws-menu.sh "$u" 2>/dev/null && grep -q 'SCRIPT_VERSION=' /etc/nfqws-menu/nfqws-menu.sh && break; done && chmod +x /etc/nfqws-menu/nfqws-menu.sh && sh /etc/nfqws-menu/nfqws-menu.sh
```

**Через jsDelivr (предпочтительно):**
```sh
mkdir -p /etc/nfqws-menu && wget -O /etc/nfqws-menu/nfqws-menu.sh https://cdn.jsdelivr.net/gh/rock12/nfqws-menu-openwrt@openwrt-reliability/nfqws-menu.sh && chmod +x /etc/nfqws-menu/nfqws-menu.sh && sh /etc/nfqws-menu/nfqws-menu.sh
```

**Резервные зеркала (если основной jsDelivr или GitHub не открываются):**
```sh
# Через Gcore jsDelivr:
mkdir -p /etc/nfqws-menu && wget -O /etc/nfqws-menu/nfqws-menu.sh https://gcore.jsdelivr.net/gh/rock12/nfqws-menu-openwrt@openwrt-reliability/nfqws-menu.sh && chmod +x /etc/nfqws-menu/nfqws-menu.sh && sh /etc/nfqws-menu/nfqws-menu.sh

# Через ghproxy.net:
mkdir -p /etc/nfqws-menu && wget -O /etc/nfqws-menu/nfqws-menu.sh https://ghproxy.net/https://raw.githubusercontent.com/rock12/nfqws-menu-openwrt/openwrt-reliability/nfqws-menu.sh && chmod +x /etc/nfqws-menu/nfqws-menu.sh && sh /etc/nfqws-menu/nfqws-menu.sh
```

**С GitHub raw:**
```sh
mkdir -p /etc/nfqws-menu && wget -O /etc/nfqws-menu/nfqws-menu.sh https://raw.githubusercontent.com/rock12/nfqws-menu-openwrt/openwrt-reliability/nfqws-menu.sh && chmod +x /etc/nfqws-menu/nfqws-menu.sh && sh /etc/nfqws-menu/nfqws-menu.sh
```

При первом запуске создаётся ссылка `/usr/bin/menu`, после чего меню вызывается командой:

```sh
menu              # интерактивное меню
menu 1            # установка nfqws / nfqws2 / web / https-dns-proxy
menu 2            # меню zapret2 + LuCI и Flowseal (алиас: menu z2 / zapret2)
menu z2-auto      # автонастройка zapret2 (4K YouTube + Discord + сайты)
menu 3            # ключи apk для OpenWrt 25.xx (алиас: menu apk-fix)
menu 4            # смена зеркал OpenWrt (алиас: menu mirrors)
menu 5            # выбор стратегии nfqws / nfqws2 (алиас: menu strategy)
menu 6            # Fix YouTube: GGC / QUIC / Circular / WSSize / Без fake (алиас: menu yt / youtube)
menu 7            # Game Filter для nfqws2 (алиас: menu game)
menu 8            # обновить IPSet List (алиас: menu ipset)
menu 9            # загрузить rkn.list (алиас: menu rkn)
menu 10           # обход блокировки DoT/DoH (алиас: menu doh)
menu 11           # смена активных fake:blob (алиас: menu blob)
menu 12           # обновление /etc/hosts + подбор IP для превью YT (алиас: menu hosts)
menu 13           # проверка сайтов, YouTube CDN и автоподбор (алиас: menu diag / test)
menu 14           # запуск warpscout (алиас: menu warp / warpscout)
menu 15           # запуск TG WS Proxy (алиас: menu tg / tgws)
menu 16           # запуск dpi-detector (алиас: menu dpi)
menu 17           # установка AmneziaWG (алиас: menu awg)
menu hdp          # настройка DNS over HTTPS (алиас: menu doh-proxy)
menu S            # сервисные утилиты (FIX Flow Offloading, бэкапы, логи)
menu 77           # смена языка интерфейса (RU / EN)
menu 99           # самообновление скрипта и сброс кэша
menu help         # справка по всем командам
```

---

## Быстрая автонастройка YouTube 4K + Discord + сайты (`zapret2`)

В скрипт встроен готовый автоматический пресет для `zapret2`, который настраивает всю связку за один шаг (без ручного редактирования конфигов).

### Вариант 1. Если `menu` уже установлен на роутере
1. Если GitHub заблокирован у вашего провайдера — сначала включите зеркала в **`S → 10`** (например, `jsDelivr` первым или `ghproxy.net`).
2. Обновите скрипт до актуальной версии:
   ```sh
   menu 99
   ```
3. Запустите автонастройку одной командой (или через меню **`2 → 10`**):
   ```sh
   menu z2-auto
   ```
4. Если на роутере включён **Flow Offloading** в `/etc/config/firewall`, скрипт предупредит об этом — согласитесь на автоприменение FIX или включите его в **`S → 5`** (иначе пакеты пойдут мимо `NFQUEUE`, и `zapret2`/`nfqws` не сможет обрабатывать трафик после handshake).

### Вариант 2. Установка с нуля на чистый OpenWrt
1. Установите зависимости (`curl`, `wget-ssl`, `ca-certificates` — см. раздел «Зависимости на OpenWrt» выше) и запустите скрипт универсальной командой с перебором зеркал из раздела «Установка и запуск».
2. *(Опционально, если GitHub не открывается)* В меню зайдите в **`S → 10`** и выберите режим зеркал (`2` — `jsDelivr`, либо `3` — `ghproxy.net`).
3. В главном меню выберите **`2`** (`zapret2 + LuCI`) → **`1`** (`Установить / переустановить zapret2 + LuCI`).
4. После установки в том же меню **`2`** выберите **`10`** (`Готовый сбалансированный конфиг`).

### Что именно настраивается автоматически
- Загружаются списки Flowseal (`zapret-hosts-google.txt`, `zapret-hosts-user.txt`, `zapret-hosts-user-exclude.txt`), блобы (`tls_clienthello_custom.bin`, `tls_clienthello_www_google_com.bin`, `tls_clienthello_max_ru.bin`, `quic_initial_www_google_com.bin`, `stun.bin`) и Lua-модули (`yt-cdn-observe.lua`, `tls-watchdog.lua`).
- В UCI `/etc/config/zapret2` выставляются `NFQWS2_PORTS_TCP_KEEPALIVE="443"`, расширенные TCP/UDP порты (включая `2053,2083,2087,2096,8443` и Discord Voice `19294-19344,50000-50100`) и `NFQWS2_OPT`:
  - **`googlevideo.com,gvt1.com`**: `yt_cdn_observe` + `tls_watchdog:timeout=750` + `fake` (`yt_google` из `tls_clienthello_custom.bin`, `badsum`, `repeats=2`) + `multidisorder:pos=midsld`;
  - **`zapret-hosts-google.txt`**: `stun_fake` + `tls_max` + `multisplit:pos=1:seqovl=664` + точечный `drop` для YouTube QUIC (`UDP 443`);
  - **Общие сайты и Discord**: `<HOSTLIST>` (`80,443`), `<HOSTLIST_NOAUTO>` (`QUIC 443`), порты Cloudflare/Discord и `discord_ip_discovery`/`stun`.
- Вызывается `/opt/zapret2/sync_config.sh` и перезапускается `/etc/init.d/zapret2`.

### Если нужно докрутить под своего провайдера (`6. Fix YouTube`)
Если базовый пресет (`2 → 10`) завёл не все видео или ролики стартуют медленно — откройте **`6. Fix YouTube`** (`menu yt`) и пробуйте по шагам:
1. **Какой профиль YouTube выбрать (взаимоисключающие, можно переключать и откатывать через `6 → 10`):**
   - **`6 → 16` (`Zero64`)** — попробуйте первым, если стандартный `yt_google` не пробивает: 64-байтный нулевой фейк (`badsum`, `ip_id=rnd`) + `multidisorder:pos=midsld` без троттлинга окна.
   - **`6 → 15` (`GooglevideoWS`)** — если видео грузит только первые 16–20 КБ и встаёт (режется TCP-окно): связка `wssize-compensate.lua` + `wssize-retry.lua` из Flowseal 2.0.
   - **`6 → 9` (`Circular Lite`)** — автоподбор из 4 стратегий (`fake` + `seqovl` + `autottl`) при проблемах с конкретными GGC.
   - **`6 → 6` (`Circular`)** — тяжёлый автоподбор из 6 вариантов `hostfakesplit` (если остальные не помогли).
   - **`6 → 7` (`Без fake`)** — только `multidisorder` + `drop QUIC`, если провайдер/ТСПУ жёстко режет любые фейки.
2. **Таймер отсечки мёртвых GGC (`6 → 13`, `tls-watchdog.lua`)**: при зависании GGC сбрасывает соединение (`TCP RST`), чтобы плеер сразу переключился на живой сервер. Выберите **`300 / 500 / 750 / 1000 / 1100 мс`** (для мобильного/высокого пинга ставьте `1000–1100 мс`, для быстрого оптоволокна — `300–750 мс`) или запустите **автоподбор по `curl time_appconnect`**.
3. **Автонаблюдатель CDN (`6 → 12`, `yt-cdn-observe.lua`) и жёсткая блокировка GGC IP (`6 → 14`)**: наблюдатель сам собирает зависшие `*.googlevideo.com` в `/tmp/nfqws2-yt-observe/events.log` и `youtube-cdn-ip.list`. Пунктом **`6 → 14`** можно забрать проблемные IP из лога в `/etc/nftables.d/99-ggc-block.nft` (`TCP RST`).
4. **Обрывы длинных видео на Smart TV (`6 → 11`)**: отключает раздачу IPv6 в LAN (`RA` / `DHCPv6` / `NDP-Proxy`, с сохранением бэкапа и откатом в 1 клик).
5. **Зарубежные GGC-кэши через WARP + Watchdog (`6 → 17` или `14 → 7` в `warpscout`)**: направляет только зарубежные подсети Google/GGC через WARP-интерфейс (`warp` / `warp0`, автоматически выставляя `route_allowed_ips=0`, чтобы весь остальной трафик шёл через `nfqws` / `nfqws2` / `zapret2`). При запуске пунктов `1`, `2` (добавление/замена маршрутов), `3` и `7` автоматически проверяется готовность AmneziaWG/WireGuard (модуль ядра, `/lib/netifd/proto/*.sh`, `awg`/`wg`), при необходимости ставятся пакеты, `warpscout`, `curl`, регистрируется WARP-аккаунт, подбирается endpoint, создаётся UCI-интерфейс, добавляется зона firewall `wan` (NAT), выполняется безопасный `ubus call network reload` (не сбрасывает `br-lan`/`wan` и SSH), поднимается существующий `DOWN`-интерфейс с ожиданием выхода из `pending` и проверяется туннель. Если интерфейс не поднимается или рабочий endpoint не найден, настройка прерывается с диагностикой **без включения маршрутов GGC и Watchdog**, чтобы не сломать YouTube:
   - **Пункт `1` (рекомендуется)** — при необходимости автоматически поднимает и проверяет WARP-туннель с нуля, собирает IP из списков автонаблюдателя (`youtube-cdn-ip.list`, `events.log`) и DNS (`nslookup`), отбирает зарубежные `/16`-подсети (не `RU`) через цепочку GeoIP с автоматическим fallback (`ip-api.com` → `ipinfo.io` → `api.country.is` → офлайн-фильтр известных зарубежных префиксов Google), объединяет с базовыми (`74.125.0.0/16 173.194.0.0/16 172.217.0.0/16`) и **сразу применяет маршруты без лишних вопросов**, после чего ставит `/usr/bin/warp-watchdog.sh` в `cron` (каждые 5 минут).
   - **Пункт `2`** — ручная замена, добавление (`+ <CIDR>`) или удаление маршрутов GGC без переустановки Watchdog (перед применением маршрутов проверяет, что WARP-туннель поднят и отвечает).
   - **Пункт `7`** — интерактивный сканер подсетей GGC: показывает найденные `/16` с указанием страны/провайдера и даёт выбрать нужные номера (или `all` — все зарубежные).
   - **Пункты `3–6`** — управление Watchdog, ручная проверка туннеля (`curl --interface`) и смена endpoint через `warpscout`/`rrws` (**с автоматическим откатом на прежний endpoint**, если новый не прошёл проверку туннеля), просмотр `logread -e warp-watchdog` и полный откат.
6. **Не грузятся превью (`12 → 55`)**: подбирает и закрепляет живой IP для `i.ytimg.com`..`i9.ytimg.com` в `/etc/hosts`.
7. **Проверка результата (`13 → 1`)**: быстрый тест сайтов, YouTube и CDN прямо с роутера.

---

## Совместимость с другими пакетами на роутере

- **`forkop`:** в актуальных версиях `forkop` DPI-дурилки вырезаны, поэтому по `NFQUEUE` он не конфликтует с `zapret2`/`nfqws2`. (На OpenWrt 25+ `apk` при установке `https-dns-proxy` может потребоваться убрать конфликт `!https-dns-proxy` в `/lib/apk/db/installed`, если он прописан в метаданных `forkop`.)
- **`podkop` / `netshift` / `ssclash`:**
  - Они сами перехватывают DNS (порт `53` / `fake-ip`), поэтому **не включайте одновременно `https-dns-proxy`** (`force_dns='1'`).
  - Разделяйте списки и интерфейсы: домены, идущие через VPN, не добавляйте в списки `zapret2`/`nfqws2`, а в `ISP_INTERFACE` / `OPENWRT_WAN4` указывайте только физический `wan` (не `tun0`).
- **Второй DPI-обход** (`zapret`, `byedpi`, `nfqws` + `zapret2`): одновременно держать включёнными нельзя — они конфликтуют по `NFQUEUE` и меткам `fwmark`.

---

## Отличия от версии для Keenetic / Entware

| Компонент | Keenetic / Entware | OpenWrt |
| --- | --- | --- |
| Формат меню | Несколько скриптов | Один автономный `nfqws-menu.sh` |
| Пакетный менеджер | `opkg` (`/opt/etc/opkg`) | `opkg` (`/etc/opkg`) или `apk` (`/etc/apk`) |
| Конфиги nfqws | `/opt/etc/nfqws*/nfqws*.conf` | `/etc/nfqws*/nfqws*.conf` |
| Списки, blobs и lua | `/opt/etc/nfqws2/lists`, `blobs`, `lua` | `/etc/nfqws2/lists`, `blobs`, `lua` |
| Службы | `/opt/etc/init.d/S51nfqws*` | `/etc/init.d/nfqws-keenetic`, `nfqws2-keenetic`, `zapret2` |
| Hosts | `ndmc -c ip host` | `/etc/hosts` (по секциям) + `dnsmasq reload` |
| WARP (warpscout) | `ndmc` / `awg-manager` | OpenWrt UCI (`wireguard` / `amneziawg` + `firewall`) |

---

## Авторы используемых проектов

- **rndnaame** — [nfqws-menu](https://github.com/rndnaame/nfqws-menu) (оригинальное меню, база стратегий, списков, `blobs` и `hosts`)
- **nfqws** — [nfqws-keenetic](https://github.com/nfqws/nfqws-keenetic), [nfqws2-keenetic](https://github.com/nfqws/nfqws2-keenetic), [nfqws-keenetic-web](https://github.com/nfqws/nfqws-keenetic-web) (пакеты `nfqws`/`nfqws2` и веб-панель для OpenWrt)
- **bol-van** — [zapret](https://github.com/bol-van/zapret) (движок `nfqws` / `nfqws2`)
- **Dushnilin** — [zapret2-openwrt](https://github.com/Dushnilin/zapret2-openwrt) (`zapret2` + `luci-app-zapret2` для OpenWrt)
- **Flowseal** — [zapret-discord-youtube](https://github.com/Flowseal/zapret-discord-youtube) (стратегии, `blobs`, `lua` и `ipset-service.txt`)
- **StressOzz** — [Zapret-Manager](https://github.com/StressOzz/Zapret-Manager) (`TG WS Proxy`, `https-dns-proxy` и FIX для Flow Offloading в `firewall4`)
- **vernette** — [warpscout](https://github.com/vernette/warpscout) (сканер эндпоинтов и параметров AmneziaWG для Cloudflare WARP)
- **Runnin4ik** — [dpi-detector](https://github.com/Runnin4ik/dpi-detector) (диагностика DPI)
- **Slava-Shchipunov** — [awg-openwrt](https://github.com/Slava-Shchipunov/awg-openwrt) (установка AmneziaWG на OpenWrt)
- **TG WS Proxy:**
  - **xyzmean** — `sTGWS` (`gitlab.com/xyzmean/brb`)
  - **d0mhate** — [-tg-ws-proxy-Manager-go](https://github.com/d0mhate/-tg-ws-proxy-Manager-go) (`SOCKS5 Go`)
  - **valnesfjord** — [tg-ws-proxy-rs](https://github.com/valnesfjord/tg-ws-proxy-rs) (`Rust`)
  - **spatiumstas** — [tg-ws-proxy-go](https://github.com/spatiumstas/tg-ws-proxy-go) (`MTProto`)
