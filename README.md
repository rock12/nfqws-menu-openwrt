# NFQWS-MENU (OpenWrt Edition)

Порт интерактивного меню [rndnaame/nfqws-menu](https://github.com/rndnaame/nfqws-menu) под **OpenWrt** в одном автономном скрипте `nfqws-menu.sh` (поддерживаются `opkg` для OpenWrt ≤ 24.10 и `apk` для OpenWrt 25.xx / Snapshot).

## Возможности

### NFQWS / NFQWS2 (`1..9`)
- **Установка и управление `nfqws-keenetic` (v1), `nfqws2-keenetic` (v2), `nfqws-keenetic-web` (порт `:90`) и `https-dns-proxy` (DNS over HTTPS с 14 пресетами из `Zapret-Manager`)**
- Выбор любой из 51 стратегии `nfqws1` / `nfqws2` с автоадаптацией путей `/opt/etc/...` → `/etc/...`, определением `ISP_INTERFACE` / `IPV6_ENABLED` и автозагрузкой всех `.bin`, `.lua` и `.list`
- Обновление `ipset.list` (Flowseal, стандартный `nfqws-keenetic`, `rndnaame/nfqws-menu`, `ipset_as.list`, `ipset_cf_full.list`, `ipset_discord.list`)
- Загрузка `rkn.list` (125k+ доменов) и обход блокировки DoT/DoH в `NFQWS_ARGS_CUSTOM`
- Смена активных `fake:blob` и обновление `/etc/hosts` по секциям (`#githubusercontent`, `#telegram` и др.) с перезагрузкой `dnsmasq`
- **Game Filter (`1024-65535`)** для `nfqws2` (`menu 8` / `menu game`)
- **Проверка доступности и автоподбор стратегии** (`menu 9` / `menu diag`):
  - **Быстрая проверка (`9 → 1`)**: статус `nfqws` / `nfqws2`, `zapret2`, `https-dns-proxy (DoH)`, модулей `NFQUEUE` и доступности YouTube, GoogleVideo, Discord, Cloudflare, GitHub
  - **Автоподбор (`9 → 2`)**: работает для **обоих движков** — перебирает стратегии `rndnaame/nfqws-menu` для `nfqws`/`nfqws2` и автоматически адаптирует `.bat`-стратегии `Flowseal` для `zapret2` (с сохранением и откатом исходного UCI при отмене или неудаче)

### ZAPRET2 + LuCI (`10`)
- Установка/удаление **`zapret2` + `luci-app-zapret2`** из релизов [Dushnilin/zapret2-openwrt](https://github.com/Dushnilin/zapret2-openwrt) (`.apk` с ключом `zapret2-dushnilin.pub` и `.ipk`) со взаимным исключением с `nfqws*-keenetic`
- Загрузка `blobs`, `lua` и списков из [Flowseal/zapret-discord-youtube](https://github.com/Flowseal/zapret-discord-youtube) с маппингом на файлы LuCI:
  - `list-google.txt` → `zapret-hosts-google.txt` (*Google hostname entries*)
  - `list-general.txt` → `zapret-hosts-user.txt` (*User hostname entries*)
  - `list-exclude.txt` → `zapret-hosts-user-exclude.txt` (*User excluded hostname entries*)
  - `ipset-exclude.txt` → `zapret-ip-exclude.txt` (*Excluded IP entries*)
  - `.service/ipset-service.txt` (~530 КБ) → `cust4.txt` (*Custom file #4*, чтобы `User IP entries` оставался лёгким для ручных IP)
  - `list-general-user.txt` / `list-exclude-user.txt` → `cust1.txt` / `cust2.txt`
- Автоконвертация Windows `.bat`-стратегий Flowseal в OpenWrt UCI (`NFQWS2_PORTS_TCP`, `NFQWS2_PORTS_UDP`, `NFQWS2_OPT`) с поддержкой Game Filter
- Встроенный **редактор списков (`10 → 7`)**: поиск, добавление, удаление, просмотр целиком / через `less` и редактирование в **`nano`** (с автоустановкой)
- Встроенный пункт **`10 → 8`** для установки и настройки **`https-dns-proxy` (DoH)**

### Утилиты (`11..14`) и Сервис (`S`, `77`, `88`, `99`)
- **`11. warpscout`** — установка, регистрация WARP, сканирование эндпоинтов, `find-junk`, применение в OpenWrt UCI (`wireguard` / `amneziawg` + `firewall`), проверка туннеля
- **`12. TG WS Proxy`** из `Zapret-Manager` — `sTGWS` (beta), `SOCKS5 (Go, :2080)`, `Rust (:2443)`, `MTProto (:1443)`
- **`13. dpi-detector`** — установка, запуск, обновление и удаление
- **`14. AmneziaWG`** — установка `kmod-amneziawg`, `amneziawg-tools`, `luci-proto-amneziawg`
- **`S` (Сервис):** обновление пакетов, починка `opkg`/`apk`, проверка `kmod` NFQUEUE, рестарт служб, **FIX для Flow Offloading (`firewall4`)** (`S → 5`), бэкап/восстановление конфигов в `tar.gz` (`S → 6/7`), очистка логов `/var/log/nfqws*.log` (`S → 8`), проверка места в `/overlay`
- **`99`:** сброс кэша и самообновление скрипта из `rock12/nfqws-menu-openwrt` с проверкой `sh -n`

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

## Установка и запуск

**Через jsDelivr (предпочтительно):**
```sh
mkdir -p /etc/nfqws-menu && wget -O /etc/nfqws-menu/nfqws-menu.sh https://cdn.jsdelivr.net/gh/rock12/nfqws-menu-openwrt@main/nfqws-menu.sh && chmod +x /etc/nfqws-menu/nfqws-menu.sh && sh /etc/nfqws-menu/nfqws-menu.sh
```

**С GitHub raw:**
```sh
mkdir -p /etc/nfqws-menu && wget -O /etc/nfqws-menu/nfqws-menu.sh https://raw.githubusercontent.com/rock12/nfqws-menu-openwrt/main/nfqws-menu.sh && chmod +x /etc/nfqws-menu/nfqws-menu.sh && sh /etc/nfqws-menu/nfqws-menu.sh
```

При первом запуске создаётся ссылка `/usr/bin/menu`, после чего меню вызывается командой:

```sh
menu              # интерактивное меню
menu 1            # установка nfqws / nfqws2 / web / https-dns-proxy
menu hdp          # настройка DNS over HTTPS (алиас: menu doh-proxy)
menu 2            # выбор стратегии nfqws
menu 8            # Game Filter для nfqws2 (алиас: menu game)
menu 9            # проверка служб/сайтов и автоподбор для nfqws и zapret2 (алиас: menu diag)
menu 10           # меню zapret2 + LuCI и Flowseal (алиас: menu z2 / zapret2)
menu 11           # запуск warpscout (алиас: menu warp / warpscout)
menu 12           # запуск TG WS Proxy (алиас: menu tg / tgws)
menu 13           # запуск dpi-detector (алиас: menu dpi)
menu 14           # установка AmneziaWG (алиас: menu awg)
menu S            # сервисные утилиты (FIX Flow Offloading, бэкапы, логи)
menu 77           # смена языка интерфейса (RU / EN)
menu 99           # самообновление скрипта и сброс кэша
menu help         # справка по всем командам
```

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
