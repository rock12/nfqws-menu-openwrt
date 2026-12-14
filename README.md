# NFQWS-MENU (OpenWrt Edition)

Порт интерактивного меню [rndnaame/nfqws-menu](https://github.com/rndnaame/nfqws-menu) под **OpenWrt** в одном автономном скрипте `nfqws-menu.sh` (поддерживаются `opkg` для OpenWrt ≤ 24.10 и `apk` для OpenWrt 25.xx / Snapshot).

## Возможности

- **Установка и управление `nfqws-keenetic` (v1), `nfqws2-keenetic` (v2), `nfqws-keenetic-web` (порт `:90`), `https-dns-proxy` (DNS over HTTPS с 14 пресетами из `Zapret-Manager`) и `zapret2 + LuCI` ([Dushnilin/zapret2-openwrt](https://github.com/Dushnilin/zapret2-openwrt) + автоконвертер `.bat`-стратегий, `blobs`, `lua` и `lists` из `Flowseal/zapret-discord-youtube`)**
- **Стратегии и списки:**
  - Выбор любой из 51 стратегии `nfqws1` / `nfqws2` с автоадаптацией путей `/opt/etc/...` → `/etc/...`, определением `ISP_INTERFACE` / `IPV6_ENABLED` и автозагрузкой всех `.bin`, `.lua` и `.list`
  - Обновление `ipset.list` (Flowseal, стандартный `nfqws-keenetic`, `rndnaame/nfqws-menu`, `ipset_as.list`, `ipset_cf_full.list`, `ipset_discord.list`)
  - Загрузка `rkn.list` (125k+ доменов)
  - Обход блокировки DoT/DoH в `NFQWS_ARGS_CUSTOM`
  - Смена активных `fake:blob`
  - Обновление `/etc/hosts` с выбором отдельных секций (`#githubusercontent`, `#telegram` и др.), просмотром и удалением + перезагрузка `dnsmasq`
  - **Игровая стратегия (Game Filter `1024-65535`)** для `nfqws2` (включение/выключение с автоподстановкой `gf_tls`/`gf_game`)
  - **FIX для Flow Offloading (`firewall4`)** в сервисном меню `S → 5` (из `Zapret-Manager`: переносит offload после 30 пакетов в `/usr/share/firewall4/templates/ruleset.uc`, чтобы `nfqws`/`nfqws2` работали при включённом SW/HW Flow Offloading)
  - **Проверка доступности и автоподбор стратегии** (`menu 13` / `menu diag`): тест YouTube, GoogleVideo, Discord, Cloudflare, GitHub и бенчмарк стратегий
  - **Бэкап/восстановление всех конфигов (`tar.gz`), очистка логов в RAM (`/var/log`) и проверка свободного места в `/overlay`** (в `menu S` и перед установкой)
  - **Самообновление скрипта** (`menu 99`) с проверкой синтаксиса `sh -n` и бэкапом
- **Утилиты:**
  - **`warpscout`** — установка, регистрация WARP, сканирование эндпоинтов, `find-junk`, применение в OpenWrt UCI (`wireguard` / `amneziawg` + `firewall`), проверка туннеля
  - **`TG WS Proxy`** из [StressOzz/Zapret-Manager](https://github.com/StressOzz/Zapret-Manager) — `sTGWS` (beta), `SOCKS5 (Go, :2080)`, `Rust (:2443)`, `MTProto (:1443)`
  - **`dpi-detector`** ([Runnin4ik/dpi-detector](https://github.com/Runnin4ik/dpi-detector)) — установка, запуск, обновление и удаление
  - **`AmneziaWG`** ([Slava-Shchipunov/awg-openwrt](https://github.com/Slava-Shchipunov/awg-openwrt)) — установка `kmod-amneziawg`, `amneziawg-tools`, `luci-proto-amneziawg` для OpenWrt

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

При первом запуске создаётся символическая ссылка `/usr/bin/menu`, после чего меню можно вызывать командой:

```sh
menu              # интерактивное меню
menu 1            # установка nfqws / nfqws2 / web
menu hdp          # настройка DNS over HTTPS (https-dns-proxy, алиас: menu doh-proxy)
menu 2            # выбор стратегии
menu 10           # игровая стратегия (Game Filter), алиас: menu game
menu 13           # проверка сайтов и автоподбор стратегии (алиас: menu diag)
menu warpscout    # запуск warpscout (алиас: menu warp)
menu tgws         # запуск TG WS Proxy (алиас: menu tg)
menu dpi          # запуск dpi-detector (алиас: menu 11)
menu awg          # установка AmneziaWG (алиас: menu 12)
menu S            # сервисные утилиты (индекс, kmod NFQUEUE, FIX Flow Offloading, рестарт)
menu 77           # смена языка интерфейса (RU / EN)
menu help         # справка по всем командам
```

---

## Отличия от версии для Keenetic / Entware

| Компонент | Keenetic / Entware | OpenWrt |
| --- | --- | --- |
| Формат меню | Несколько скриптов | Один автономный `nfqws-menu.sh` |
| Пакетный менеджер | `opkg` (`/opt/etc/opkg`) | `opkg` (`/etc/opkg`) или `apk` (`/etc/apk`) |
| Конфиги nfqws | `/opt/etc/nfqws*/nfqws*.conf` | `/etc/nfqws*/nfqws*.conf` |
| Списки, blobs и lua | `/opt/etc/nfqws2/lists`, `blobs`, `lua` | `/etc/nfqws2/lists`, `blobs`, `lua` |
| Службы | `/opt/etc/init.d/S51nfqws*` | `/etc/init.d/nfqws-keenetic`, `nfqws2-keenetic` |
| Hosts | `ndmc -c ip host` | `/etc/hosts` (по секциям) + `dnsmasq reload` |
| WARP (warpscout) | `ndmc` / `awg-manager` | OpenWrt UCI (`wireguard` / `amneziawg` + `firewall`) |

---

## Авторы используемых проектов

- **rndnaame** — [nfqws-menu](https://github.com/rndnaame/nfqws-menu) (оригинальное меню, база стратегий, списков, `blobs` и `hosts`)
- **nfqws** — [nfqws-keenetic](https://github.com/nfqws/nfqws-keenetic), [nfqws2-keenetic](https://github.com/nfqws/nfqws2-keenetic), [nfqws-keenetic-web](https://github.com/nfqws/nfqws-keenetic-web) (пакеты `nfqws`/`nfqws2` и веб-панель для OpenWrt)
- **bol-van** — [zapret](https://github.com/bol-van/zapret) (движок `nfqws` / `nfqws2`)
- **Dushnilin** — [zapret2-openwrt](https://github.com/Dushnilin/zapret2-openwrt) (`zapret2` + `luci-app-zapret2` для OpenWrt)
- **Flowseal** — [zapret-discord-youtube](https://github.com/Flowseal/zapret-discord-youtube) (стратегии и `ipset-service.txt`)
- **StressOzz** — [Zapret-Manager](https://github.com/StressOzz/Zapret-Manager) (логика меню `TG WS Proxy` и FIX для Flow Offloading в `firewall4`)
- **vernette** — [warpscout](https://github.com/vernette/warpscout) (сканер эндпоинтов и параметров AmneziaWG для Cloudflare WARP)
- **Runnin4ik** — [dpi-detector](https://github.com/Runnin4ik/dpi-detector) (диагностика DPI)
- **Slava-Shchipunov** — [awg-openwrt](https://github.com/Slava-Shchipunov/awg-openwrt) (установка AmneziaWG на OpenWrt)
- **TG WS Proxy:**
  - **xyzmean** — `sTGWS` (`gitlab.com/xyzmean/brb`)
  - **d0mhate** — [-tg-ws-proxy-Manager-go](https://github.com/d0mhate/-tg-ws-proxy-Manager-go) (`SOCKS5 Go`)
  - **valnesfjord** — [tg-ws-proxy-rs](https://github.com/valnesfjord/tg-ws-proxy-rs) (`Rust`)
  - **spatiumstas** — [tg-ws-proxy-go](https://github.com/spatiumstas/tg-ws-proxy-go) (`MTProto`)
