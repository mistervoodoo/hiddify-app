<div dir="ltr" align=center>

[**English 🇬🇧**](README.md) / [**Русский 🇷🇺**](README_ru.md)

</div>
<br>

<p align="center"><img src="https://raw.githubusercontent.com/hiddify/hiddify.com/main/docs/assets/hiddify-app-logo.svg" width=56% alt="Hiddify Lite" /></p>
<br>

# Hiddify Lite

**An independent, unofficial community fork of the [Hiddify app](https://github.com/hiddify/hiddify-app).**
It is not the official Hiddify application, is not affiliated with the Hiddify project, and is not
endorsed by it. Only the source code is published at this stage: there are no Hiddify Lite builds and
no Hiddify Lite releases.

## About this fork

- **Independent community fork.** Hiddify Lite is built on the source of the Hiddify app and keeps
  its full Git history. All upstream features remain available.
- **Not official.** Bugs, behaviour and support for this fork are not the responsibility of the
  Hiddify project. Please do not report Hiddify Lite problems to the upstream maintainers.
- **Non-commercial.** The project has no ads, no paid features and no donations. It is developed
  for personal and community use.
- **Source only.** At the moment the repository publishes source code only. There are no
  installable builds and no releases.

## What is Hiddify?

Hiddify is a free, open-source and ad-free proxy and VPN client for **Android, iOS, Windows, macOS
and Linux**, built on [sing-box](https://github.com/SagerNet/sing-box). It supports almost every
protocol and subscription format, so it works with any proxy panel, including
[Hiddify Manager](https://github.com/hiddify/Hiddify-Manager).

Hiddify Lite starts from that codebase. The features below come from the upstream base and are
documented here so that the scope of the fork is clear.

## Main features inherited from upstream

- ✈️ **One app on every device:** Android (phones and Android TV), iOS, Windows, macOS and Linux.
- 🎁 **Free profiles:** connect without a server of your own with the built-in free WARP and Psiphon profiles.
- 🟡 **Many protocols:** VLESS, VMess, Trojan, Reality, Shadowsocks, Hysteria2, TUIC, WireGuard, SSH, AnyTLS and more, with the latest [Xray-core](https://github.com/XTLS/Xray-core) and sing-box features such as [VLESS encryption](https://github.com/hiddify/hiddify-sing-box/blob/v5/docs/hiddify/features/protocols/vless-encryption.en.md).
- 🔗 **Every subscription format:** sing-box, V2Ray (Base64 or plain links), Clash and Clash Meta, with automatic subscription updates.
- 🔍 **Automatic server choice:** the app tests every server and picks the fastest one; you can also choose a server yourself.
- 🛡 **Extra security and proxy unblocker** options for countries with strong filtering, with ready rules for Iran, China, Russia and other regions.
- 🔀 **VPN or proxy mode,** per-app routing on Android, and connection sharing with other devices on your network.
- 📊 **Profile details:** remaining days and data for each subscription.
- 🌍 **30 languages,** dark and light themes.

## Changes from upstream

Hiddify Lite adds the following on top of the upstream base commit
`66c17f83a55233ef4a1c80a4606df811227cc210`:

| Commit | Change |
|---|---|
| `8307d744` | Localization strings for Priority, Lite and backup (all 30 locale files; translations are still in progress). |
| `3009bf5d` | Priority balancing strategy and its timings in settings. |
| `75a5ff73` | The saved Priority order is reconciled with the profile. |
| `8806fe1c` | Several saved profiles can be run as one Priority group. |
| `efddb083` | Connecting goes through the multi-profile Priority group. |
| `dfa9bcf5` | Priority order and group controls in settings. |
| `f487d2f2` | PIN lock for the full interface. |
| `d46dc9fc` | Encrypted backup and restore (`.hlb` archive). |
| `0ad730fe` | The app opens on the Lite screen behind the PIN. |
| `2d716c14` | Backup, Restore and PIN entries in settings. |

`b177be7d` is repository housekeeping: local sessions, signing keys and backups are ignored by Git.

In short:

- **Priority** — a balancing strategy and a fixed order for profiles, with a group that can run
  several saved profiles as one connection.
- **Lite UI** — a simplified start screen, with PIN access to the full interface.
- **Backup and restore** — an encrypted `.hlb` backup of profiles and settings.

## Status

Early development. The backup format, the Priority behaviour and the Lite interface may change
without notice. There are no official Hiddify Lite builds yet; only the source is published.

## Build from source

Requirements: Flutter **3.38.5** (the version pinned in `pubspec.yaml`) and the platform toolchain
for the target you build.

```bash
flutter pub get
dart run build_runner build --delete-conflicting-outputs
dart run slang
flutter analyze
flutter test
```

Notes:

- `dart run build_runner` and `dart run slang` generate the code that is not committed to the
  repository, so run them before analysing or testing.
- The app uses the prebuilt Hiddify Core libraries from pinned versions. Rebuilding the native core
  from source is not required for a normal app build.
- On Linux, `flutter test` needs the system SQLite library (for example, the `libsqlite3-dev`
  package on Debian and Ubuntu).
- The commands above are verified for analysis and tests. Building installable packages for every
  platform has not been verified for this fork and is not promised.

## License

Hiddify Lite keeps the upstream license, **GNU General Public License v3 with additional
conditions**; see [LICENSE.md](LICENSE.md). The license is unchanged from upstream. This project
does not interpret the additional conditions and does not restate them: read the license text and,
for anything unclear, ask the upstream project.

## Credits

Hiddify Lite would not exist without the Hiddify project and its contributors. The fork is based on
their work; the changes listed above are the fork's own. Thanks also to the projects that make the
app possible:

- [Hiddify](https://github.com/hiddify/hiddify-app)
- [sing-box](https://github.com/SagerNet/sing-box)
- [Xray](https://github.com/XTLS/Xray-core)
- [sing-box for Android](https://github.com/SagerNet/sing-box-for-android)
- [sing-box for Apple](https://github.com/SagerNet/sing-box-for-apple)
- [Clash](https://github.com/Dreamacro/clash)
- [Clash Meta](https://github.com/MetaCubeX/Clash.Meta)
- [FClash](https://github.com/Fclash/Fclash)
- The upstream sing-box fork, [hiddify-sing-box](https://github.com/hiddify/hiddify-sing-box), with work from these projects ([full list](https://github.com/hiddify/hiddify-sing-box#credits)):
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
- [Vazirmatn font by Saber Rastikerdar](https://github.com/rastikerdar/vazirmatn)
- [Other dependencies](./pubspec.yaml)

## Upstream project and support

- Upstream source: <https://github.com/hiddify/hiddify-app>
- Upstream releases (the **original** Hiddify app, **not** Hiddify Lite builds):
  <https://github.com/hiddify/hiddify-app/releases>
- Upstream community: the Telegram channels and other contacts listed in the upstream README. They
  belong to the original project, not to this fork.
- Questions and bugs about Hiddify Lite itself: use this repository's issue tracker (the fork's),
  not the upstream one.
- Contribution guidelines are inherited from upstream: [CONTRIBUTING.md](./CONTRIBUTING.md).

Please do not ask the upstream maintainers to support Hiddify Lite. Report fork-specific problems
here, with logs and the steps to reproduce.