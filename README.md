<div align="center">

<img src="ios-native/MJRFiles/Assets.xcassets/MJRLogo.imageset/MJRLogo.png" alt="MJR Files" width="120">

# MJR Files

**A native file manager, terminal, hosting panel, and AI agent for your own servers — on iOS, Android, and macOS.**

No account in the middle. The app talks directly to the servers and providers you configure, and your credentials stay on your device.

[![Latest release](https://img.shields.io/github/v/release/bangmujer/mjr-files?label=release)](https://github.com/bangmujer/mjr-files/releases/latest)
[![Build](https://github.com/bangmujer/mjr-files/actions/workflows/build.yml/badge.svg)](https://github.com/bangmujer/mjr-files/actions/workflows/build.yml)
[![Downloads](https://img.shields.io/github/downloads/bangmujer/mjr-files/total)](https://github.com/bangmujer/mjr-files/releases)
[![License: MIT](https://img.shields.io/badge/license-MIT-blue.svg)](LICENSE)

![iOS 17+](https://img.shields.io/badge/iOS-17.0%2B-black?logo=apple&logoColor=white)
![macOS 14+](https://img.shields.io/badge/macOS-14.0%2B-black?logo=apple&logoColor=white)
![Android 8+](https://img.shields.io/badge/Android-8.0%2B-3DDC84?logo=android&logoColor=white)

</div>

---

MJR Files is built for looking after your own machines from your phone or your Mac: browse and edit files over SFTP/SSH, open a real PTY terminal, watch CPU/RAM/disk and Docker containers, forward ports, run your script library across several servers at once, and let an AI assistant do the legwork — with your approval before anything changes.

The iOS and macOS apps are SwiftUI and share the same core engine. The macOS app is a proper native Mac app with its own sidebar layout, not an iPad app stretched to fit. Android is Kotlin with Jetpack Compose.

## Highlights

### Servers and files

- **One profile list for everything**: SFTP/SSH, VPS, Backend API (one-time pairing code, per-device token; only the hash is stored server-side), cPanel, DirectAdmin, Plesk, FTP/FTPS, WebDAV, S3-compatible storage (R2, MinIO, B2, AWS), and Cloudflare.
- **SSH the way you actually use it**: password or private key, host-key pinning on first connect (TOFU), jump hosts, failover host, SOCKS5 / HTTP CONNECT proxies, opening shell (tmux auto-attach or your own startup script), and Wake-on-LAN.
- **Private key manager**: generate Ed25519 keys in the app, import PEM files, copy the public key, install it on a server.
- **A real file manager**: browse, search by name or file contents, sort, show/hide dotfiles, bookmarks shared across profiles, favorite servers pinned to the top, multi-select, upload/download/share, duplicate, rename, chmod, compress to tar.gz/zip, extract archives in place, timestamped backups, and a whole-filesystem search for `.md` files.
- **Edit in place**: text and code editor with conflict detection, find & replace, image preview, and a per-file safety legend (green = safe, yellow = careful, red = don't edit by hand).
- **Hosting panels**: cPanel (files, MySQL, domains, DNS, SSL, email, cron, backups, PHP, logs), DirectAdmin, Plesk, and Cloudflare (DNS, cache purge, WAF, rules, Workers, R2, KV, analytics) — as far as your API token allows.

### Terminal, metrics, containers, forwarding

- PTY terminal per server with quick commands, plus a local shell: native zsh on macOS.
- Live metrics — CPU, RAM, disk, network, uptime — with sparklines, a top-process list you can sort and kill from, and an adjustable poll interval.
- Docker container list with start/stop/restart and logs.
- Port forwarding: local, dynamic (SOCKS), and remote.
- Script library: shell and Python scripts grouped your way, run against one or many servers with live logs, path-variable prompts with a remote file picker, and a preflight check before anything runs. Import and export script files.

### AI Chat

- **Bring your own provider**: ArxPays (default), OpenAI, Gemini, Claude, or any OpenAI-compatible endpoint. Separate API key per provider, never shown again after entry. Model lists are read from the provider where supported.
- **Agent tools with approval**: run scripts on the target server, read/write files, search the web, fetch pages, and drive hosting panels. Every mutating tool asks first — approve once, always allow, or cancel. Plan mode drafts a plan and executes nothing. Stop actually stops.
- **Multi Agent**: Planner → Executor → Reviewer, looping until the reviewer passes the work or the round limit is hit. Only the Executor touches tools, and approvals still apply.
- **Multi-session chat**: separate conversations, each with its own target and settings; pin the ones you keep coming back to. Token usage is reported from the provider's own numbers, never estimated locally.
- **Targets**: a server, your local Mac, an Agent Desktop machine, or no target at all — chat, web, and browser tools still work, and server tools say plainly that they're unavailable instead of quietly rerouting.
- **Attachments**: files, photos, and video; images go to vision models when the model supports them.

### Browser and HAR

- A built-in browser with tabs, bookmarks, and history — local WebView, or a headless Chromium on your own VPS for the remote mode.
- The AI can open, click, type, scroll, extract, and screenshot, with a visible banner and a take-over button while it works. Password, card, and OTP fields are refused, and captchas are yours to solve.
- Record traffic to a **HAR 1.2** file, then turn it into a runnable **Python** (`requests`) or **PHP** (cURL) script saved straight into your script library. Secrets are redacted in chat and only land in the saved script after your approval.

### Agent Desktop

Pair a Mac or Windows machine and let AI Chat work on it from your phone: shell commands with streaming output, file browse/edit, and a Stop that kills the remote process. Two transports — **Direct** over your LAN or Tailscale with a token, no server required, and an optional **Relay** through your own VPS for reaching home from anywhere. Access is at your desktop user's level, with no folder restrictions and no automatic root/admin elevation. See [docs/agent-desktop.md](docs/agent-desktop.md).

## Platforms

| Platform | Minimum | Package |
| --- | --- | --- |
| iOS / iPadOS | iOS 17.0 | `MJR-Files.ipa` (unsigned) |
| macOS | macOS 14.0, Intel + Apple Silicon | `MJR-Files-macOS.dmg` (unsigned/ad-hoc) |
| Android | Android 8.0 (API 26) | `MJR-Files.apk` |
| Backend API (optional) | Python 3, standard library only | `backend/server.py` |
| Remote browser (optional) | Python 3 + Chromium on your VPS | `backend/browser_server.py` |
| Agent Desktop (optional) | Python 3 on Mac/Windows | `desktop/mjr_agent.py` |

Every push to `main` builds all three apps in GitHub Actions; green builds are published as versioned releases.

## Install

Grab the latest build from the [releases page](https://github.com/bangmujer/mjr-files/releases/latest):

- **iOS** — install `MJR-Files.ipa` with TrollStore if your device supports it, or sideload with AltStore/Sideloadly/ESign. It is not on the App Store and needs no paid developer account.
- **Android** — install `MJR-Files.apk` directly.
- **macOS** — open `MJR-Files-macOS.dmg`, drag **MJRFiles.app** into **Applications**, and eject the DMG. On first launch, right-click the app and choose **Open** twice; Gatekeeper blocks unsigned downloads on a plain double-click. If it still refuses, clear the download quarantine flag for this app only:

  ```bash
  xattr -dr com.apple.quarantine "/Applications/MJRFiles.app"
  ```

  Only do that for a DMG from this repo's releases page. Full walkthrough: [docs/macos.md](docs/macos.md).

Then add your first profile — SFTP/SSH, Backend API, or whichever hosting panel you have — and run the built-in connection test.

### Optional backend

One standard-library-only Python file. It binds to loopback and is meant to sit behind a tunnel or reverse proxy with access control in front of the pairing page; the API itself uses per-device tokens. Setup: [backend/README.md](backend/README.md). The remote browser and Agent Desktop relay are separate, equally optional pieces: [docs/browser-remote.md](docs/browser-remote.md), [docs/agent-desktop.md](docs/agent-desktop.md).

## Building from source

Official builds run in GitHub Actions (`.github/workflows/build.yml`): the APK on Ubuntu (JDK 17, Gradle), the IPA and the universal macOS DMG on a macOS runner (XcodeGen + `xcodebuild`, unsigned).

```bash
# Android
cd android-native && gradle assembleRelease

# iOS (Mac with Xcode + XcodeGen)
cd ios-native && xcodegen generate
xcodebuild -project MJRFiles.xcodeproj -scheme MJRFiles \
  -configuration Release -sdk iphoneos \
  -derivedDataPath build CODE_SIGNING_ALLOWED=NO build
```

## Honest limitations

- Builds are unsigned: iOS needs TrollStore or sideloading, Android installs outside the Play Store, and the macOS DMG is not notarized, so Gatekeeper needs the right-click-Open step above.
- Panel features are bounded by each provider's API and your token's permissions. When an API refuses, the app shows you the real error rather than dressing it up.
- AI quality, streaming, tool use, and vision depend on the provider and model you configure. The browser agent does not log in for you and does not solve captchas or OTPs.
- HAR capture from a WebView cannot see every subresource or header; the remote Chromium mode captures more.
- The optional backend and agent are only as safe as your deployment. Never expose them to the public internet without TLS and access control — they run shell commands as the user you start them with.
- A green CI build is not proof. Features count as working once they've been tested on a real device.

## Privacy and security

- Credentials and API keys live in the Keychain (iOS/macOS) or EncryptedSharedPreferences (Android). They are never displayed again and never written to logs.
- SSH host keys and FTPS certificates are pinned on first connection and rejected if they change; pins can be cleared in Settings.
- Backend API tokens are random per device; the server stores only a hash.
- No MJR account, no telemetry, no middleman: the app connects directly to your servers and providers.
- Mutating AI tools ask for approval every time, unless you explicitly choose "always allow" — which you can revoke.

## Documentation

- [CHANGELOG.md](CHANGELOG.md) — what changed in each version
- [FEATURES.md](FEATURES.md) — the detailed feature list
- [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md) — how connections are designed
- [docs/macos.md](docs/macos.md) — the native macOS app: install, first launch, local terminal
- [docs/agent-desktop.md](docs/agent-desktop.md) — Agent Desktop for Mac/Windows
- [docs/browser-remote.md](docs/browser-remote.md) — the remote VPS browser
- [backend/README.md](backend/README.md) — deploying the optional backend

## Repository layout

- `ios-native/` — iOS app and the native macOS target (`MJRFilesMac`), XcodeGen project
- `android-native/` — Android app, Kotlin/Compose
- `backend/` — optional Backend API, remote browser, and agent relay (Python, stdlib only)
- `desktop/` — Agent Desktop for Mac/Windows
- `docs/` — guides linked above

## License and credit

[MIT](LICENSE) © 2026 MJR. Built to manage my own servers and VMs from my phone; use and fork at your own risk — especially the parts that run commands on your machines.
