<div dir="ltr" align=center>

[**English 🇬🇧**](README.md) / [**Русский 🇷🇺**](README_ru.md)

</div>
<br>

<p align="center"><img src="https://raw.githubusercontent.com/hiddify/hiddify.com/main/docs/assets/hiddify-app-logo.svg" width=56% alt="Hiddify Lite" /></p>
<br>

# Hiddify Lite

**Независимый неофициальный community-форк [приложения Hiddify](https://github.com/hiddify/hiddify-app).**
Это не официальное приложение Hiddify: проект не связан с Hiddify и не одобрен им. На текущем этапе
публикуется только исходный код — сборок и релизов Hiddify Lite нет.

## О форке

- **Независимый community-форк.** Hiddify Lite основан на исходном коде приложения Hiddify и
  сохраняет его полную историю Git. Все возможности upstream остаются доступными.
- **Не официальный проект.** Ошибки, поведение и поддержка этого форка — не ответственность
  проекта Hiddify. Пожалуйста, не сообщайте о проблемах Hiddify Lite мейнтейнерам upstream.
- **Некоммерческий проект.** В нём нет рекламы, платных функций и пожертвований. Он развивается
  для личного и общественного использования.
- **Только исходники.** Сейчас репозиторий публикует только исходный код. Устанавливаемых сборок
  и релизов нет.

## Что такое Hiddify?

Hiddify — бесплатный прокси- и VPN-клиент для **Android, iOS, Windows, macOS и Linux** с открытым
исходным кодом и без рекламы, основанный на [sing-box](https://github.com/SagerNet/sing-box). Он
поддерживает почти все протоколы и форматы подписок, поэтому работает с любой панелью управления
прокси, включая [Hiddify Manager](https://github.com/hiddify/Hiddify-Manager).

Hiddify Lite начинается с этой кодовой базы. Возможности ниже относятся к upstream-основе и
перечислены здесь, чтобы был понятен объём форка.

## Основные возможности, унаследованные от upstream

- ✈️ **Одно приложение для всех устройств:** Android (телефоны и Android TV), iOS, Windows, macOS и Linux.
- 🎁 **Бесплатные профили:** подключайтесь без собственного сервера через встроенные бесплатные профили WARP и Psiphon.
- 🟡 **Множество протоколов:** VLESS, VMess, Trojan, Reality, Shadowsocks, Hysteria2, TUIC, WireGuard, SSH, AnyTLS и другие, а также новейшие возможности [Xray-core](https://github.com/XTLS/Xray-core) и sing-box, например [шифрование VLESS](https://github.com/hiddify/hiddify-sing-box/blob/v5/docs/hiddify/features/protocols/vless-encryption.en.md).
- 🔗 **Все форматы подписок:** sing-box, V2Ray (Base64 или обычные ссылки), Clash и Clash Meta, с автоматическим обновлением подписок.
- 🔍 **Автоматический выбор сервера:** приложение проверяет все серверы и выбирает самый быстрый; сервер можно выбрать и вручную.
- 🛡 **Дополнительная безопасность и обход блокировок прокси** для стран с жёсткой фильтрацией, с готовыми правилами для Ирана, Китая, России и других регионов.
- 🔀 **Режим VPN или прокси,** раздельная маршрутизация по приложениям на Android и раздача подключения другим устройствам в вашей сети.
- 📊 **Сведения о профиле:** сколько дней и трафика осталось по каждой подписке.
- 🌍 **30 языков,** тёмная и светлая темы.

## Отличия от upstream

Hiddify Lite добавляет следующее поверх базового upstream-коммита
`66c17f83a55233ef4a1c80a4606df811227cc210`:

| Коммит | Изменение |
|---|---|
| `8307d744` | Строки локализации для Priority, Lite и резервных копий (все 30 файлов локалей; переводы ещё в работе). |
| `3009bf5d` | Стратегия балансировки Priority и её тайминги в настройках. |
| `75a5ff73` | Сохранённый порядок Priority согласуется с профилем. |
| `8806fe1c` | Несколько сохранённых профилей могут работать как одна группа Priority. |
| `efddb083` | Подключение идёт через многопрофильную группу Priority. |
| `dfa9bcf5` | Управление порядком Priority и группой в настройках. |
| `f487d2f2` | PIN-блокировка полного интерфейса. |
| `d46dc9fc` | Зашифрованное резервное копирование и восстановление (архив `.hlb`). |
| `0ad730fe` | Приложение открывается на экране Lite за PIN. |
| `2d716c14` | Пункты Backup, Restore и PIN в настройках. |

`b177be7d` — служебный коммит: локальные сессии, ключи подписи и резервные копии игнорируются Git.

Коротко:

- **Priority** — стратегия балансировки и фиксированный порядок профилей, а также группа,
  позволяющая использовать несколько сохранённых профилей как одно подключение.
- **Lite UI** — упрощённый стартовый экран с доступом к полному интерфейсу по PIN.
- **Backup и restore** — зашифрованная резервная копия профилей и настроек в формате `.hlb`.

## Статус

Ранняя стадия разработки. Формат резервных копий, поведение Priority и интерфейс Lite могут
меняться без предупреждения. Официальных сборок Hiddify Lite пока нет — публикуется только
исходный код.

## Сборка из исходников

Требования: Flutter **3.38.5** (версия закреплена в `pubspec.yaml`) и инструменты платформы, под
которую вы собираете приложение.

```bash
flutter pub get
dart run build_runner build --delete-conflicting-outputs
dart run slang
flutter analyze
flutter test
```

Примечания:

- `dart run build_runner` и `dart run slang` генерируют код, который не хранится в репозитории,
  поэтому запустите их перед анализом и тестами.
- Приложение использует готовые библиотеки Hiddify Core закреплённых версий. Пересобирать нативное
  ядро из исходников для обычной сборки не требуется.
- В Linux для `flutter test` нужна системная библиотека SQLite (например, пакет `libsqlite3-dev`
  в Debian и Ubuntu).
- Перечисленные команды проверены для анализа и тестов. Сборка установочных пакетов для всех
  платформ в этом форке не проверялась и не обещается.

## Лицензия

Hiddify Lite сохраняет лицензию upstream: **GNU General Public License v3 с дополнительными
условиями**; см. [LICENSE.md](LICENSE.md). Лицензия не изменена относительно upstream. Проект не
толкует дополнительные условия и не пересказывает их: читайте текст лицензии, а по неясным
вопросам обращайтесь к проекту upstream.

## Благодарности

Hiddify Lite не существовал бы без проекта Hiddify и его участников. Форк основан на их работе;
изменения, перечисленные выше, сделаны в форке. Спасибо также проектам, благодаря которым работает
приложение:

- [Hiddify](https://github.com/hiddify/hiddify-app)
- [sing-box](https://github.com/SagerNet/sing-box)
- [Xray](https://github.com/XTLS/Xray-core)
- [sing-box для Android](https://github.com/SagerNet/sing-box-for-android)
- [sing-box для Apple](https://github.com/SagerNet/sing-box-for-apple)
- [Clash](https://github.com/Dreamacro/clash)
- [Clash Meta](https://github.com/MetaCubeX/Clash.Meta)
- [FClash](https://github.com/Fclash/Fclash)
- Upstream-форк sing-box, [hiddify-sing-box](https://github.com/hiddify/hiddify-sing-box), с наработками этих проектов ([полный список](https://github.com/hiddify/hiddify-sing-box#credits)):
  - [shtorm-7/sing-box-extended](https://github.com/shtorm-7/sing-box-extended) with [connect-ip-go](https://github.com/shtorm-7/connect-ip-go), [sing-dns](https://github.com/shtorm-7/sing-dns) and [dnscrypt](https://github.com/shtorm-7/dnscrypt): AmneziaWG, WARP, Mieru, XHTTP, SDNS, mKCP, Sudoku, Bond
  - [Leadaxe/sing-box-lx](https://github.com/Leadaxe/sing-box-lx) and [utls-lx](https://github.com/Leadaxe/utls-lx)
  - [reF1nd/sing-box](https://github.com/reF1nd/sing-box)
  - [kyochikuto/sing-box-plus](https://github.com/kyochikuto/sing-box-plus): WARP scanner, TLS fragment
  - [starifly/sing-vmess](https://github.com/starifly/sing-vmess): VLESS encryption
  - [Diniboy1123/usque](https://github.com/Diniboy1123/usque) and [connect-ip-go](https://github.com/Diniboy1123/connect-ip-go): WARP MASQUE
  - [amnezia-vpn/amneziawg-go](https://github.com/amnezia-vpn/amneziawg-go): AmneziaWG
  - [WireGuard](https://git.zx2c4.com/wireguard-go)
  - [refraction-networking/utls](https://github.com/refraction-networking/utls) and [metacubex/utls](https://github.com/metacubex/utls): uTLS
  - [Psiphon-Labs/psiphon-tunnel-core](https://github.com/Psiphon-Labs/psiphon-tunnel-core) and [CluvexStudio/psiphon-tunnel-core](https://github.com/CluvexStudio/psiphon-tunnel-core): Psiphon
  - [CluvexStudio/Aether](https://github.com/CluvexStudio/Aether): Psiphon protocol choices
  - [patterniha/MITM-DomainFronting](https://github.com/patterniha/MITM-DomainFronting): CDN edge server names
  - [dnstt](https://www.bamsoftware.com/software/dnstt/) and [net2share/vaydns](https://github.com/net2share/vaydns): DNSTT, VayDNS
  - [masterking32/MasterDnsVPN](https://github.com/masterking32/MasterDnsVPN): MasterDNS
  - [getlantern/soar](https://github.com/getlantern/soar): Soar
  - [kianmhz/GooseRelayVPN](https://github.com/kianmhz/GooseRelayVPN): GooseRelay
  - [enfein/mieru](https://github.com/enfein/mieru): Mieru
  - [SUDOKU-ASCII/sudoku](https://github.com/SUDOKU-ASCII/sudoku): Sudoku
  - [TrustTunnel](https://github.com/TrustTunnel/TrustTunnel) and [xchacha20-poly1305/sing-trusttunnel](https://github.com/xchacha20-poly1305/sing-trusttunnel): TrustTunnel
  - [Tailscale](https://github.com/tailscale/tailscale)
  - [cretz/bine](https://github.com/cretz/bine): Tor
  - [xtaci/kcp-go](https://github.com/xtaci/kcp-go): mKCP
  - [quic-go](https://github.com/quic-go/quic-go)
  - [gVisor](https://github.com/google/gvisor)
  - [Pion](https://github.com/pion) and [kulikov0/headless-client](https://github.com/kulikov0/headless-client): call tunnel
  - [ameshkov/dnscrypt](https://github.com/ameshkov/dnscrypt): DNSCrypt
  - [pires/go-proxyproto](https://github.com/pires/go-proxyproto): PROXY protocol
  - [shadowsocks/simple-obfs](https://github.com/shadowsocks/simple-obfs): simple-obfs
  - [miekg/dns](https://github.com/miekg/dns): DNS
  - [GFW-knocker](https://github.com/GFW-knocker): WireGuard noise
  - [patterniha/Xray-core](https://github.com/patterniha/xray-core): finalmask `merge`, `oob`
  - [PoriyaVali/mirage](https://github.com/PoriyaVali/mirage): finalmask `mirage`
- [Шрифт Vazirmatn от Saber Rastikerdar](https://github.com/rastikerdar/vazirmatn)
- [Другие зависимости](./pubspec.yaml)

## Проект upstream и поддержка

- Исходный проект: <https://github.com/hiddify/hiddify-app>
- Релизы upstream (**оригинальное** приложение Hiddify, **не** сборки Hiddify Lite):
  <https://github.com/hiddify/hiddify-app/releases>
- Сообщество upstream: Telegram-каналы и другие контакты из README оригинального проекта. Они
  принадлежат оригинальному проекту, а не этому форку.
- Вопросы и ошибки самого Hiddify Lite: issue tracker этого репозитория (форка), а не upstream.
- Правила участия унаследованы от upstream: [CONTRIBUTING.md](./CONTRIBUTING.md).

Пожалуйста, не просите мейнтейнеров upstream поддерживать Hiddify Lite. О проблемах форка
сообщайте здесь, прикладывая логи и шаги воспроизведения.