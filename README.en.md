# LanDrop

[简体中文](README.md) · [繁體中文](README.zh-Hant.md) · [日本語](README.ja.md) · **English** · [한국어](README.ko.md)

LanDrop sends photos, files and text directly between Windows, Android and iOS devices on the same local network, without any cloud. A phone without the app can join in through its browser by scanning a QR code.

| Light | Dark |
|---|---|
| ![Desktop app in light mode](docs/images/en-desktop.png) | ![Phone app in dark mode](docs/images/en-phone.png) |

## Features

- Send several photos at once, any file up to 4 GB, text, links and code
- Finds devices on the same network by itself; a four-digit pairing code authorizes them once
- Scan the QR code on the computer with the phone's camera to exchange text and files in the browser
- Android phones that open this page can download and install the LanDrop app straight from the computer, without internet access
- Five languages in the app and on the page: 简体中文, 繁體中文, 日本語, English and 한국어
- Light and dark mode, following the system or chosen by hand
- Progress, speed and remaining time for every transfer; cancel any of them and retry failed files with one click
- Inbox grouped by device and transfer, with an album view for photos
- Windows: drop files or folders into the window, keep running in the tray, choose the inbox folder, show files in their folder

## Download

Get the latest version from the [Releases](https://github.com/TTChenYou/LanDrop/releases/latest) page:

- Windows: `LanDrop-Portable-<version>.exe` is a single file that starts with a double-click. Alternatively, unpack `LanDrop-Windows-x64-<version>.zip` and run `lan_drop.exe`.
- Android: `LanDrop-Android-<version>.apk` needs Android 7.0 or later. Files named `test-signed` carry a test signature.

## Using LanDrop

### Two devices with the app

1. Connect both devices to the same Wi‑Fi or local network. Avoid guest networks and hotspots with client isolation.
2. Open LanDrop on both. Keep it in the foreground on phones.
3. Choose the other device under **Devices** and enter the four-digit pairing code from its screen. You can now send to it.
4. To send in the other direction too, enter your code on the other device.
5. Choose photos or files, or type some text, under **Send**. On Windows you can also drop files into the window and then pick a device.

If the other device does not show up, look up its IP address under **Settings** there and use **Enter IP**. The default port `40442` can be left out; `192.168.1.25:40442` works as well.

### A phone without the app

1. Choose **Show QR code** under **Devices** on the computer. If it has several IP addresses, pick the one on the phone's network.
2. Scan the code with the phone's camera and open the page. Pairing happens by itself.
3. The page sends text, photos and files to the computer. **Share text** and **Share files** in the QR code window make things appear on the page.

The page reconnects by itself after the phone was locked or offline. **New QR code** signs out all current pages.

### Installing the Android app from the page

On an Android phone the page shows **Get the Android app** at the top. Tap **Download APK** to get it. The computer provides the file itself, and the download keeps working after the pairing has expired.

- If the browser warns about this type of file, keep it. When Android asks, allow the browser to install apps.
- Browsers inside chat apps usually cannot download it. Choose “Open in browser” from their menu.
- The offer appears only if `LanDrop-Android.apk` is next to the Windows program. The portable EXE includes it; `flutter run` does not.
- An Android phone that shows a QR code offers its own installed package to other Android phones.

### Language and appearance

Choose the theme and language under **Settings → Appearance and language**. Both follow the system by default. The page has a language menu and a light/dark button at the top right, and remembers the choice in the phone's browser.

### Inbox folder and tray on Windows

Files go to `Downloads\LanDrop Inbox`, which you can change in **Settings**. When you close the window, you can minimize LanDrop to the tray, where it keeps receiving, or exit; **Remember my choice** stops it from asking again. Phones store files in the app's documents folder and open them from the inbox. On an iPhone they are also in the LanDrop folder of the Files app.

## Building

You need Flutter 3.35 or later. The `android`, `ios` and `windows` projects are part of the repository, so `flutter pub get` is all it takes after cloning. It also generates the code for the translations.

| Platform | Requirements |
|---|---|
| Windows | Visual Studio 2022 or later with “Desktop development with C++” and the C++ ATL component |
| Android | Android SDK; devices need Android 7.0 or later |
| iOS | macOS, Xcode and an Apple developer signature; cannot be built on Windows |

### All release files at once

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\scripts\build_release.ps1
```

The script builds the APK, the Windows program and the portable version, and puts these files into `build\releases`:

- `LanDrop-Portable-<version>.exe`: a single file that runs with a double click and contains the APK for phones. It unpacks itself to `%LOCALAPPDATA%\LanDrop` when first started.
- `LanDrop-Android-<version>.apk`: the same APK for handing out yourself. The name ends in `-test-signed` when there is no release key.

If you only need Windows, run `flutter build windows --release` and then `scripts\build_portable_exe.ps1 -WithoutAndroid`. The page then does not offer an APK.

The portable version accepts `--start-hidden`, which starts it in the tray, for example when Windows starts.

### Signing

- **Android**: copy `android/key.properties.example` to `android/key.properties` and fill in your key. Without this file the debug key of your computer is used, which is only suitable for testing. After switching to a release key, phones have to uninstall the old version once.
- **Windows**: without a code signature, other computers may show a SmartScreen warning. With a certificate, use `scripts\build_signed_windows.ps1`.

See [docs/SIGNING.md](docs/SIGNING.md) for the details.

### iOS

Run `flutter pub get` on macOS, open `ios/Runner.xcworkspace`, choose your team and bundle identifier, and run it. Allow access to the local network and to photos when asked.

### Windows firewall

Allow **private networks** only when Windows asks at the first start. If you declined, allow LanDrop under Windows Security → Firewall & network protection → Allow an app through firewall. LanDrop uses TCP `40442` (or `40444`, `40445`, `40446` when it is taken) and UDP `40443`.

## Network and security

LanDrop is made for trusted home and office networks. **Its HTTP traffic is not encrypted**, so anyone who can capture packets on the network may see the contents. Do not send sensitive data over public Wi‑Fi.

- **Discovery**: Bonjour/DNS‑SD `_landrop._tcp`, UDP broadcasts and probes of known addresses. None of them contain pairing codes or tokens.
- **Pairing**: a correct code creates a random 256-bit token. The receiver stores only its SHA‑256 digest. Tokens are kept in the Android Keystore, iOS Keychain or Windows Credential Manager.
- **Guessing**: each source gets six attempts per minute. Ten wrong codes in a row pause pairing for ten minutes, or until you get a new code.
- **Identity**: before each batch both sides prove with an HMAC that they know the pairing token. Only then are the token and the contents sent. Version 0.5 and earlier lack this step, so transfers with them use the old procedure.
- **Browser page**: the QR code carries a strong random key in the URL fragment, which is never part of an HTTP request address. Everything except the page itself and the APK requires the token of the browser session, and requests from other websites are rejected.
- **Files**: paths and names reserved by Windows are removed from file names. Incoming data goes to a temporary file that gets its real name only when it is complete, and existing files are never overwritten.

The interface is described in [docs/PROTOCOL.md](docs/PROTOCOL.md) (Simplified Chinese).

## Development

```text
lib/
  src/controller/       App state and workflow
  src/desktop/          Windows tray, window and file dropping
  src/l10n/             Interface texts in five languages (ARB files)
  src/models/           Devices, pairings, transfers and history
  src/screens/          The pages, for desktop and phone widths
  src/services/         Discovery, send queue, HTTP client and server, storage, settings
  src/theme/            Colors and fonts for light and dark mode
  src/widgets/          Shared widgets and the transfer panel
assets/web/             The page for phone browsers; its texts are in messages.js
windows/runner/         Native Windows code: single instance, dropping, title bar color
scripts/                Build, signing and icon scripts
test/                   Tests for transfers, pairing, the page, translations and layout
```

To change a text, edit `lib/src/l10n/app_*.arb` and run `flutter gen-l10n`. The texts of the page are in `assets/web/messages.js`. The tests check that every language has all entries and placeholders.

```powershell
flutter analyze
flutter test
```

Please also try changes with a real phone and a Windows computer. The virtual networks of emulators often do not receive local broadcasts.

Author: ttchenyou (ttchenyou@gmail.com)
